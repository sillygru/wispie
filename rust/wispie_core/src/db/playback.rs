use rusqlite::{params, Connection, OptionalExtension};
use serde_json::{json, Value};
use std::path::Path;

use super::{arguments, in_transaction, read_rows, text_field, with};
use crate::listening::known_artist;

pub(super) const TASTE_SQL: &str =
    "SELECT song_filename, timestamp, play_ratio, duration_played, total_length,
            session_id, source, origin, entry, exit, start_position, end_position,
            track_length, seek_count, seek_forward, seek_back, pause_count, tz_offset, artist
     FROM playevent WHERE timestamp >= ? ORDER BY session_id, timestamp";

pub(super) fn run(payload: &Value) -> Result<Value, String> {
    let op = text_field(payload, "op")?;
    with(payload, |db| {
        match op {
            "write" => return write(db, payload),
            "backfill_artists" => return backfill_artists(db, payload),
            "repair" => return repair(db, payload),
            "device_counts" => {
                let device = text_field(payload, "device")?;
                let (total, local) = device_counts(db, device)?;
                return Ok(
                    json!({"localPlayCount": local, "remotePlayCount": total - local,
                                 "totalPlayCount": total}),
                );
            }
            "clear" => {
                in_transaction(db, |db| {
                    db.execute_batch("DELETE FROM playevent; DELETE FROM playsession")
                        .map_err(|error| error.to_string())
                })?;
                return Ok(json!({}));
            }
            _ => {}
        }
        let sql = match op {
            "events" => "SELECT * FROM playevent",
            "sessions" => "SELECT ps.id, ps.start_time, ps.end_time, ps.platform,
                            COUNT(pe.id) AS song_count, SUM(pe.duration_played) AS total_duration
                            FROM playsession ps LEFT JOIN playevent pe ON ps.id = pe.session_id
                            GROUP BY ps.id HAVING (ps.end_time - ps.start_time) >= ? OR song_count > 0
                            ORDER BY ps.start_time DESC",
            "session_events" => "SELECT * FROM playevent WHERE session_id = ? ORDER BY timestamp ASC",
            "counts" => "SELECT song_filename, COUNT(*) AS count FROM playevent
                         WHERE play_ratio > 0.25 GROUP BY song_filename",
            "queue_listens" => "SELECT uid, song_filename, timestamp FROM playevent
                                WHERE queue_id = ? ORDER BY timestamp ASC, id ASC",
            "last_played" => "SELECT song_filename, MAX(timestamp) AS last_played FROM playevent
                              WHERE play_ratio > 0.25 GROUP BY song_filename",
            "affinity" => "SELECT song_filename, timestamp, play_ratio, duration_played, total_length
                            FROM playevent WHERE timestamp >= ? ORDER BY timestamp DESC",
            "taste" => TASTE_SQL,
            "skips" => "SELECT song_filename, COUNT(CASE WHEN play_ratio < 0.10 THEN 1 END) AS skip_count,
                        AVG(play_ratio) AS avg_ratio FROM playevent GROUP BY song_filename",
            "history" => "SELECT * FROM playevent ORDER BY timestamp DESC LIMIT ?",
            "samples" => "SELECT song_filename, timestamp, duration_played, total_length, play_ratio, artist
                          FROM playevent ORDER BY timestamp ASC",
            "last_event" => "SELECT timestamp FROM playevent ORDER BY timestamp DESC LIMIT 1",
            _ => return Err(format!("unknown playback operation {op}")),
        };
        let args = arguments(payload)?;
        Ok(json!({"rows": read_rows(db, sql, rusqlite::params_from_iter(args))?}))
    })
}

fn backfill_artists(db: &Connection, payload: &Value) -> Result<Value, String> {
    let path = text_field(payload, "library_path")?;
    let hlc = payload["hlc"].as_i64().ok_or("missing playback clock")?;
    db.execute("ATTACH DATABASE ? AS artist_library", [path])
        .map_err(|error| error.to_string())?;
    let update = db.execute(
        "WITH missing AS (
             SELECT DISTINCT song_filename FROM playevent WHERE artist IS NULL
         ), artists AS MATERIALIZED (
             SELECT missing.song_filename,
                    CASE WHEN trim(song.artist) NOT IN ('', 'Unknown Artist') THEN song.artist
                         WHEN trim(remote_song.artist) NOT IN ('', 'Unknown Artist') THEN remote_song.artist
                    END AS name
             FROM missing
             LEFT JOIN artist_library.song ON song.filename = missing.song_filename
             LEFT JOIN artist_library.remote_song ON remote_song.filename = missing.song_filename
         )
         UPDATE playevent SET artist = artists.name, hlc = max(coalesce(hlc, 0), ?), dirty = 1
         FROM artists WHERE playevent.song_filename = artists.song_filename
         AND playevent.artist IS NULL AND artists.name IS NOT NULL",
        [hlc],
    );
    let detach = db.execute_batch("DETACH DATABASE artist_library");
    let count = update.map_err(|error| error.to_string())?;
    detach.map_err(|error| error.to_string())?;
    Ok(json!({"count": count}))
}

fn write(db: &mut Connection, payload: &Value) -> Result<Value, String> {
    let events = payload["events"]
        .as_array()
        .ok_or("missing playback events")?;
    let hlc = payload["hlc"].as_i64().ok_or("missing playback clock")?;
    let sync = payload["sync"].as_bool().unwrap_or(false);
    write_events(db, events, hlc, sync)?;
    Ok(json!({}))
}

pub(crate) fn write_local_events(directory: &Path, events: &[Value]) -> Result<(), String> {
    let (mut db, _, _) = super::open_connection(
        &directory.join(super::LIBRARY_STATS_FILE),
        Some("stats"),
        Some(true),
        false,
        crate::hlc::now(),
    )?;
    write_events(&mut db, events, crate::hlc::now(), false)
}

fn write_events(db: &mut Connection, events: &[Value], hlc: i64, sync: bool) -> Result<(), String> {
    in_transaction(db, |db| {
        for event in events {
            write_event(db, event, hlc, sync)?;
        }
        Ok(())
    })
}

fn write_event(db: &Connection, event: &Value, hlc: i64, sync: bool) -> Result<(), String> {
    let session = text_field(event, "session_id")?;
    let filename = text_field(event, "song_filename")?;
    if session.is_empty() || filename.is_empty() {
        return Err("session_id and song_filename are required".to_string());
    }
    let timestamp = event["timestamp"].as_f64().ok_or("timestamp is required")?;
    let dirty = !sync;
    let device = event["device_id"].as_str();
    let queue = event["queue_id"].as_str();
    let source = event["source"].as_str();
    let artist = event["artist"].as_str().filter(|name| known_artist(name));
    let uid = event["uid"].as_str();
    let platform = event["platform"].as_str().unwrap_or("unknown");
    db.execute(
        "INSERT OR IGNORE INTO playsession (id, start_time, end_time, platform, device_id, hlc, dirty)
         VALUES (?1, ?2, ?2, ?3, ?4, ?5, ?6)",
        params![session, timestamp, platform, device, hlc, dirty],
    ).map_err(|error| error.to_string())?;
    if let Some(device) = device.filter(|value| !value.is_empty()) {
        db.execute(
            "UPDATE playsession SET device_id = ?1, hlc = ?2, dirty = ?3
             WHERE id = ?4 AND (device_id IS NULL OR device_id = '')",
            params![device, hlc, dirty, session],
        )
        .map_err(|error| error.to_string())?;
    }
    db.execute(
        "UPDATE playsession SET end_time = ?1, hlc = ?2, dirty = ?3 WHERE id = ?4 AND end_time < ?1",
        params![timestamp, hlc, dirty, session],
    ).map_err(|error| error.to_string())?;

    // The latest-event fallback covers older clients that supply no listen ID.
    let (sql, args) = if sync {
        (
            "SELECT * FROM playevent WHERE session_id = ? AND song_filename = ? AND queue_id IS ?
          ORDER BY timestamp DESC LIMIT 1",
            params![session, filename, queue],
        )
    } else if uid.is_some() {
        (
            "SELECT * FROM playevent WHERE session_id = ? AND song_filename = ?
             AND queue_id IS ? AND uid = ?",
            params![session, filename, queue, uid],
        )
    } else {
        ("SELECT * FROM (SELECT * FROM playevent WHERE session_id = ? ORDER BY timestamp DESC LIMIT 1)
          WHERE song_filename = ? AND queue_id IS ?", params![session, filename, queue])
    };
    let last = db
        .query_row(sql, args, super::row_to_json)
        .optional()
        .map_err(|error| error.to_string())?;
    let number = |row: &Value, key: &str| row[key].as_f64().unwrap_or_default();
    let mut length = number(event, "total_length");
    let mut duration = number(event, "duration_played");
    let mut ratio = event["play_ratio"].as_f64().unwrap_or_else(|| {
        if length > 0.0 {
            duration / length
        } else {
            0.0
        }
    });
    let fg = event["foreground_duration"].as_f64();
    let bg = event["background_duration"].as_f64();
    let context = ListenContext::from(event);

    if let Some(last) = last {
        if length <= 0.0 {
            length = number(&last, "total_length");
        }
        let combine = |previous: f64, next: f64| {
            if sync {
                previous.max(next)
            } else {
                previous + next
            }
        };
        duration = combine(number(&last, "duration_played"), duration);
        let mut fg = combine(number(&last, "foreground_duration"), fg.unwrap_or_default());
        let mut bg = combine(number(&last, "background_duration"), bg.unwrap_or_default());
        if length > 0.0 && duration > length * 1.05 + 10.0 {
            duration = length;
            if !sync && fg + bg > 0.0 {
                let scale = duration / (fg + bg);
                fg *= scale;
                bg *= scale;
            }
        }
        if length > 0.0 {
            ratio = (duration / length).min(1.0);
        } else if sync {
            ratio = ratio.max(number(&last, "play_ratio"));
        }
        let timestamp = if sync {
            timestamp.max(number(&last, "timestamp"))
        } else {
            timestamp
        };
        db.execute(
            "UPDATE playevent SET duration_played = ?, foreground_duration = ?, background_duration = ?,
             total_length = ?, timestamp = ?, play_ratio = ?, hlc = ?, dirty = ?,
             source = COALESCE(source, ?), artist = COALESCE(artist, ?)
             WHERE id = ?",
            params![duration, fg, bg, length, timestamp, ratio, hlc, dirty, source, artist, last["id"].as_i64()],
        ).map_err(|error| error.to_string())?;
        update_context(db, &last, &context, sync)?;
    } else {
        if length > 0.0 && duration > length * 1.05 + 10.0 {
            duration = length;
            ratio = 1.0;
        }
        let generated;
        let uid = if let Some(uid) = uid {
            uid
        } else {
            generated = crate::helpers::uuid_v4()?;
            &generated
        };
        db.execute(
            "INSERT INTO playevent (uid, session_id, song_filename, timestamp, duration_played, total_length,
             play_ratio, foreground_duration, background_duration, source, queue_id, hlc, dirty, artist)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            params![uid, session, filename, timestamp, duration, length, ratio, fg, bg, source, queue, hlc, dirty, artist],
        ).map_err(|error| error.to_string())?;
        let id = db.last_insert_rowid();
        update_context(db, &json!({"id": id}), &context, false)?;
    }
    Ok(())
}

/// How a listen started and ended, recorded alongside its durations.
///
/// A listen is written in several flushes (every pause flushes). What it
/// started as belongs to the first flush, how it ended to the last, and the
/// counters are per-flush increments.
struct ListenContext<'a> {
    origin: Option<&'a str>,
    entry: Option<&'a str>,
    exit: Option<&'a str>,
    start_position: Option<f64>,
    end_position: Option<f64>,
    track_length: Option<f64>,
    seek_count: Option<i64>,
    seek_forward: Option<f64>,
    seek_back: Option<f64>,
    pause_count: Option<i64>,
    tz_offset: Option<i64>,
}

impl<'a> ListenContext<'a> {
    fn from(event: &'a Value) -> Self {
        let text = |key: &str| event[key].as_str().filter(|value| !value.is_empty());
        let real = |key: &str| event[key].as_f64().filter(|value| value.is_finite());
        Self {
            origin: text("origin"),
            entry: text("entry"),
            exit: text("exit"),
            start_position: real("start_position").map(|value| value.max(0.0)),
            end_position: real("end_position").map(|value| value.max(0.0)),
            track_length: real("track_length").filter(|value| *value > 0.0),
            seek_count: event["seek_count"].as_i64(),
            seek_forward: real("seek_forward"),
            seek_back: real("seek_back"),
            pause_count: event["pause_count"].as_i64(),
            tz_offset: event["tz_offset"].as_i64(),
        }
    }

    fn is_empty(&self) -> bool {
        self.origin.is_none()
            && self.entry.is_none()
            && self.exit.is_none()
            && self.start_position.is_none()
            && self.end_position.is_none()
            && self.track_length.is_none()
            && self.seek_count.is_none()
            && self.seek_forward.is_none()
            && self.seek_back.is_none()
            && self.pause_count.is_none()
            && self.tz_offset.is_none()
    }
}

fn update_context(
    db: &Connection,
    row: &Value,
    context: &ListenContext<'_>,
    sync: bool,
) -> Result<(), String> {
    if context.is_empty() {
        return Ok(());
    }
    // Replayed sync rows carry running totals, local flushes carry increments.
    let counter = if sync {
        "max(COALESCE({c}, 0), COALESCE(?, 0))"
    } else {
        "COALESCE({c}, 0) + COALESCE(?, 0)"
    };
    let add = |column: &str| format!("{column} = {}", counter.replace("{c}", column));
    let sql = format!(
        "UPDATE playevent SET origin = COALESCE(origin, ?), entry = COALESCE(entry, ?),
         exit = COALESCE(?, exit), start_position = COALESCE(start_position, ?),
         end_position = COALESCE(?, end_position), track_length = COALESCE(?, track_length),
         {}, {}, {}, {}, tz_offset = COALESCE(tz_offset, ?) WHERE id = ?",
        add("seek_count"),
        add("seek_forward"),
        add("seek_back"),
        add("pause_count"),
    );
    db.execute(
        &sql,
        params![
            context.origin,
            context.entry,
            context.exit,
            context.start_position,
            context.end_position,
            context.track_length,
            context.seek_count,
            context.seek_forward,
            context.seek_back,
            context.pause_count,
            context.tz_offset,
            row["id"].as_i64(),
        ],
    )
    .map_err(|error| error.to_string())?;
    Ok(())
}

fn repair(db: &mut Connection, payload: &Value) -> Result<Value, String> {
    let durations = &payload["durations"];
    in_transaction(db, |db| {
        let rows = read_rows(
            db,
            "SELECT id, song_filename, duration_played, total_length,
                                   foreground_duration, background_duration FROM playevent",
            [],
        )?;
        let mut count = 0;
        for row in rows {
            let filename = row["song_filename"].as_str().unwrap_or_default();
            let duration = row["duration_played"].as_f64().unwrap_or_default();
            let mut length = row["total_length"].as_f64().unwrap_or_default();
            if length <= 0.0 {
                length = durations[filename].as_f64().unwrap_or(length);
            }
            let target = if length > 0.0 && duration > length * 1.01 {
                length
            } else if length <= 0.0 && duration > 600.0 {
                600.0
            } else {
                continue;
            };
            let mut fg = row["foreground_duration"].as_f64().unwrap_or_default();
            let mut bg = row["background_duration"].as_f64().unwrap_or_default();
            if fg + bg > 0.0 {
                let scale = target / (fg + bg);
                fg *= scale;
                bg *= scale;
            } else {
                fg = target;
            }
            let ratio = if length > 0.0 {
                (target / length).min(1.0)
            } else {
                1.0
            };
            count += db.execute(
                "UPDATE playevent SET duration_played = ?, total_length = ?, foreground_duration = ?,
                 background_duration = ?, play_ratio = ? WHERE id = ?",
                params![target, length.max(0.0), fg, bg, ratio, row["id"].as_i64()],
            ).map_err(|error| error.to_string())?;
        }
        Ok(json!({"count": count}))
    })
}

/// Every recorded play, and how many of them `device` recorded.
pub(super) fn device_counts(db: &Connection, device: &str) -> Result<(i64, i64), String> {
    db.query_row(
        "SELECT COUNT(*) AS total,
         COUNT(CASE WHEN COALESCE(ps.device_id, ?1) IN (?1, 'unknown') THEN 1 END) AS local
         FROM playevent pe LEFT JOIN playsession ps ON pe.session_id = ps.id",
        [device],
        |row| Ok((row.get(0)?, row.get(1)?)),
    )
    .map_err(|error| error.to_string())
}
