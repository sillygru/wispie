//! What a sync client does to the library databases. `sync_store.rs` holds the merge rules.

use rusqlite::OptionalExtension;
use serde_json::{json, Map, Value};

use super::{
    local_timestamp, playback,
    sync_store::{self, SyncApplyResult, APPLY_ENTITIES},
    Library,
};
use crate::sync_payload::SYNCABLE_SETTINGS_KEYS;

pub const SYNC_CATEGORIES: [&str; 11] = [
    "play_stats",
    "favorites",
    "suggestless",
    "hidden",
    "playlists",
    "merged_songs",
    "settings",
    "artist_art",
    "album_art",
    "queue_history",
    "current_queue",
];
const DELTA_BYTES: usize = 3500 * 1024;

/// What a delta or snapshot is built from, besides the databases.
pub struct SyncBuild<'a> {
    pub device_id: &'a str,
    pub device_name: &'a str,
    pub categories: &'a [String],
    /// Values of the syncable settings that are set.
    pub settings: &'a Map<String, Value>,
    pub now_ms: i64,
}

pub struct SyncBatch {
    pub payload: Value,
    clears: Value,
}

impl Library {
    /// Changes not uploaded yet, in batches small enough to push.
    pub fn sync_deltas(&mut self, build: &SyncBuild) -> Result<Vec<SyncBatch>, String> {
        self.sync_payloads("delta", Some(DELTA_BYTES), build)
    }

    /// Everything the chosen categories hold.
    pub fn sync_snapshot(&mut self, build: &SyncBuild) -> Result<SyncBatch, String> {
        self.sync_payloads("snapshot", None, build)?
            .pop()
            .ok_or_else(|| "sync snapshot is empty".into())
    }

    fn sync_payloads(
        &mut self,
        kind: &str,
        max_bytes: Option<usize>,
        build: &SyncBuild,
    ) -> Result<Vec<SyncBatch>, String> {
        let mut reply = sync_store::build_payloads(
            &mut self.data,
            &mut self.stats,
            &json!({
                "kind": kind, "max_bytes": max_bytes, "rows": [],
                "device_id": build.device_id, "device_name": build.device_name,
                "categories": build.categories, "now_ms": build.now_ms,
                "stats_clock": {"hlc": crate::hlc::now()},
                "data_clock": {"hlc": crate::hlc::now()},
                "settings": build.settings,
            }),
        )?;
        Ok(reply["batches"]
            .as_array_mut()
            .map(std::mem::take)
            .unwrap_or_default()
            .into_iter()
            .map(|mut batch| SyncBatch {
                payload: batch["payload"].take(),
                clears: batch["clears"].take(),
            })
            .collect())
    }

    /// Clears what a batch carried, except rows that changed since it was built.
    pub fn acknowledge_sync(&mut self, batch: &SyncBatch) -> Result<(), String> {
        sync_store::acknowledge_payload(
            &mut self.data,
            &mut self.stats,
            &json!({"clears": batch.clears}),
        )
        .map(drop)
    }

    /// Merges a payload from another device; `bulk` fills tables that were just wiped.
    pub fn apply_sync(
        &mut self,
        payload: Value,
        device_id: &str,
        categories: &[String],
        bulk: bool,
        stashed_queue: Option<&str>,
        now_ms: i64,
    ) -> Result<SyncApplyResult, String> {
        let request = json!({
            "payload": payload, "device": device_id, "categories": categories,
            "bulk": bulk, "now_ms": now_ms, "stashed_queue": stashed_queue,
        });
        sync_store::apply_payload(&mut self.data, &mut self.stats, &request)
    }

    /// Queues every row and set setting for upload, as when joining an existing account.
    pub fn mark_sync_dirty(
        &mut self,
        categories: &[String],
        settings: &Map<String, Value>,
    ) -> Result<(), String> {
        self.track_entities("mark", categories)?;
        if categories.iter().any(|category| category == "settings") {
            for key in SYNCABLE_SETTINGS_KEYS {
                if settings.contains_key(*key) {
                    self.setting("setting_dirty", key, crate::hlc::now(), true)?;
                }
            }
        }
        Ok(())
    }

    pub fn wipe_sync(&mut self, categories: &[String]) -> Result<(), String> {
        self.track_entities("wipe", categories)
    }

    fn track_entities(&mut self, op: &str, categories: &[String]) -> Result<(), String> {
        let chosen = |name: &str| categories.iter().any(|category| category == name);
        for (db, stats) in [(&mut self.stats, true), (&mut self.data, false)] {
            let mut entities: Vec<_> = APPLY_ENTITIES
                .iter()
                .filter(|(_, category, owner)| *owner == stats && chosen(category))
                .map(|(entity, _, _)| *entity)
                .collect();
            if op == "wipe" && !stats && chosen("settings") {
                entities.push("settings");
            }
            sync_store::run_on(
                db,
                &json!({"op": op, "entities": entities, "hlc": crate::hlc::now()}),
            )?;
        }
        Ok(())
    }

    /// Drops records of old deletions that every device has had time to see.
    pub fn collect_sync_tombstones(&mut self, now_ms: i64) -> Result<(), String> {
        let request = json!({"op": "gc", "hlc": sync_store::tombstone_cutoff(now_ms)});
        sync_store::run_on(&mut self.stats, &request)?;
        sync_store::run_on(&mut self.data, &request).map(drop)
    }

    pub fn sync_setting_changed(&mut self, key: &str) -> Result<(), String> {
        self.setting("setting_write", key, crate::hlc::now(), true)
    }

    /// Whether a setting from another device is newer than the one here.
    pub fn accepts_sync_setting(&mut self, key: &str, hlc: i64) -> Result<bool, String> {
        let request = json!({"op": "setting_can_apply", "key": key, "hlc": hlc});
        Ok(sync_store::run_on(&mut self.data, &request)?["apply"] == true)
    }

    pub fn sync_setting_applied(&mut self, key: &str, hlc: i64) -> Result<(), String> {
        self.setting("setting_write", key, hlc, false)
    }

    fn setting(&mut self, op: &str, key: &str, hlc: i64, dirty: bool) -> Result<(), String> {
        let request = json!({"op": op, "key": key, "hlc": hlc, "dirty": dirty});
        sync_store::run_on(&mut self.data, &request).map(drop)
    }

    /// Replaces the saved queue with a stashed cloud one.
    pub fn apply_stashed_queue(&mut self, stash: &str) -> Result<StashedQueue, String> {
        let kept = |stash: &str| StashedQueue {
            stash: stash.to_owned(),
            queue: None,
        };
        if stash.is_empty() {
            return Ok(kept(stash));
        }
        let Some(record) = serde_json::from_str::<Value>(stash)
            .ok()
            .filter(Value::is_object)
        else {
            return Ok(kept(""));
        };
        // Only the clock is left once a queue was applied, so an older copy is not taken again.
        if !record["queue_json"].is_string() {
            return Ok(kept(stash));
        }
        let Some(queue) = crate::sync::current_queue(record.get("queue_json")) else {
            return Ok(kept(""));
        };
        let request = json!({"op": "apply_queue", "record": record});
        let applied = sync_store::run_on(&mut self.data, &request)?["applied"] == true;
        Ok(StashedQueue {
            stash: json!({"hlc": record["hlc"]}).to_string(),
            queue: applied.then(|| CurrentQueue::read(&queue)),
        })
    }

    /// Keeps the live queue for other devices; an unchanged one is not uploaded again.
    pub fn save_current_queue(&mut self, queue: &CurrentQueue) -> Result<(), String> {
        let saved: Option<String> = self
            .data
            .query_row(
                "SELECT queue_json FROM current_queue WHERE id = 'current'",
                [],
                |row| row.get(0),
            )
            .optional()
            .map_err(|error| error.to_string())?;
        if crate::sync::current_queue(saved.map(Value::String).as_ref())
            .is_some_and(|saved| CurrentQueue::read(&saved) == *queue)
        {
            return Ok(());
        }
        let value = json!({
            "current": queue.current, "position_ms": queue.position_ms,
            "effective": queue.filenames, "original": null, "playlist_id": null,
        });
        self.data
            .execute(
                "INSERT OR REPLACE INTO current_queue (id, queue_json, updated_at, hlc, dirty)
                 VALUES ('current', ?1, ?2, ?3, 1)",
                rusqlite::params![value.to_string(), local_timestamp(), crate::hlc::now()],
            )
            .map(drop)
            .map_err(|error| error.to_string())
    }

    /// Plays recorded by this device, then those that came from others.
    pub fn play_counts(&self, device_id: &str) -> Result<(i64, i64), String> {
        let (total, local) = playback::device_counts(&self.stats, device_id)?;
        Ok((local, total - local))
    }
}

/// The live queue as devices share it.
#[derive(Clone, PartialEq, Eq)]
pub struct CurrentQueue {
    pub filenames: Vec<String>,
    pub current: Option<String>,
    pub position_ms: u64,
}

impl CurrentQueue {
    fn read(queue: &Map<String, Value>) -> Self {
        Self {
            filenames: queue
                .get("effective")
                .and_then(Value::as_array)
                .into_iter()
                .flatten()
                .filter_map(|name| name.as_str().map(str::to_owned))
                .collect(),
            current: queue
                .get("current")
                .and_then(Value::as_str)
                .map(str::to_owned),
            position_ms: queue
                .get("position_ms")
                .and_then(Value::as_u64)
                .unwrap_or_default(),
        }
    }
}

pub struct StashedQueue {
    /// What to keep in place of the stash.
    pub stash: String,
    /// The queue that replaced the saved one, if it was newer.
    pub queue: Option<CurrentQueue>,
}
