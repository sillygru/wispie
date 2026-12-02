use std::{fs::File, io::BufReader, path::Path};

use rusqlite::{params, Connection, OpenFlags};
use serde_json::{json, Map, Value};

use super::{backfill_play_event_uids, in_transaction, read_rows, text_field, to_sql, with};

pub(super) fn run(payload: &Value) -> Result<Value, String> {
    let kind = text_field(payload, "kind")?;
    if kind == "prepare_identity" {
        let remote = match payload["identity"].as_object() {
            Some(identity) => identity.clone(),
            None => payload["identity_path"]
                .as_str()
                .map(|path| crate::db::export_backup_song_identity(std::path::Path::new(path)))
                .transpose()?
                .unwrap_or_default(),
        };
        let strict = payload["require_identity"] == true;
        let metadata = if strict {
            backup_track_metadata(payload)?
        } else {
            Map::new()
        };
        let names = remote
            .keys()
            .chain(metadata.keys())
            .cloned()
            .chain(super::string_list(payload, "filenames"))
            .collect();
        return with(payload, |db| {
            let (mapping, _) = if strict {
                super::identity::resolve_external(db, names, Some(&remote), Some(&metadata))?
            } else {
                super::identity::resolve_and_learn(db, names, Some(&remote))?
            };
            Ok(json!({"mapping": mapping}))
        });
    }
    if kind == "queue_history" {
        return with(payload, |db| {
            in_transaction(db, |db| restore_queue_history(db, payload))
        });
    }
    let source = Connection::open_with_flags(
        text_field(payload, "path")?,
        OpenFlags::SQLITE_OPEN_READ_ONLY | OpenFlags::SQLITE_OPEN_NO_MUTEX,
    )
    .map_err(|error| format!("open backup: {error}"))?;
    let additive = payload["additive"]
        .as_bool()
        .ok_or("missing restore mode")?;
    let hlc = payload["hlc"].as_i64().ok_or("missing restore clock")?;
    let mapping = ReferenceMapping::from_payload(payload);
    with(payload, |db| {
        in_transaction(db, |db| {
            match kind {
                "stats" => restore_stats(db, &source, additive, hlc, mapping)?,
                "userdata" => restore_data(db, &source, payload, additive, hlc)?,
                _ => return Err(format!("unknown restore database {kind}")),
            }
            Ok(json!({}))
        })
    })
}

fn restore_queue_history(db: &Connection, payload: &Value) -> Result<Value, String> {
    db.execute_batch("DELETE FROM queue_snapshot_song; DELETE FROM queue_snapshot")
        .map_err(|error| error.to_string())?;
    let mapping = ReferenceMapping::from_payload(payload);
    for row in payload["snapshots"]
        .as_array()
        .ok_or("missing queue history")?
    {
        let id = text_field(row, "id")?;
        let songs: Vec<_> = row["songs"]
            .as_array()
            .ok_or("missing snapshot songs")?
            .iter()
            .filter_map(|song| mapping.resolve(song))
            .collect();
        db.execute(
            "INSERT INTO queue_snapshot (id, name, created_at, source, song_count, songs_json)
             VALUES (?, ?, ?, ?, ?, ?)",
            params![
                id,
                text_field(row, "name")?,
                row["created_at"].as_f64(),
                text_field(row, "source")?,
                songs.len(),
                json!(songs).to_string()
            ],
        )
        .map_err(|error| error.to_string())?;
        let mut insert = db.prepare_cached(
            "INSERT INTO queue_snapshot_song (snapshot_id, song_filename, position) VALUES (?, ?, ?)",
        ).map_err(|error| error.to_string())?;
        for (position, song) in songs.iter().enumerate() {
            insert
                .execute(params![id, song.as_str(), position])
                .map_err(|error| error.to_string())?;
        }
    }
    Ok(json!({}))
}

fn restore_stats(
    db: &Connection,
    source: &Connection,
    additive: bool,
    hlc: i64,
    mapping: ReferenceMapping<'_>,
) -> Result<(), String> {
    if !additive {
        db.execute_batch("DELETE FROM playevent; DELETE FROM playsession")
            .map_err(|error| error.to_string())?;
    }
    copy_table(db, source, "playsession", "IGNORE", mapping)?;
    let rows = read_rows(source, "SELECT * FROM playevent", [])?;
    for mut row in rows {
        let Some(filename) = mapping.resolve(&row["song_filename"]) else {
            continue;
        };
        row["song_filename"] = filename.clone();
        if additive {
            let exists: bool = db.query_row(
                "SELECT EXISTS(SELECT 1 FROM playevent WHERE session_id = ? AND song_filename = ? AND timestamp = ?)",
                params![to_sql(&row["session_id"]), to_sql(&row["song_filename"]), to_sql(&row["timestamp"])],
                |row| row.get(0),
            ).map_err(|error| error.to_string())?;
            if exists {
                if let Some(artist) = row["artist"]
                    .as_str()
                    .filter(|name| crate::listening::known_artist(name))
                {
                    db.execute(
                        "UPDATE playevent SET artist = ? WHERE session_id = ? AND song_filename = ?
                         AND timestamp = ? AND artist IS NULL",
                        params![
                            artist,
                            to_sql(&row["session_id"]),
                            to_sql(&row["song_filename"]),
                            to_sql(&row["timestamp"])
                        ],
                    )
                    .map_err(|error| error.to_string())?;
                }
                continue;
            }
        }
        row.as_object_mut()
            .ok_or("invalid play event row")?
            .remove("id");
        insert_row(db, "playevent", "ABORT", &row)?;
    }
    backfill_play_event_uids(db)?;
    mark_dirty(db, "playsession", hlc)?;
    mark_dirty(db, "playevent", hlc)
}

fn restore_data(
    db: &Connection,
    source: &Connection,
    payload: &Value,
    additive: bool,
    hlc: i64,
) -> Result<(), String> {
    let categories = super::string_list(payload, "categories");
    for (category, tables) in [
        ("favorites", &["favorite"][..]),
        ("suggestless", &["suggestless"][..]),
        ("hidden", &["hidden"][..]),
        ("userdata", &["userdata"][..]),
        (
            "recommendations",
            &["recommendation_preference", "recommendation_removal"][..],
        ),
        ("playlists", &["playlist", "playlist_song"][..]),
        ("mergedGroups", &["merged_song_group", "merged_song"][..]),
        ("", &["artist_art", "album_art"][..]),
    ] {
        if !category.is_empty() && !categories.iter().any(|item| item == category) {
            continue;
        }
        if !additive {
            for table in tables.iter().rev() {
                db.execute(&format!("DELETE FROM {table}"), [])
                    .map_err(|error| error.to_string())?;
            }
        }
        for &table in tables {
            let mandatory = matches!(
                table,
                "favorite" | "suggestless" | "hidden" | "playlist" | "playlist_song"
            );
            if mandatory || table_exists(source, table)? {
                let conflict = match table {
                    "userdata" | "recommendation_preference" | "artist_art" | "album_art" => {
                        "REPLACE"
                    }
                    _ => "IGNORE",
                };
                copy_table(
                    db,
                    source,
                    table,
                    conflict,
                    ReferenceMapping::from_payload(payload),
                )?;
            }
            if table == "playlist" {
                db.execute("DELETE FROM youtube_playlist_link WHERE local_playlist_id NOT IN (SELECT id FROM playlist)", [])
                    .map_err(|error| error.to_string())?;
            }
            if matches!(table, "favorite" | "playlist_song") && table_exists(source, "remote_song")?
            {
                import_remote_songs(db, source, table)?;
            }
            if !matches!(category, "userdata" | "recommendations") {
                mark_dirty(db, table, hlc)?;
            }
        }
    }

    Ok(())
}

fn import_remote_songs(db: &Connection, source: &Connection, table: &str) -> Result<(), String> {
    let column = if table == "favorite" {
        "filename"
    } else {
        "song_filename"
    };
    let sql = format!(
        "SELECT * FROM remote_song WHERE filename IN
        (SELECT {column} FROM {table} WHERE substr({column}, 1, 8) = 'youtube:')"
    );
    for row in read_rows(source, &sql, [])? {
        insert_row(db, "remote_song", "REPLACE", &row)?;
    }
    Ok(())
}

pub(super) fn table_exists(db: &Connection, name: &str) -> Result<bool, String> {
    db.query_row(
        "SELECT EXISTS(SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?)",
        [name],
        |row| row.get(0),
    )
    .map_err(|error| error.to_string())
}

fn copy_table(
    db: &Connection,
    source: &Connection,
    table: &str,
    conflict: &str,
    mapping: ReferenceMapping<'_>,
) -> Result<(), String> {
    for mut row in read_rows(source, &format!("SELECT * FROM {table}"), [])? {
        if table == "playlist_song" {
            row.as_object_mut()
                .ok_or("invalid backup row")?
                .remove("id");
        }
        let field = match table {
            "favorite" | "suggestless" | "hidden" | "merged_song" => Some("filename"),
            "playlist_song" => Some("song_filename"),
            "merged_song_group" => Some("priority_filename"),
            _ => None,
        };
        if let Some(field) = field.filter(|field| row.get(field).is_some()) {
            if let Some(name) = mapping.resolve(&row[field]) {
                row[field] = name.clone();
            } else if table == "merged_song_group" {
                row[field] = Value::Null;
            } else {
                continue;
            }
        }
        insert_row(db, table, conflict, &row)?;
    }
    Ok(())
}

#[derive(Clone, Copy)]
struct ReferenceMapping<'a> {
    mapping: Option<&'a Map<String, Value>>,
    strict: bool,
}

impl<'a> ReferenceMapping<'a> {
    fn from_payload(payload: &'a Value) -> Self {
        Self {
            mapping: payload["mapping"].as_object(),
            strict: payload["require_identity"] == true,
        }
    }

    fn resolve(self, name: &'a Value) -> Option<&'a Value> {
        let Some(filename) = name.as_str() else {
            return Some(name);
        };
        match self.mapping.and_then(|rows| rows.get(filename)) {
            Some(target) => target.is_string().then_some(target),
            None if self.strict && !crate::identity::stable_remote_name(filename) => None,
            None => Some(name),
        }
    }
}

fn backup_track_metadata(payload: &Value) -> Result<Map<String, Value>, String> {
    let mut tracks = Map::new();
    if let Some(root) = payload["backup_root"].as_str() {
        match File::open(Path::new(root).join("songs.json")) {
            Ok(file) => {
                let songs: Vec<Value> =
                    serde_json::from_reader(BufReader::new(file)).unwrap_or_default();
                for row in songs {
                    if let Some(name) = row["filename"].as_str() {
                        tracks.insert(name.to_owned(), row);
                    }
                }
            }
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => {}
            Err(error) => return Err(error.to_string()),
        }
    }
    if let Some(path) = payload["identity_path"].as_str() {
        let source = Connection::open_with_flags(path, OpenFlags::SQLITE_OPEN_READ_ONLY)
            .map_err(|error| format!("open backup: {error}"))?;
        if table_exists(&source, "song")? {
            for row in read_rows(
                &source,
                "SELECT filename, title, artist, album, duration_ms FROM song",
                [],
            )? {
                let filename = text_field(&row, "filename")?;
                if crate::identity::TrackEvidence::from_row(filename, &row).is_some() {
                    tracks.insert(filename.to_owned(), row);
                }
            }
        }
    }
    Ok(tracks)
}

pub(super) fn insert_row(
    db: &Connection,
    table: &str,
    conflict: &str,
    row: &Value,
) -> Result<(), String> {
    let row = row.as_object().ok_or("expected a row object")?;
    let columns = row
        .keys()
        .map(|key| quote_identifier(key))
        .collect::<Vec<_>>()
        .join(", ");
    let placeholders = vec!["?"; row.len()].join(", ");
    let sql = format!("INSERT OR {conflict} INTO {table} ({columns}) VALUES ({placeholders})");
    db.prepare_cached(&sql)
        .and_then(|mut stmt| stmt.execute(rusqlite::params_from_iter(row.values().map(to_sql))))
        .map_err(|error| format!("restore {table}: {error}"))?;
    Ok(())
}

pub(super) fn quote_identifier(name: &str) -> String {
    format!("\"{}\"", name.replace('"', "\"\""))
}

fn mark_dirty(db: &Connection, table: &str, hlc: i64) -> Result<(), String> {
    db.execute(
        &format!("UPDATE {table} SET dirty = 1, hlc = COALESCE(hlc, ?)"),
        [hlc],
    )
    .map_err(|error| error.to_string())?;
    Ok(())
}
