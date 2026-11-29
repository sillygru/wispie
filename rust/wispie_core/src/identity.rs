//! Which filename on this device does a song seen elsewhere correspond to?
//! Ported from `song_identity.dart`. Only identical content ids link names;
//! tags, durations and name similarity are never evidence.

use serde::Deserialize;
use serde_json::{json, Value};
use std::sync::{OnceLock, RwLock};

#[derive(Debug, Clone, Deserialize)]
pub struct IdentityRow {
    pub filename: String,
    pub cid: String,
    /// Carried on the wire for the Dart row; only the id and status decide links.
    #[serde(default)]
    #[allow(dead_code)]
    pub mtime: Option<f64>,
    #[serde(default)]
    pub status: String,
}

impl IdentityRow {
    fn live(&self) -> bool {
        self.status == "live"
    }
}

fn live_files_for<'a>(rows: &'a [IdentityRow], cid: &str) -> Vec<&'a str> {
    let mut names: Vec<&str> = rows
        .iter()
        .filter(|row| row.live() && row.cid == cid)
        .map(|row| row.filename.as_str())
        .collect();
    names.sort_unstable();
    names
}

/// The local file holding the same audio, or `None` when the name belongs to a
/// different recording here and the audio is absent.
pub fn resolve(rows: &[IdentityRow], filename: &str, remote_cid: Option<&str>) -> Option<String> {
    let local = rows.iter().find(|row| row.filename == filename);
    let cid = remote_cid.or_else(|| local.map(|row| row.cid.as_str()));
    let live = cid.map(|cid| live_files_for(rows, cid)).unwrap_or_default();
    resolve_known(filename, cid, local, live.first().copied())
}

fn resolve_known(
    filename: &str,
    cid: Option<&str>,
    local: Option<&IdentityRow>,
    first_live: Option<&str>,
) -> Option<String> {
    let Some(cid) = cid else {
        return Some(filename.to_string());
    };
    if local.is_some_and(|row| row.live() && row.cid == cid) {
        return Some(filename.to_string());
    }
    if let Some(first) = first_live {
        return Some(first.to_string());
    }
    if local.is_some_and(|row| row.live() && row.cid != cid) {
        None
    } else {
        Some(filename.to_string())
    }
}

pub(crate) fn resolve_sync_names(
    rows: &[IdentityRow],
    names: std::collections::HashSet<String>,
    remote: Option<&serde_json::Map<String, Value>>,
) -> (serde_json::Map<String, Value>, Vec<(String, String)>) {
    use std::collections::HashMap;
    let by_filename: HashMap<_, _> = rows
        .iter()
        .map(|row| (row.filename.as_str(), row))
        .collect();
    let mut first_live = HashMap::new();
    for row in rows.iter().filter(|row| row.live()) {
        let filename = row.filename.as_str();
        let name = first_live.entry(row.cid.as_str()).or_insert(filename);
        *name = (*name).min(filename);
    }

    let mut mapping = serde_json::Map::new();
    let mut changed = false;
    let mut learned = Vec::new();
    for filename in names {
        let local = by_filename.get(filename.as_str()).copied();
        let remote_cid = remote
            .and_then(|map| map.get(&filename))
            .and_then(Value::as_str);
        let cid = remote_cid.or_else(|| local.map(|row| row.cid.as_str()));
        let first = cid.and_then(|cid| first_live.get(cid).copied());
        let target = resolve_known(&filename, cid, local, first);
        if let Some(cid) = remote_cid.filter(|_| local.is_none() && first.is_none()) {
            learned.push((filename.clone(), cid.to_owned()));
        }
        changed |= target.as_deref() != Some(filename.as_str());
        mapping.insert(filename, json!(target));
    }
    if !changed {
        mapping.clear();
    }
    (mapping, learned)
}

/// Orphans whose audio is present exactly once, as `(orphan, live)` pairs.
pub fn plan_heals(rows: &[IdentityRow]) -> Vec<(String, String)> {
    let mut cids: Vec<&str> = Vec::new();
    let mut orphans: Vec<Vec<&str>> = Vec::new();
    for row in rows.iter().filter(|row| row.status == "orphan") {
        match cids.iter().position(|cid| *cid == row.cid.as_str()) {
            Some(index) => orphans[index].push(row.filename.as_str()),
            None => {
                cids.push(row.cid.as_str());
                orphans.push(vec![row.filename.as_str()]);
            }
        }
    }

    let mut moves = Vec::new();
    for (index, cid) in cids.iter().enumerate() {
        let live = live_files_for(rows, cid);
        if live.len() != 1 {
            continue;
        }
        let mut names = orphans[index].clone();
        names.sort_unstable();
        for orphan in names {
            moves.push((orphan.to_string(), live[0].to_string()));
        }
    }
    moves
}

/// The rows are staged once per built index: resolving a sync record then costs
/// one small request, not the whole table again.
struct Prepared {
    generation: u64,
    rows: Vec<IdentityRow>,
}

fn prepared_slot() -> &'static RwLock<Option<Prepared>> {
    static PREPARED: OnceLock<RwLock<Option<Prepared>>> = OnceLock::new();
    PREPARED.get_or_init(|| RwLock::new(None))
}

pub fn prepare_json(request: &Value) -> Value {
    let rows = rows_from(request);
    let generation = request
        .get("generation")
        .and_then(Value::as_u64)
        .unwrap_or(0);
    let count = rows.len();
    let mut slot = prepared_slot()
        .write()
        .unwrap_or_else(|poisoned| poisoned.into_inner());
    *slot = Some(Prepared { generation, rows });
    json!({ "count": count })
}

pub fn resolve_json(request: &Value) -> Result<Value, String> {
    let guard = prepared_slot()
        .read()
        .map_err(|_| "identity rows poisoned".to_string())?;
    let prepared = staged(&guard, request)?;
    let filename = request
        .get("filename")
        .and_then(Value::as_str)
        .unwrap_or("");
    let remote = request.get("remoteCid").and_then(Value::as_str);
    let cid = remote.map(str::to_owned).or_else(|| {
        prepared
            .rows
            .iter()
            .find(|row| row.filename == filename)
            .map(|row| row.cid.clone())
    });
    let live = cid
        .as_deref()
        .map(|cid| live_files_for(&prepared.rows, cid))
        .unwrap_or_default();
    Ok(json!({
        "filename": resolve(&prepared.rows, filename, remote),
        "live": live,
    }))
}

pub fn heals_json(request: &Value) -> Result<Value, String> {
    let guard = prepared_slot()
        .read()
        .map_err(|_| "identity rows poisoned".to_string())?;
    let prepared = staged(&guard, request)?;
    let moves: Vec<Value> = plan_heals(&prepared.rows)
        .into_iter()
        .map(|(from, to)| json!({ "from": from, "to": to }))
        .collect();
    Ok(json!({ "moves": moves }))
}

fn staged<'a>(slot: &'a Option<Prepared>, request: &Value) -> Result<&'a Prepared, String> {
    let prepared = slot
        .as_ref()
        .ok_or_else(|| "identity rows not prepared".to_string())?;
    let generation = request
        .get("generation")
        .and_then(Value::as_u64)
        .unwrap_or(0);
    if prepared.generation != generation {
        return Err("stale identity rows".to_string());
    }
    Ok(prepared)
}

fn rows_from(request: &Value) -> Vec<IdentityRow> {
    request
        .get("rows")
        .and_then(Value::as_array)
        .map(|rows| {
            rows.iter()
                .filter_map(|row| serde_json::from_value(row.clone()).ok())
                .collect()
        })
        .unwrap_or_default()
}
