//! Typed access to past queues and past listens for clients that link the core directly.

use chrono::{Local, NaiveDateTime, TimeZone};
use serde_json::{json, Value};

use super::{queue_snapshot, read_rows, Library};

const NAME_PREFIX: &str = "Queue @ ";
const NAME_TIME: &str = "%Y-%m-%d %H:%M:%S";
/// The source both clients store for a queue that did not start from a playlist.
const NO_PLAYLIST: &str = "shuffle";

/// An instant in this machine's time zone, split for display.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LocalMoment {
    /// Calendar days before today; never negative.
    pub days_ago: i64,
    /// `YYYY-MM-DD`.
    pub date: String,
    /// `HH:MM`.
    pub time: String,
}

impl LocalMoment {
    pub(super) fn new(seconds: f64) -> Option<Self> {
        let at = Local
            .timestamp_millis_opt((seconds * 1000.0).round() as i64)
            .earliest()?;
        let today = Local::now().date_naive();
        Some(Self {
            days_ago: (today - at.date_naive()).num_days().max(0),
            date: at.format("%Y-%m-%d").to_string(),
            time: at.format("%H:%M").to_string(),
        })
    }
}

/// A queue that was played before, newest first in the history.
#[derive(Clone, Debug)]
pub struct QueueSnapshot {
    pub id: String,
    /// The name the user gave it, if any.
    pub name: Option<String>,
    /// The playlist it was started from, if any.
    pub playlist: Option<String>,
    pub started: LocalMoment,
    pub filenames: Vec<String>,
}

#[derive(Clone, Debug)]
pub struct PastListen {
    pub filename: String,
    pub at: LocalMoment,
    pub skipped: bool,
}

/// Generated names hold the creating device's local time, so they are recognised by shape.
fn custom_name(name: &str) -> Option<String> {
    let name = name.trim();
    let generated = name
        .strip_prefix(NAME_PREFIX)
        .is_some_and(|time| NaiveDateTime::parse_from_str(time, NAME_TIME).is_ok());
    (!name.is_empty() && !generated).then(|| name.to_owned())
}

impl Library {
    pub fn queue_history(&mut self) -> Result<Vec<QueueSnapshot>, String> {
        let reply = queue_snapshot(&json!({"op": "history"}), &mut self.data)?;
        let rows = reply["history"].as_array().cloned().unwrap_or_default();
        Ok(rows
            .iter()
            .filter_map(|row| {
                Some(QueueSnapshot {
                    id: row["id"].as_str()?.to_owned(),
                    name: row["name"].as_str().and_then(custom_name),
                    playlist: row["source"]
                        .as_str()
                        .filter(|source| !matches!(*source, NO_PLAYLIST | "unknown" | ""))
                        .map(str::to_owned),
                    started: LocalMoment::new(row["created_at"].as_f64()?)?,
                    filenames: row["songs"]
                        .as_array()?
                        .iter()
                        .filter_map(Value::as_str)
                        .map(str::to_owned)
                        .collect(),
                })
            })
            .collect())
    }

    /// Records a queue that starts now, replacing an identical older entry, and trims the
    /// history to its limit.
    pub fn save_queue(
        &mut self,
        id: &str,
        playlist: Option<&str>,
        filenames: &[String],
    ) -> Result<(), String> {
        if filenames.is_empty() {
            return Ok(());
        }
        let now = Local::now();
        queue_snapshot(
            &json!({
                "op": "save",
                "snapshotId": id,
                "name": format!("{NAME_PREFIX}{}", now.format(NAME_TIME)),
                "createdAt": now.timestamp_micros() as f64 / 1e6,
                "source": playlist.unwrap_or(NO_PLAYLIST),
                "filenames": filenames,
                "hlc": crate::hlc::now(),
            }),
            &mut self.data,
        )?;
        queue_snapshot(
            &json!({"op": "prune", "hlc": crate::hlc::now()}),
            &mut self.data,
        )
        .map(|_| ())
    }

    /// Keeps a saved queue in step with edits, saving it afresh if it was deleted meanwhile.
    pub fn update_queue(
        &mut self,
        id: &str,
        playlist: Option<&str>,
        filenames: &[String],
    ) -> Result<(), String> {
        let reply = queue_snapshot(
            &json!({
                "op": "update_songs",
                "snapshotId": id,
                "filenames": filenames,
                "hlc": crate::hlc::now(),
            }),
            &mut self.data,
        )?;
        if reply["exists"] == true {
            return Ok(());
        }
        self.save_queue(id, playlist, filenames)
    }

    pub fn delete_queue(&mut self, id: &str) -> Result<(), String> {
        queue_snapshot(
            &json!({"op": "delete", "snapshotId": id, "hlc": crate::hlc::now()}),
            &mut self.data,
        )
        .map(|_| ())
    }

    pub fn clear_queue_history(&mut self) -> Result<(), String> {
        queue_snapshot(
            &json!({"op": "clear", "hlc": crate::hlc::now()}),
            &mut self.data,
        )
        .map(|_| ())
    }

    /// The latest listens, newest first.
    pub fn play_history(&self, limit: usize) -> Result<Vec<PastListen>, String> {
        let rows = read_rows(
            &self.stats,
            "SELECT song_filename, timestamp, duration_played, total_length
             FROM playevent ORDER BY timestamp DESC LIMIT ?1",
            [limit as i64],
        )?;
        Ok(rows
            .iter()
            .filter_map(|row| {
                let played = row["duration_played"].as_f64().unwrap_or(0.0);
                let length = row["total_length"].as_f64().unwrap_or(0.0);
                let ratio = if length > 0.0 { played / length } else { 0.0 };
                Some(PastListen {
                    filename: row["song_filename"].as_str()?.to_owned(),
                    at: LocalMoment::new(row["timestamp"].as_f64()?)?,
                    skipped: played < 10.0 && ratio < 0.25,
                })
            })
            .collect())
    }
}
