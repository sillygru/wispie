use std::cmp::Ordering;

use rusqlite::{params, params_from_iter, Connection, OptionalExtension};
use serde_json::{json, Map, Value};

use super::{
    clear_tombstone, in_transaction, read_rows, restore::insert_row, text_field, to_sql, with,
};

struct Entity {
    table: &'static str,
    keys: &'static [&'static str],
    data: &'static [&'static str],
}

fn entity(name: &str) -> Result<Entity, String> {
    let (table, keys, data): (&str, &[&str], &[&str]) = match name {
        "favorites" => ("favorite", &["filename"], &["added_at"]),
        "suggestless" => ("suggestless", &["filename"], &["added_at"]),
        "hidden" => ("hidden", &["filename"], &["hidden_at"]),
        "playlists" => (
            "playlist",
            &["id"],
            &[
                "name",
                "description",
                "is_recommendation",
                "created_at",
                "updated_at",
            ],
        ),
        "playlist_songs" => (
            "playlist_song",
            &["playlist_id", "song_filename"],
            &["added_at"],
        ),
        "merged_groups" => (
            "merged_song_group",
            &["id"],
            &["priority_filename", "created_at"],
        ),
        "merged_songs" => ("merged_song", &["filename"], &["group_id", "added_at"]),
        "artist_art" => (
            "artist_art",
            &["artist_name"],
            &["image_url", "source", "updated_at"],
        ),
        "album_art" => (
            "album_art",
            &["album_key"],
            &[
                "album_name",
                "artist_name",
                "image_url",
                "source",
                "updated_at",
            ],
        ),
        "queue_snapshots" => (
            "queue_snapshot",
            &["id"],
            &["name", "created_at", "source", "song_count", "songs_json"],
        ),
        "current_queue" => ("current_queue", &["id"], &["queue_json", "updated_at"]),
        "play_sessions" => (
            "playsession",
            &["id"],
            &["start_time", "end_time", "platform", "device_id"],
        ),
        "play_events" => (
            "playevent",
            &["uid"],
            &[
                "session_id",
                "song_filename",
                "timestamp",
                "duration_played",
                "total_length",
                "play_ratio",
                "foreground_duration",
                "background_duration",
                "source",
                "queue_id",
                "artist",
                "origin",
                "entry",
                "exit",
                "start_position",
                "end_position",
                "track_length",
                "seek_count",
                "seek_forward",
                "seek_back",
                "pause_count",
                "tz_offset",
            ],
        ),
        "settings" => ("sync_setting_meta", &["key"], &[]),
        "tombstones" => ("sync_tombstone", &["entity", "key"], &[]),
        _ => return Err(format!("unknown sync entity {name}")),
    };
    Ok(Entity { table, keys, data })
}

fn assignments(cols: &[&str], separator: &str) -> String {
    cols.iter()
        .map(|col| format!("{col} = ?"))
        .collect::<Vec<_>>()
        .join(separator)
}

fn rows<'a>(payload: &'a Value, field: &str) -> Result<&'a [Value], String> {
    payload[field]
        .as_array()
        .map(Vec::as_slice)
        .ok_or_else(|| format!("missing sync {field}"))
}

fn display(value: &Value) -> String {
    value
        .as_str()
        .map(str::to_owned)
        .unwrap_or_else(|| value.to_string())
}

fn compare_text(a: &str, b: &str) -> Ordering {
    a.encode_utf16().cmp(b.encode_utf16())
}

fn clock(record: &Value) -> i64 {
    record["hlc"].as_i64().unwrap_or_default()
}

pub(super) fn run(payload: &Value) -> Result<Value, String> {
    with(payload, |db| run_on(db, payload))
}

pub(super) fn run_on(db: &mut Connection, payload: &Value) -> Result<Value, String> {
    let op = text_field(payload, "op")?;
    match op {
        "collect" => collect(db, payload),
        "setting_can_apply" => {
            let key = text_field(payload, "key")?;
            let allowed = crate::sync_payload::SYNCABLE_SETTINGS_KEYS.contains(&key);
            if !allowed {
                return Ok(json!({ "apply": false }));
            }
            let local: Option<i64> = db
                .query_row(
                    "SELECT COALESCE(hlc, 0) FROM sync_setting_meta WHERE key = ?",
                    [key],
                    |row| row.get(0),
                )
                .optional()
                .map_err(|error| error.to_string())?;
            Ok(json!({ "apply": clock(payload) > local.unwrap_or(-1) }))
        }
        "setting_write" => {
            db.execute(
                "INSERT OR REPLACE INTO sync_setting_meta (key, hlc, dirty) VALUES (?, ?, ?)",
                params![
                    text_field(payload, "key")?,
                    clock(payload),
                    payload["dirty"].as_bool().unwrap_or(false)
                ],
            )
            .map_err(|error| error.to_string())?;
            Ok(json!({}))
        }
        "setting_dirty" => {
            db.execute("INSERT INTO sync_setting_meta (key, hlc, dirty) VALUES (?1, ?2, 1)
                         ON CONFLICT(key) DO UPDATE SET hlc = COALESCE(hlc, excluded.hlc), dirty = 1",
                params![text_field(payload, "key")?, clock(payload)]).map_err(|error| error.to_string())?;
            Ok(json!({}))
        }
        "gc" => {
            db.execute("DELETE FROM sync_tombstone WHERE hlc < ?", [clock(payload)])
                .map_err(|error| error.to_string())?;
            Ok(json!({}))
        }
        "remote_rows" => {
            let mut result = Vec::new();
            for chunk in rows(payload, "filenames")?.chunks(400) {
                let sql = format!(
                    "SELECT * FROM remote_song WHERE filename IN ({})",
                    vec!["?"; chunk.len()].join(",")
                );
                result.extend(read_rows(
                    db,
                    &sql,
                    params_from_iter(chunk.iter().map(to_sql)),
                )?);
            }
            Ok(json!({"rows": result}))
        }
        "remote_write" => in_transaction(db, |db| {
            for row in rows(payload, "rows")? {
                insert_row(db, "remote_song", "IGNORE", row)?;
            }
            Ok(json!({}))
        }),
        "apply_queue" => in_transaction(db, |db| apply_queue(db, &payload["record"])),
        "stamp" | "mark" | "wipe" | "ack" | "merge" | "bulk" => in_transaction(db, |db| match op {
            "stamp" | "mark" | "wipe" => change_tracking(db, payload, op),
            "ack" => acknowledge(db, payload),
            _ => apply_records(db, payload, op == "bulk"),
        }),
        _ => Err(format!("unknown sync store operation {op}")),
    }
}

fn collect(db: &Connection, payload: &Value) -> Result<Value, String> {
    let spec = entity(text_field(payload, "entity")?)?;
    let mut columns = vec!["*"];
    if !matches!(spec.table, "sync_tombstone" | "sync_setting_meta") {
        columns = spec.keys.iter().chain(spec.data).copied().collect();
        columns.push("hlc");
    }
    let filter = if payload["dirty_only"] == true {
        " WHERE dirty = 1"
    } else {
        ""
    };
    let mut sql = format!(
        "SELECT {} FROM {}{filter} ORDER BY rowid",
        columns.join(", "),
        spec.table
    );
    let args = if let Some(offset) = payload["offset"].as_i64() {
        sql.push_str(" LIMIT 2000 OFFSET ?");
        vec![offset]
    } else {
        Vec::new()
    };
    Ok(json!({"rows": read_rows(db, &sql, params_from_iter(args))?}))
}

fn change_tracking(db: &Connection, payload: &Value, op: &str) -> Result<Value, String> {
    let hlc = clock(payload);
    for item in rows(payload, "entities")? {
        let name = item.as_str().ok_or("invalid sync entity")?;
        let spec = entity(name)?;
        let table = spec.table;
        match op {
            "stamp" => {
                let dirty = if name == "tombstones" {
                    ""
                } else {
                    " AND dirty = 1"
                };
                db.execute(
                    &format!("UPDATE {table} SET hlc = ? WHERE hlc IS NULL{dirty}"),
                    [hlc],
                )
            }
            "mark" => db
                .execute(
                    &format!("UPDATE {table} SET dirty = 1, hlc = COALESCE(hlc, ?)"),
                    [hlc],
                )
                .and_then(|_| {
                    db.execute(
                        "UPDATE sync_tombstone SET dirty = 1 WHERE entity = ?",
                        [name],
                    )
                }),
            _ => {
                if name == "queue_snapshots" {
                    db.execute("DELETE FROM queue_snapshot_song", [])
                        .map_err(|error| error.to_string())?;
                }
                db.execute(&format!("DELETE FROM {table}"), [])
                    .and_then(|_| db.execute("DELETE FROM sync_tombstone WHERE entity = ?", [name]))
            }
        }
        .map_err(|error| error.to_string())?;
    }
    Ok(json!({}))
}

fn acknowledge(db: &Connection, payload: &Value) -> Result<Value, String> {
    for row in rows(payload, "rows")? {
        let spec = entity(text_field(row, "entity")?)?;
        let predicate = assignments(spec.keys, " AND ");
        let args = rows(row, "keys")?;
        let sql = format!(
            "UPDATE {} SET dirty = 0 WHERE {predicate} AND hlc = ?",
            spec.table
        );
        db.execute(
            &sql,
            params_from_iter(args.iter().map(to_sql).chain([clock(row).into()])),
        )
        .map_err(|error| error.to_string())?;
    }
    Ok(json!({}))
}

fn apply_records(db: &Connection, payload: &Value, bulk: bool) -> Result<Value, String> {
    let name = text_field(payload, "entity")?;
    let mut applied = 0;
    for record in rows(payload, "rows")? {
        if name == "tombstones" {
            merge_tombstone(db, record, bulk)?;
            applied += 1;
            continue;
        }
        let spec = entity(name)?;
        if spec
            .keys
            .iter()
            .any(|key| record[key].is_null() || display(&record[key]).is_empty())
        {
            continue;
        }
        let mut incoming: Map<String, Value> = spec
            .keys
            .iter()
            .chain(spec.data)
            .map(|col| ((*col).into(), record[col].clone()))
            .collect();
        if name == "play_events" && !sanitize_event(&mut incoming) {
            continue;
        }
        let hlc = clock(record);
        incoming.insert("hlc".into(), json!(hlc));
        incoming.insert("dirty".into(), json!(0));
        let mut incoming = Value::Object(incoming);
        let keys: Vec<_> = spec.keys.iter().map(|col| incoming[col].clone()).collect();
        let key = keys.iter().map(display).collect::<Vec<_>>().join("\0");
        if bulk {
            insert_row(db, spec.table, "IGNORE", &incoming)?;
            if name == "play_events" {
                if let Some(artist) = incoming["artist"].as_str() {
                    db.execute(
                        "UPDATE playevent SET artist = ? WHERE uid = ? AND artist IS NULL",
                        params![artist, &key],
                    )
                    .map_err(|error| error.to_string())?;
                }
            }
        } else {
            if let Some(tomb) = tomb_clock(db, name, &key)? {
                if tomb > hlc {
                    continue;
                }
                clear_tombstone(db, name, &key)?;
            }
            let predicate = assignments(spec.keys, " AND ");
            let sql = format!("SELECT * FROM {} WHERE {predicate} LIMIT 1", spec.table);
            let previous = read_rows(db, &sql, params_from_iter(keys.iter().map(to_sql)))?.pop();
            if let Some(previous) = previous {
                let local_clock = clock(&previous);
                match name {
                    "play_sessions" | "play_events" => {
                        let mut merged = merge_play(name, &previous, &incoming);
                        if same(&merged, &previous, spec.data) {
                            continue;
                        }
                        merged["dirty"] = json!(i32::from(!same(&merged, &incoming, spec.data)));
                        merged["hlc"] = json!(hlc.max(local_clock));
                        incoming = merged;
                    }
                    _ => {
                        let remote = payload["remote_device"].as_str().unwrap_or_default();
                        let local = payload["device"].as_str().unwrap_or_default();
                        if hlc < local_clock
                            || (hlc == local_clock && !compare_text(remote, local).is_gt())
                        {
                            continue;
                        }
                    }
                }
                let columns = [spec.data, &["hlc", "dirty"]].concat();
                let set = assignments(&columns, ", ");
                let sql = format!("UPDATE {} SET {set} WHERE {predicate}", spec.table);
                db.execute(
                    &sql,
                    params_from_iter(
                        columns
                            .iter()
                            .map(|col| to_sql(&incoming[col]))
                            .chain(keys.iter().map(to_sql)),
                    ),
                )
                .map_err(|error| error.to_string())?;
            } else {
                insert_row(db, spec.table, "ABORT", &incoming)?;
            }
        }
        if name == "queue_snapshots" {
            rebuild_snapshot(db, &incoming)?;
        }
        applied += 1;
    }
    Ok(json!({"count": applied}))
}

fn tomb_clock(db: &Connection, name: &str, key: &str) -> Result<Option<i64>, String> {
    db.query_row(
        "SELECT COALESCE(hlc, 0) FROM sync_tombstone WHERE entity = ? AND key = ?",
        params![name, key],
        |row| row.get(0),
    )
    .optional()
    .map_err(|error| error.to_string())
}

fn merge_tombstone(db: &Connection, record: &Value, bulk: bool) -> Result<(), String> {
    let name = text_field(record, "entity")?;
    let spec = entity(name)?;
    let key = display(&record["key"]);
    let hlc = clock(record);
    if !bulk {
        let keys: Vec<_> = key.split('\0').collect();
        if keys.len() != spec.keys.len() {
            return Ok(());
        }
        let predicate = assignments(spec.keys, " AND ");
        let table = spec.table;
        let local: Option<i64> = db
            .query_row(
                &format!("SELECT COALESCE(hlc, 0) FROM {table} WHERE {predicate} LIMIT 1"),
                params_from_iter(&keys),
                |row| row.get(0),
            )
            .optional()
            .map_err(|error| error.to_string())?;
        if let Some(local) = local {
            if hlc <= local {
                return Ok(());
            }
            db.execute(
                &format!("DELETE FROM {table} WHERE {predicate}"),
                params_from_iter(&keys),
            )
            .map_err(|error| error.to_string())?;
            if name == "queue_snapshots" {
                db.execute(
                    "DELETE FROM queue_snapshot_song WHERE snapshot_id = ?",
                    [&key],
                )
                .map_err(|error| error.to_string())?;
            }
        }
        if tomb_clock(db, name, &key)?.is_some_and(|previous| hlc <= previous) {
            return Ok(());
        }
    }
    let conflict = if bulk { "IGNORE" } else { "REPLACE" };
    insert_row(
        db,
        "sync_tombstone",
        conflict,
        &json!({"entity": name, "key": key, "hlc": hlc, "dirty": 0}),
    )
}

pub(super) fn rename_song_tombstones(
    db: &Connection,
    mapping: &Map<String, Value>,
) -> Result<(), String> {
    let records = read_rows(
        db,
        "SELECT entity, key, hlc, dirty FROM sync_tombstone
         WHERE entity IN ('favorites', 'hidden', 'suggestless', 'merged_songs', 'playlist_songs')",
        [],
    )?;
    for mut record in records {
        let entity = text_field(&record, "entity")?;
        let key = text_field(&record, "key")?;
        let Some(target) =
            crate::sync::remap_tombstone_key(entity, key, mapping).filter(|target| target != key)
        else {
            continue;
        };
        let entity = entity.to_owned();
        let dirty = record["dirty"].as_i64().unwrap_or_default();
        db.execute(
            "DELETE FROM sync_tombstone WHERE entity = ? AND key = ?",
            params![entity, key],
        )
        .map_err(|error| error.to_string())?;
        let clock = clock(&record);
        let previous = tomb_clock(db, &entity, &target)?;
        record["key"] = json!(target);
        merge_tombstone(db, &record, false)?;
        if dirty != 0 && previous.is_none_or(|previous| clock > previous) {
            db.execute(
                "UPDATE sync_tombstone SET dirty = 1 WHERE entity = ? AND key = ? AND hlc = ?",
                params![entity, target, clock],
            )
            .map_err(|error| error.to_string())?;
        }
    }
    Ok(())
}

fn rebuild_snapshot(db: &Connection, record: &Value) -> Result<(), String> {
    let id = display(&record["id"]);
    db.execute(
        "DELETE FROM queue_snapshot_song WHERE snapshot_id = ?",
        [&id],
    )
    .map_err(|error| error.to_string())?;
    let songs: Option<Vec<Value>> = record["songs_json"]
        .as_str()
        .and_then(|json| serde_json::from_str(json).ok());
    for (position, song) in songs.unwrap_or_default().iter().enumerate() {
        db.execute("INSERT INTO queue_snapshot_song (snapshot_id, song_filename, position) VALUES (?, ?, ?)",
            params![id, display(song), position]).map_err(|error| error.to_string())?;
    }
    Ok(())
}

fn apply_queue(db: &Connection, record: &Value) -> Result<Value, String> {
    let id = record["id"].as_str().unwrap_or("current");
    let hlc = clock(record);
    let newer: bool = db
        .query_row(
            "SELECT EXISTS(SELECT 1 FROM current_queue WHERE id = ? AND dirty = 0 AND hlc > ?)",
            params![id, hlc],
            |row| row.get(0),
        )
        .map_err(|error| error.to_string())?;
    if !newer {
        db.execute("INSERT OR REPLACE INTO current_queue (id, queue_json, updated_at, hlc, dirty) VALUES (?, ?, ?, ?, 0)",
            params![id, record["queue_json"].as_str(), record["updated_at"].as_f64(), hlc])
            .map_err(|error| error.to_string())?;
    }
    Ok(json!({"applied": !newer}))
}

fn same(a: &Value, b: &Value, cols: &[&str]) -> bool {
    cols.iter().all(|col| {
        a[col] == b[col]
            || a[col]
                .as_f64()
                .zip(b[col].as_f64())
                .is_some_and(|(a, b)| a == b)
    })
}

fn sanitize_event(row: &mut Map<String, Value>) -> bool {
    if ["uid", "session_id", "song_filename"]
        .iter()
        .any(|col| row[*col].as_str().is_none_or(str::is_empty))
        || row["timestamp"].as_f64().is_none()
    {
        return false;
    }
    let number = |col: &str| row[col].as_f64().unwrap_or_default().max(0.0);
    let total = number("total_length");
    let mut duration = number("duration_played");
    if total > 0.0 && duration > total * 1.05 + 10.0 {
        duration = total;
    }
    let ratio = if total > 0.0 {
        (duration / total).min(1.0)
    } else {
        number("play_ratio")
    };
    for (col, value) in [
        ("total_length", total),
        ("duration_played", duration),
        ("play_ratio", ratio),
        ("foreground_duration", number("foreground_duration")),
        ("background_duration", number("background_duration")),
    ] {
        row.insert(col.into(), json!(value));
    }
    if !row["artist"]
        .as_str()
        .is_some_and(crate::listening::known_artist)
    {
        row.insert("artist".into(), Value::Null);
    }
    true
}

fn merge_play(name: &str, a: &Value, b: &Value) -> Value {
    let pick = |col: &str, f: fn(f64, f64) -> f64| match (a[col].as_f64(), b[col].as_f64()) {
        (Some(a), Some(b)) => json!(f(a, b)),
        (a, b) => json!(a.or(b)),
    };
    let text = |col: &str, skip: Option<&str>, minimum: bool| {
        let a = a[col].as_str();
        let b = b[col].as_str();
        let left = a.filter(|value| Some(*value) != skip);
        let right = b.filter(|value| Some(*value) != skip);
        let preferred = match (left, right) {
            (None | Some(""), _) => right,
            (_, None | Some("")) => left,
            (Some(left), Some(right)) => {
                let order = compare_text(left, right);
                if (minimum && order.is_le()) || (!minimum && order.is_ge()) {
                    Some(left)
                } else {
                    Some(right)
                }
            }
        };
        if skip.is_some() {
            preferred.or(a).or(b)
        } else {
            preferred
        }
    };
    if name == "play_sessions" {
        return json!({
            "start_time": pick("start_time", f64::min), "end_time": pick("end_time", f64::max),
            "platform": text("platform", Some("unknown"), false), "device_id": text("device_id", None, true),
        });
    }

    let max = |col: &str| {
        a[col]
            .as_f64()
            .unwrap_or_default()
            .max(b[col].as_f64().unwrap_or_default())
    };
    let duration = max("duration_played");
    let total = max("total_length");
    let name_key = |row: &Value| {
        format!(
            "{}{}",
            display(&row["session_id"]),
            display(&row["song_filename"])
        )
    };
    let incoming_wins = clock(b)
        .cmp(&clock(a))
        .then_with(|| compare_text(&name_key(b), &name_key(a)))
        .is_gt();
    let (winner, other) = if incoming_wins { (b, a) } else { (a, b) };
    // The copy that heard more of the listen saw how it ended.
    let (fuller, shorter) = if b["duration_played"].as_f64().unwrap_or_default()
        > a["duration_played"].as_f64().unwrap_or_default()
    {
        (b, a)
    } else {
        (a, b)
    };
    let either = |first: &Value, second: &Value, col: &str| {
        if first[col].is_null() {
            second[col].clone()
        } else {
            first[col].clone()
        }
    };
    let mut merged = json!({
        "session_id": winner["session_id"], "song_filename": winner["song_filename"],
        "timestamp": max("timestamp"), "duration_played": duration, "total_length": total,
        "play_ratio": if total > 0.0 { (duration / total).min(1.0) } else { max("play_ratio") },
        "foreground_duration": max("foreground_duration"), "background_duration": max("background_duration"),
        "source": text("source", None, false),
        "queue_id": winner["queue_id"].as_str().or_else(|| other["queue_id"].as_str()),
        "artist": text("artist", None, false),
    });
    for col in [
        "origin",
        "entry",
        "start_position",
        "track_length",
        "tz_offset",
    ] {
        merged[col] = either(winner, other, col);
    }
    for col in ["exit", "end_position"] {
        merged[col] = either(fuller, shorter, col);
    }
    for col in ["seek_count", "seek_forward", "seek_back", "pause_count"] {
        merged[col] = match (a[col].as_f64(), b[col].as_f64()) {
            (Some(left), Some(right)) if left >= right => a[col].clone(),
            (Some(_), Some(_)) | (None, Some(_)) => b[col].clone(),
            _ => a[col].clone(),
        };
    }
    merged
}

pub(super) const APPLY_ENTITIES: [(&str, &str, bool); 13] = [
    ("play_sessions", "play_stats", true),
    ("play_events", "play_stats", true),
    ("favorites", "favorites", false),
    ("suggestless", "suggestless", false),
    ("hidden", "hidden", false),
    ("playlists", "playlists", false),
    ("playlist_songs", "playlists", false),
    ("merged_groups", "merged_songs", false),
    ("merged_songs", "merged_songs", false),
    ("artist_art", "artist_art", false),
    ("album_art", "album_art", false),
    ("queue_snapshots", "queue_history", false),
    ("current_queue", "current_queue", false),
];

/// Settings writes are returned for the platform preference store.
#[derive(serde::Serialize)]
pub struct SyncApplyResult {
    pub total: usize,
    pub done: usize,
    pub max_hlc: i64,
    pub queue: Option<Value>,
    pub settings: Vec<Value>,
    pub learned_identities: usize,
}

pub(super) fn apply_payload(
    data: &mut Connection,
    stats: &mut Connection,
    request: &Value,
) -> Result<SyncApplyResult, String> {
    let payload = &request["payload"];
    if !payload.is_object() {
        return Err("missing sync changeset payload".into());
    }

    let remote = payload["device_id"].as_str().unwrap_or_default();
    let local = text_field(request, "device")?;
    let bulk = request["bulk"].as_bool().unwrap_or_default();
    let categories = request["categories"].as_array();
    let enabled = |category: &str| categories.is_none_or(|list| list.iter().any(|c| c == category));
    let timestamp = request["now_ms"].as_i64().unwrap_or_default() as f64 / 1000.0;

    let remapped;
    let (mapping, learned_identities) = prepare_song_remaps(data, payload)?;
    let mut tombstones = Map::new();
    if payload["records"]["tombstones"]
        .as_array()
        .is_some_and(|rows| !rows.is_empty())
    {
        for name in crate::sync::collect_song_names(
            &json!({"tombstones": payload["records"]["tombstones"]}),
        ) {
            let verified = crate::identity::stable_remote_name(&name)
                || payload["identity"]
                    .get(&name)
                    .and_then(crate::identity::fingerprint)
                    .is_some();
            let target = if verified {
                mapping.get(&name).cloned().unwrap_or(Value::Null)
            } else {
                Value::Null
            };
            tombstones.insert(name, target);
        }
    }
    let changed = [&mapping, &tombstones].into_iter().any(|names| {
        names
            .iter()
            .any(|(name, target)| target.as_str() != Some(name.as_str()))
    });
    let records = if changed {
        remapped = crate::sync::remap_song_names_with_tombstones(
            &payload["records"],
            &mapping,
            &tombstones,
        );
        &remapped
    } else {
        &payload["records"]
    };
    let insert_only = bulk && !changed;

    let values = |entity: &str| {
        records[entity]
            .as_array()
            .map(Vec::as_slice)
            .unwrap_or_default()
    };

    if let Some(tracks) = payload["remote_tracks"].as_object() {
        in_transaction(data, |db| {
            for (name, row) in tracks {
                if !name.starts_with("youtube:") || !row.is_object() || row["remote_id"].is_null() {
                    continue;
                }
                let id = display(&row["remote_id"]);
                if id.is_empty() {
                    continue;
                }
                let title = row
                    .get("title")
                    .filter(|v| !v.is_null())
                    .map(display)
                    .unwrap_or_default();
                let title = if title.trim().is_empty() {
                    &id
                } else {
                    title.trim()
                };
                let tag = |key| {
                    row.get(key)
                        .filter(|value| !value.is_null())
                        .map(display)
                        .unwrap_or_default()
                };
                insert_row(
                    db,
                    "remote_song",
                    "IGNORE",
                    &json!({
                        "filename": name, "remote_id": id, "title": title, "artist": tag("artist"),
                        "album": tag("album"), "cover_url": row["cover_url"], "duration_ms": row["duration_ms"],
                        "is_available": row.get("is_available").filter(|value| !value.is_null()).cloned().unwrap_or(json!(1)),
                        "updated_at": timestamp,
                    }),
                )?;
            }
            Ok(())
        })?;
    }

    let number = |value: &Value| {
        value
            .as_i64()
            .or_else(|| value.as_f64().map(|x| x as i64))
            .unwrap_or_default()
    };
    let max_hlc = records
        .as_object()
        .into_iter()
        .flat_map(|records| records.values())
        .filter_map(Value::as_array)
        .flatten()
        .map(|row| number(&row["hlc"]))
        .fold(number(&payload["max_hlc"]), i64::max);
    if max_hlc > 0 {
        crate::hlc::observe(max_hlc);
    }

    let mut total = 0;
    let mut done = 0;
    let apply = |db: &mut Connection, entity: &str, list: &[Value]| -> Result<usize, String> {
        let mut count = 0;
        for chunk in list.chunks(500) {
            let batch =
                json!({"entity": entity, "rows": chunk, "remote_device": remote, "device": local});
            let outcome = in_transaction(db, |db| apply_records(db, &batch, insert_only))?;
            count += if insert_only {
                outcome["count"].as_u64().unwrap_or_default() as usize
            } else {
                chunk.len()
            };
        }
        Ok(count)
    };
    let mut queue = None;
    for (entity, category, is_stats) in APPLY_ENTITIES {
        if !enabled(category) {
            continue;
        }
        let list = values(entity);
        total += list.len();
        let rows: Vec<_> = list.iter().filter(|row| row.is_object()).cloned().collect();
        if entity == "current_queue" && !bulk {
            if remote != local {
                let known = request["stashed_queue"]
                    .as_str()
                    .and_then(|raw| serde_json::from_str::<Value>(raw).ok())
                    .and_then(|row| row.is_object().then(|| number(&row["hlc"])));
                queue = rows
                    .iter()
                    .filter(|row| row["queue_json"].is_string())
                    .fold(None::<&Value>, |best, row| {
                        if best.is_none_or(|best| number(&row["hlc"]) > number(&best["hlc"])) {
                            Some(row)
                        } else {
                            best
                        }
                    })
                    .filter(|row| known.is_none_or(|known| number(&row["hlc"]) > known))
                    .cloned();
            }
            done += rows.len();
        } else {
            done += apply(
                if is_stats { &mut *stats } else { &mut *data },
                entity,
                &rows,
            )?;
        }
    }

    for (db, store_stats) in [(stats, true), (data, false)] {
        let tombstones: Vec<_> = values("tombstones")
            .iter()
            .filter(|row| {
                APPLY_ENTITIES.iter().any(|(entity, category, is_stats)| {
                    row["entity"] == *entity && *is_stats == store_stats && enabled(category)
                })
            })
            .cloned()
            .collect();
        total += tombstones.len();
        done += apply(db, "tombstones", &tombstones)?;
    }

    let settings = if enabled("settings") {
        let list = values("settings");
        total += list.len();
        list.iter().filter(|row| row.is_object()).cloned().collect()
    } else {
        Vec::new()
    };
    Ok(SyncApplyResult {
        total,
        done,
        max_hlc,
        queue,
        settings,
        learned_identities,
    })
}

fn prepare_song_remaps(
    data: &mut Connection,
    payload: &Value,
) -> Result<(Map<String, Value>, usize), String> {
    super::identity::resolve_external(
        data,
        crate::sync::collect_song_names(&payload["records"]),
        payload["identity"].as_object(),
        payload["local_tracks"].as_object(),
    )
}

pub(super) fn build_payloads(
    data: &mut Connection,
    stats: &mut Connection,
    request: &Value,
) -> Result<Value, String> {
    use crate::sync_payload::{
        assemble, SyncPayloadKind, SyncPayloadRequest, SyncRecord, SYNCABLE_SETTINGS_KEYS,
    };
    let config: SyncPayloadRequest =
        serde_json::from_value(request.clone()).map_err(|error| error.to_string())?;
    let mut collected = Vec::new();
    let delta = matches!(config.kind, SyncPayloadKind::Delta);
    let cutoff = tombstone_cutoff(request["now_ms"].as_i64().unwrap_or_default());
    let stamps = [
        clock(&request["stats_clock"]),
        clock(&request["data_clock"]),
    ];
    let allowed = |name: &str| config.categories.iter().any(|category| category == name);
    let mut captured = Vec::new();
    let mut push = |name: &str, record: Value, clear: Option<Value>| -> Result<(), String> {
        collected.push(SyncRecord {
            entity: name.to_owned(),
            record: serde_json::from_value::<Map<String, Value>>(record)
                .map_err(|error| error.to_string())?,
        });
        captured.push(clear);
        Ok(())
    };
    for (db, is_stats, stamp) in [
        (&mut *stats, true, stamps[0]),
        (&mut *data, false, stamps[1]),
    ] {
        let mut entities: Vec<_> = APPLY_ENTITIES
            .iter()
            .filter(|(_, cat, owner)| *owner == is_stats && allowed(cat))
            .map(|(name, _, _)| *name)
            .collect();
        entities.push("tombstones");
        in_transaction(db, |store| {
            change_tracking(store, &json!({"entities": entities, "hlc": stamp}), "stamp")
        })?;
    }
    for (name, category, is_stats) in APPLY_ENTITIES {
        if !allowed(category) {
            continue;
        }
        let db = if is_stats { &*stats } else { &*data };
        let spec = entity(name)?;
        let records = collect(db, &json!({"entity": name, "dirty_only": delta}))?;
        for row in rows(&records, "rows")? {
            if name == "play_events" && row["uid"].is_null() {
                continue;
            }
            let keys: Vec<_> = spec.keys.iter().map(|key| &row[key]).collect();
            push(
                name,
                row.clone(),
                Some(json!({"stats": is_stats, "entity": name, "keys": keys, "hlc": clock(row)})),
            )?;
        }
    }
    for (db, is_stats) in [(&*stats, true), (&*data, false)] {
        let records = collect(db, &json!({"entity": "tombstones", "dirty_only": delta}))?;
        for row in rows(&records, "rows")? {
            let hlc = clock(row);
            if (!delta && hlc < cutoff)
                || !APPLY_ENTITIES
                    .iter()
                    .any(|(name, cat, _)| row["entity"] == *name && allowed(cat))
            {
                continue;
            }
            push(
                "tombstones",
                json!({"entity": row["entity"], "key": row["key"], "hlc": hlc}),
                Some(
                    json!({"stats": is_stats, "entity": "tombstones", "keys": [row["entity"], row["key"]], "hlc": hlc}),
                ),
            )?;
        }
    }
    if allowed("settings") {
        let metadata = collect(data, &json!({"entity": "settings", "dirty_only": delta}))?;
        let metadata = rows(&metadata, "rows")?;
        let keys: Vec<_> = if delta {
            metadata
                .iter()
                .filter_map(|row| row["key"].as_str())
                .filter(|key| SYNCABLE_SETTINGS_KEYS.contains(key))
                .collect()
        } else {
            SYNCABLE_SETTINGS_KEYS.to_vec()
        };
        for key in keys {
            let value = &request["settings"][key];
            if value.is_null() {
                continue;
            }
            let meta = metadata.iter().find(|row| row["key"] == key);
            let hlc = meta.map(clock).unwrap_or_default();
            push(
                "settings",
                json!({"key": key, "value": value, "hlc": hlc}),
                meta.map(
                    |_| json!({"stats": false, "entity": "settings", "keys": [key], "hlc": hlc}),
                ),
            )?;
        }
    }
    let mut clears = captured.into_iter();
    let mut result = Vec::new();
    for batch in assemble(SyncPayloadRequest {
        rows: collected,
        ..config
    })? {
        let mut payload = serde_json::to_value(batch.payload).map_err(|error| error.to_string())?;
        attach_song_metadata(data, &mut payload)?;
        let acknowledged: Vec<_> = clears.by_ref().take(batch.count).flatten().collect();
        result.push(json!({"payload": payload, "clears": acknowledged, "count": batch.count}));
    }
    Ok(json!({"batches": result}))
}

pub(super) fn tombstone_cutoff(now_ms: i64) -> i64 {
    now_ms
        .saturating_sub(180 * 86_400_000)
        .saturating_mul(1 << 16)
}

fn attach_song_metadata(data: &Connection, payload: &mut Value) -> Result<(), String> {
    let song_names = crate::sync::collect_song_names(&payload["records"]);
    let names: Vec<_> = song_names.iter().collect();
    let mut identity = Map::new();
    for chunk in names.chunks(400) {
        let sql = format!(
            "SELECT filename, cid FROM song_identity WHERE filename IN ({})",
            vec!["?"; chunk.len()].join(",")
        );
        for row in read_rows(data, &sql, params_from_iter(chunk.iter().copied()))? {
            identity.insert(text_field(&row, "filename")?.to_owned(), row["cid"].clone());
        }
    }
    if !identity.is_empty() {
        payload["identity"] = Value::Object(identity);
    }
    let unverified = song_names
        .iter()
        .filter(|name| {
            !name.starts_with("youtube:")
                && payload["identity"]
                    .get(*name)
                    .and_then(crate::identity::fingerprint)
                    .is_none()
        })
        .cloned()
        .collect();
    let mut metadata = super::identity::song_metadata(data, &unverified)?;
    metadata.retain(|name, row| crate::identity::TrackEvidence::from_row(name, row).is_some());
    if !metadata.is_empty() {
        payload["local_tracks"] = Value::Object(metadata);
    }
    let remote: Vec<_> = names
        .into_iter()
        .filter(|name| name.starts_with("youtube:"))
        .collect();
    let mut tracks = Map::new();
    for chunk in remote.chunks(400) {
        let sql = format!("SELECT filename, remote_id, title, artist, album, cover_url, duration_ms, is_available FROM remote_song WHERE filename IN ({})", vec!["?"; chunk.len()].join(","));
        for mut row in read_rows(data, &sql, params_from_iter(chunk.iter().copied()))? {
            let filename = text_field(&row, "filename")?.to_owned();
            row.as_object_mut().unwrap().remove("filename");
            tracks.insert(filename, row);
        }
    }
    if !tracks.is_empty() {
        payload["remote_tracks"] = Value::Object(tracks);
    }
    Ok(())
}

pub(super) fn acknowledge_payload(
    data: &mut Connection,
    stats: &mut Connection,
    request: &Value,
) -> Result<Value, String> {
    let staged = rows(request, "clears")?;
    for (db, is_stats) in [(stats, true), (data, false)] {
        let rows: Vec<_> = staged
            .iter()
            .filter(|row| row["stats"].as_bool() == Some(is_stats))
            .collect();
        if !rows.is_empty() {
            in_transaction(db, |db| acknowledge(db, &json!({"rows": rows})))?;
        }
    }
    Ok(json!({}))
}
