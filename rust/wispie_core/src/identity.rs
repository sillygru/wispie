//! Which filename on this device does a song seen elsewhere correspond to?
//! Content IDs take precedence. External records without one require corroborating metadata.

use serde::Deserialize;
use serde_json::{json, Value};
use unicode_normalization::UnicodeNormalization;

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

#[derive(Default)]
struct IdentityIndex<'a> {
    by_name: std::collections::HashMap<&'a str, &'a IdentityRow>,
    live: std::collections::HashMap<&'a str, Vec<&'a str>>,
}

impl<'a> IdentityIndex<'a> {
    fn new(rows: &'a [IdentityRow]) -> Self {
        let mut index = Self::default();
        for row in rows {
            index.by_name.insert(&row.filename, row);
            if row.live() {
                index.live.entry(&row.cid).or_default().push(&row.filename);
            }
        }
        index
    }

    fn resolve(&self, filename: &str, remote_cid: Option<&str>) -> Option<String> {
        let local = self.by_name.get(filename).copied();
        let Some(cid) = remote_cid.or_else(|| local.map(|row| row.cid.as_str())) else {
            return Some(filename.to_string());
        };
        if local.is_some_and(|row| row.live() && row.cid == cid) {
            return Some(filename.to_string());
        }
        if let Some([name]) = self.live.get(cid).map(Vec::as_slice) {
            return Some((*name).to_string());
        }
        if local.is_some_and(|row| row.live() && row.cid != cid) {
            None
        } else {
            Some(filename.to_string())
        }
    }
}

pub(crate) fn resolve_sync_names(
    rows: &[IdentityRow],
    names: std::collections::HashSet<String>,
    remote: Option<&serde_json::Map<String, Value>>,
) -> (serde_json::Map<String, Value>, Vec<(String, String)>) {
    let index = IdentityIndex::new(rows);
    let mut mapping = serde_json::Map::new();
    let mut changed = false;
    let mut learned = Vec::new();
    for filename in names {
        let remote_cid = remote
            .and_then(|map| map.get(&filename))
            .and_then(Value::as_str)
            .filter(|cid| !cid.is_empty());
        let target = index.resolve(&filename, remote_cid);
        if let Some(cid) = remote_cid.filter(|_| !index.by_name.contains_key(filename.as_str())) {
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

pub(crate) fn fingerprint(value: &Value) -> Option<&str> {
    let cid = value.as_str()?;
    let (kind, digest) = cid.split_once(':')?;
    (matches!(kind, "f1" | "p1" | "m1" | "a1" | "w1" | "o1" | "r1")
        && digest.len() == 32
        && digest.bytes().all(|byte| byte.is_ascii_hexdigit()))
    .then_some(cid)
}

pub(crate) fn stable_remote_name(name: &str) -> bool {
    name.strip_prefix("youtube:").is_some_and(|id| {
        id.len() == 11
            && id
                .bytes()
                .all(|byte| byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'_'))
    })
}

#[derive(Hash, PartialEq, Eq)]
pub(crate) struct TrackEvidence {
    title: String,
    artist: String,
    album: String,
    duration_ms: i64,
    format: String,
}

impl TrackEvidence {
    pub(crate) fn from_row(filename: &str, row: &Value) -> Option<Self> {
        let (_, format) = filename.rsplit_once('.')?;
        let duration_ms = row["duration_ms"].as_i64().or_else(|| {
            // Older backup song documents store duration in seconds.
            row["duration"]
                .as_f64()
                .map(|duration| (duration * 1000.0).round() as i64)
        })?;
        if format.is_empty() || duration_ms <= 0 {
            return None;
        }
        let title = evidence_tag(row, "title")?;
        let artist = evidence_tag(row, "artist")?;
        let album = evidence_tag(row, "album")?;
        Some(Self {
            title,
            artist,
            album,
            duration_ms,
            format: format.to_ascii_lowercase(),
        })
    }
}

fn evidence_tag(row: &Value, key: &str) -> Option<String> {
    let tag = row[key]
        .as_str()?
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
        .to_lowercase()
        .nfc()
        .collect::<String>();
    if tag.is_empty()
        || tag.starts_with("unknown ")
        || matches!(tag.as_str(), "unknown" | "untitled" | "n/a" | "-")
    {
        return None;
    }
    Some(tag)
}

/// Orphans whose audio is present exactly once, as `(orphan, live)` pairs.
pub fn plan_heals(rows: &[IdentityRow]) -> Vec<(String, String)> {
    let index = IdentityIndex::new(rows);
    let mut moves: Vec<_> = rows
        .iter()
        .filter(|row| row.status == "orphan")
        .filter_map(|row| match index.live.get(row.cid.as_str())?.as_slice() {
            [name] if *name != row.filename => Some((row.filename.clone(), (*name).to_owned())),
            _ => None,
        })
        .collect();
    moves.sort_unstable();
    moves
}
