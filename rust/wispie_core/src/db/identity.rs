use std::collections::{HashMap, HashSet};
use std::io::ErrorKind;
use std::path::Path;

use rusqlite::{params, params_from_iter, Connection, OptionalExtension};
use serde::Serialize;
use serde_json::{json, Map, Value};

use super::{connection_id, in_transaction, lock, read_rows, song_files, with};
use crate::{
    content_id,
    identity::{fingerprint, stable_remote_name, IdentityRow, TrackEvidence},
};

pub(super) fn run(payload: &Value) -> Result<Value, String> {
    match super::text_field(payload, "op")? {
        "filenames" => with(payload, |db| {
            let rows = read_rows(
                db,
                "SELECT filename FROM song_identity WHERE status = 0",
                [],
            )?;
            let names: Vec<_> = rows.iter().map(|row| &row["filename"]).collect();
            Ok(json!({"filenames": names}))
        }),
        "resolve" => {
            let names = super::string_list(payload, "filenames")
                .into_iter()
                .collect();
            with(payload, |db| {
                resolve_and_learn(db, names, None).map(|(mapping, _)| json!({"mapping": mapping}))
            })
        }
        "list" => with(payload, |db| {
            Ok(
                json!({"rows": read_rows(db, "SELECT filename, cid, mtime, status FROM song_identity", [])?}),
            )
        }),
        "scan" => {
            let files: Vec<(String, String)> = serde_json::from_value(payload["files"].clone())
                .map_err(|error| error.to_string())?;
            let cached = with(payload, |db| stamps(db, &files))?;
            let scan = inspect_files(&files, &cached, payload["force"] == true);
            with(payload, |db| save_scan(db, &scan, super::local_timestamp()))?;
            Ok(json!({"present": scan.present, "hashed": scan.hashed}))
        }
        op @ ("upsert" | "learn" | "status") => with(payload, |db| legacy_write(db, payload, op)),
        op => Err(format!("unknown identity operation {op}")),
    }
}

fn legacy_write(db: &mut Connection, payload: &Value, op: &str) -> Result<Value, String> {
    use super::text_field;
    in_transaction(db, |db| {
        match op {
            "upsert" | "learn" => {
                let sql = if op == "learn" {
                    "INSERT OR IGNORE INTO song_identity (filename, cid, mtime, status, seen_at) VALUES (?, ?, ?, ?, ?)"
                } else {
                    "INSERT OR REPLACE INTO song_identity (filename, cid, mtime, status, seen_at) VALUES (?, ?, ?, ?, ?)"
                };
                let now = payload["now"]
                    .as_f64()
                    .ok_or("missing identity timestamp")?;
                let mut statement = db.prepare_cached(sql).map_err(|error| error.to_string())?;
                for row in payload["rows"].as_array().ok_or("missing identities")? {
                    let status = if op == "learn" {
                        1
                    } else {
                        row["status"].as_i64().unwrap_or(0)
                    };
                    statement
                        .execute(params![
                            text_field(row, "filename")?,
                            text_field(row, "cid")?,
                            row["mtime"].as_f64(),
                            status,
                            now
                        ])
                        .map_err(|error| error.to_string())?;
                }
            }
            "status" => {
                let status = payload["status"]
                    .as_i64()
                    .ok_or("missing identity status")?;
                let mut statement = db
                    .prepare_cached("UPDATE song_identity SET status = ? WHERE filename = ?")
                    .map_err(|error| error.to_string())?;
                for name in super::string_list(payload, "filenames") {
                    statement
                        .execute(params![status, name])
                        .map_err(|error| error.to_string())?;
                }
            }
            _ => return Err(format!("unknown identity operation {op}")),
        }
        Ok(json!({}))
    })
}

pub(super) fn stamps(
    db: &Connection,
    files: &[(String, String)],
) -> Result<HashMap<String, String>, String> {
    let mut statement = db
        .prepare_cached("SELECT file_stamp FROM song_identity WHERE filename = ? AND status = 0")
        .map_err(|error| error.to_string())?;
    let mut stamps = HashMap::new();
    for (name, _) in files {
        let stamp = statement
            .query_row([name], |row| row.get::<_, Option<String>>(0))
            .optional()
            .map_err(|error| error.to_string())?;
        if let Some(Some(stamp)) = stamp {
            stamps.insert(name.clone(), stamp);
        }
    }
    Ok(stamps)
}

pub(super) struct Scan {
    pub present: Vec<String>,
    hashed: usize,
    updates: Vec<(String, String, Option<String>)>,
}

pub(super) fn inspect_files(
    files: &[(String, String)],
    cached: &HashMap<String, String>,
    force: bool,
) -> Scan {
    let mut scan = Scan {
        present: Vec::with_capacity(files.len()),
        hashed: 0,
        updates: Vec::new(),
    };
    for (name, path) in files {
        let metadata = match std::fs::metadata(path) {
            Ok(metadata) if metadata.is_file() => metadata,
            // A permissions or I/O error cannot establish that a song is gone.
            Err(error) if error.kind() != ErrorKind::NotFound => {
                scan.present.push(name.clone());
                continue;
            }
            _ => continue,
        };
        scan.present.push(name.clone());
        let stamp = content_id::file_stamp(path, &metadata);
        if !force && stamp.is_some() && cached.get(name) == stamp.as_ref() {
            continue;
        }
        scan.hashed += 1;
        if let Some(cid) = content_id::compute_stable(path, stamp.as_deref()) {
            scan.updates.push((name.clone(), cid, stamp));
        }
    }
    scan
}

pub(super) fn save_scan(db: &mut Connection, scan: &Scan, now: f64) -> Result<(), String> {
    if scan.updates.is_empty() {
        return Ok(());
    }
    in_transaction(db, |db| {
        let mut statement = db
            .prepare_cached(
                "INSERT INTO song_identity (filename, cid, status, seen_at, file_stamp)
             VALUES (?1, ?2, 0, ?3, ?4)
             ON CONFLICT(filename) DO UPDATE SET cid = excluded.cid, status = 0,
                 seen_at = excluded.seen_at, file_stamp = excluded.file_stamp, mtime = NULL",
            )
            .map_err(|error| error.to_string())?;
        for (name, cid, stamp) in &scan.updates {
            statement
                .execute(params![name, cid, now, stamp])
                .map_err(|error| error.to_string())?;
        }
        Ok(())
    })
}

pub(super) fn reconcile_command(payload: &Value) -> Result<Value, String> {
    let data_id = connection_id(payload)?;
    let stats_id = payload["stats_id"]
        .as_u64()
        .ok_or("missing stats connection")?;
    if data_id == stats_id {
        return Err("identity needs distinct library and stats connections".into());
    }
    let present = super::string_list(payload, "present").into_iter().collect();
    let mut connections = lock();
    let [Some(data), Some(stats)] = connections.get_disjoint_mut([&data_id, &stats_id]) else {
        return Err("identity database connection is closed".into());
    };
    let moves = reconcile(
        data,
        stats,
        present,
        payload["complete"] == true,
        super::local_timestamp(),
    )?;
    Ok(json!({"moves": moves}))
}

#[derive(Serialize)]
pub(super) struct Move {
    from: String,
    to: String,
}

pub(super) fn reconcile(
    data: &mut Connection,
    stats: &mut Connection,
    present: HashSet<String>,
    complete: bool,
    now: f64,
) -> Result<Vec<Move>, String> {
    if !complete || present.is_empty() {
        return Ok(Vec::new());
    }
    let candidates = {
        let mut statement = data
            .prepare("SELECT filename, file_stamp FROM song_identity WHERE status = 0")
            .map_err(|error| error.to_string())?;
        let rows = statement
            .query_map([], |row| {
                Ok((row.get::<_, String>(0)?, row.get::<_, Option<String>>(1)?))
            })
            .map_err(|error| error.to_string())?;
        rows.collect::<Result<Vec<_>, _>>()
            .map_err(|error| error.to_string())?
    };
    in_transaction(data, |db| {
        let mut demote = db
            .prepare_cached("UPDATE song_identity SET status = 1 WHERE filename = ?")
            .map_err(|error| error.to_string())?;
        for (name, stamp) in candidates {
            if present.contains(&name) {
                continue;
            }
            if let Some((path, _)) = stamp.as_deref().and_then(|stamp| stamp.split_once('\0')) {
                if !matches!(Path::new(path).try_exists(), Ok(false)) {
                    continue;
                }
            }
            demote.execute([name]).map_err(|error| error.to_string())?;
        }
        Ok(())
    })?;

    let rows = {
        let mut statement = data.prepare(
            "SELECT filename, cid, status FROM song_identity
             WHERE status = 1 OR (status = 0 AND cid IN (SELECT cid FROM song_identity WHERE status = 1))",
        ).map_err(|error| error.to_string())?;
        let rows = statement
            .query_map([], identity_row)
            .map_err(|error| error.to_string())?;
        rows.collect::<Result<Vec<_>, _>>()
            .map_err(|error| error.to_string())?
    };
    let rows: Vec<_> = rows
        .into_iter()
        .filter(|row| row.status != "live" || present.contains(&row.filename))
        .collect();
    let moves: Vec<_> = crate::identity::plan_heals(&rows)
        .into_iter()
        .filter(|(from, _)| !present.contains(from))
        .map(|(from, to)| Move { from, to })
        .collect();
    if moves.is_empty() {
        return Ok(moves);
    }
    let renames: Vec<_> = moves
        .iter()
        .map(|m| (m.from.as_str(), m.to.as_str()))
        .collect();
    let hlc = crate::hlc::now();
    // If the data transaction fails after stats commit, the source is still an
    // orphan and the next pass can retry. Moving play events is idempotent.
    song_files::apply_stats(stats, &renames, hlc)?;
    in_transaction(data, |db| {
        let mut delete = db
            .prepare_cached("DELETE FROM song WHERE filename = ?")
            .map_err(|error| error.to_string())?;
        for &(from, _) in &renames {
            delete.execute([from]).map_err(|error| error.to_string())?;
        }
        song_files::apply_data_rows(db, &renames, hlc, now)
    })?;
    Ok(moves)
}

fn identity_row(row: &rusqlite::Row<'_>) -> rusqlite::Result<IdentityRow> {
    let status = match row.get::<_, i64>(2)? {
        1 => "orphan",
        2 => "alias",
        _ => "live",
    };
    Ok(IdentityRow {
        filename: row.get(0)?,
        cid: row.get(1)?,
        status: status.into(),
        mtime: None,
    })
}

pub(super) fn lookup(
    db: &Connection,
    names: &HashSet<String>,
    remote: Option<&serde_json::Map<String, Value>>,
) -> Result<Vec<IdentityRow>, String> {
    let mut found = HashMap::new();
    let names: Vec<_> = names.iter().collect();
    for chunk in names.chunks(400) {
        let clause = vec!["?"; chunk.len()].join(",");
        let sql =
            format!("SELECT filename, cid, status FROM song_identity WHERE filename IN ({clause})");
        query_rows(db, &sql, chunk.iter().copied(), &mut found)?;
    }
    let cids: HashSet<_> = found
        .values()
        .map(|row| row.cid.clone())
        .chain(remote.into_iter().flat_map(|map| {
            names
                .iter()
                .filter_map(|name| map.get(*name)?.as_str().map(str::to_owned))
        }))
        .collect();
    let cids: Vec<_> = cids.iter().collect();
    for chunk in cids.chunks(400) {
        let clause = vec!["?"; chunk.len()].join(",");
        let sql = format!("SELECT filename, cid, status FROM song_identity WHERE status = 0 AND cid IN ({clause})");
        query_rows(db, &sql, chunk.iter().copied(), &mut found)?;
    }
    Ok(found.into_values().collect())
}

fn query_rows<'a>(
    db: &Connection,
    sql: &str,
    values: impl Iterator<Item = &'a String>,
    output: &mut HashMap<String, IdentityRow>,
) -> Result<(), String> {
    let mut statement = db.prepare_cached(sql).map_err(|error| error.to_string())?;
    let rows = statement
        .query_map(params_from_iter(values), identity_row)
        .map_err(|error| error.to_string())?;
    for row in rows {
        let row = row.map_err(|error| error.to_string())?;
        output.insert(row.filename.clone(), row);
    }
    Ok(())
}

pub(super) fn resolve_and_learn(
    data: &mut Connection,
    names: HashSet<String>,
    remote: Option<&serde_json::Map<String, Value>>,
) -> Result<(serde_json::Map<String, Value>, usize), String> {
    let known = lookup(data, &names, remote)?;
    resolve_known_and_learn(data, &known, names, remote)
}

fn resolve_known_and_learn(
    data: &mut Connection,
    known: &[IdentityRow],
    names: HashSet<String>,
    remote: Option<&Map<String, Value>>,
) -> Result<(Map<String, Value>, usize), String> {
    let (mapping, learned) = crate::identity::resolve_sync_names(known, names, remote);
    if !learned.is_empty() {
        let now = super::local_timestamp();
        in_transaction(data, |db| {
            let mut statement = db.prepare_cached(
                "INSERT OR IGNORE INTO song_identity (filename, cid, status, seen_at) VALUES (?, ?, 1, ?)",
            ).map_err(|error| error.to_string())?;
            for (name, cid) in &learned {
                statement
                    .execute(params![name, cid, now])
                    .map_err(|error| error.to_string())?;
            }
            Ok(())
        })?;
    }
    Ok((mapping, learned.len()))
}

pub(super) fn resolve_external(
    db: &mut Connection,
    names: HashSet<String>,
    fingerprints: Option<&Map<String, Value>>,
    metadata: Option<&Map<String, Value>>,
) -> Result<(Map<String, Value>, usize), String> {
    let cid = |name: &str| {
        fingerprints
            .and_then(|rows| rows.get(name))
            .and_then(fingerprint)
    };
    let (verified, other): (HashSet<String>, HashSet<String>) =
        names.into_iter().partition(|name| cid(name).is_some());
    let known = lookup(db, &verified, fingerprints)?;
    let live: HashSet<_> = known
        .iter()
        .filter(|row| row.status == "live")
        .map(|row| row.filename.as_str())
        .collect();
    let unverified_local = verified
        .iter()
        .filter(|name| !live.contains(name.as_str()))
        .cloned()
        .collect();
    let occupied = song_metadata(db, &unverified_local)?;
    let (mut mapping, learned) =
        resolve_known_and_learn(db, &known, verified.clone(), fingerprints)?;
    // A filename already in the library needs verification before a remote
    // fingerprint can attach to it. An unoccupied name can wait as an orphan.
    for name in verified {
        if occupied.contains_key(&name)
            && !live.contains(name.as_str())
            && mapping
                .get(&name)
                .is_none_or(|target| target.as_str() == Some(name.as_str()))
        {
            mapping.insert(name, Value::Null);
        } else {
            mapping.entry(name.clone()).or_insert(Value::String(name));
        }
    }

    let mut matched = HashMap::new();
    if let Some(metadata) = metadata {
        let candidates: HashSet<_> = other
            .iter()
            .filter_map(|name| TrackEvidence::from_row(name, metadata.get(name)?))
            .collect();
        if !candidates.is_empty() {
            for row in read_rows(
                db,
                "SELECT filename, title, artist, album, duration_ms FROM song",
                [],
            )? {
                let name = super::text_field(&row, "filename")?;
                if let Some(key) =
                    TrackEvidence::from_row(name, &row).filter(|key| candidates.contains(key))
                {
                    // A second candidate makes the fallback ambiguous, even
                    // if one candidate's filename happens to be the same.
                    matched
                        .entry(key)
                        .and_modify(|candidate| *candidate = None)
                        .or_insert_with(|| Some(name.to_owned()));
                }
            }
        }
    }
    for name in other {
        let target = if stable_remote_name(&name) {
            Some(name.clone())
        } else {
            metadata
                .and_then(|rows| TrackEvidence::from_row(&name, rows.get(&name)?))
                .and_then(|key| matched.get(&key)?.clone())
        };
        mapping.insert(name, json!(target));
    }
    Ok((mapping, learned))
}

pub(super) fn song_metadata(
    db: &Connection,
    names: &HashSet<String>,
) -> Result<Map<String, Value>, String> {
    let mut metadata = Map::new();
    let names: Vec<_> = names.iter().collect();
    for chunk in names.chunks(400) {
        let clause = vec!["?"; chunk.len()].join(",");
        let sql = format!("SELECT filename, title, artist, album, duration_ms FROM song WHERE filename IN ({clause})");
        for row in read_rows(db, &sql, params_from_iter(chunk.iter().copied()))? {
            metadata.insert(super::text_field(&row, "filename")?.to_owned(), row);
        }
    }
    Ok(metadata)
}

pub(super) fn export(db: &Connection) -> Result<serde_json::Map<String, Value>, String> {
    if !super::restore::table_exists(db, "song_identity")? {
        return Ok(serde_json::Map::new());
    }
    let mut statement = db
        .prepare("SELECT filename, cid FROM song_identity")
        .map_err(|error| error.to_string())?;
    let rows = statement
        .query_map([], |row| {
            Ok((row.get::<_, String>(0)?, Value::String(row.get(1)?)))
        })
        .map_err(|error| error.to_string())?;
    rows.collect::<Result<_, _>>()
        .map_err(|error| error.to_string())
}
