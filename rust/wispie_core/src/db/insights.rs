use std::collections::{HashMap, HashSet};

use chrono::{Datelike, Local, TimeZone, Timelike};
use serde_json::json;

use super::{read_rows, Library, LibraryTrack};
use crate::insights::{self, InsightsRange, ListeningInsights};

impl Library {
    /// Folds the whole play log for `range`, the same way the Flutter stats screen does.
    /// Days and hours are bucketed in the machine's local time zone.
    pub fn listening_insights(
        &self,
        tracks: &[LibraryTrack],
        favorites: &HashSet<String>,
        range: InsightsRange,
        top_count: usize,
    ) -> Result<ListeningInsights, String> {
        let rows = read_rows(
            &self.stats,
            "SELECT song_filename, timestamp, duration_played, total_length, play_ratio, artist
             FROM playevent ORDER BY timestamp ASC",
            [],
        )?;
        let mut filenames = Vec::new();
        let mut filename_index = HashMap::<String, u32>::new();
        let mut artists = Vec::with_capacity(rows.len());
        let mut bytes = Vec::with_capacity(rows.len() * 36);
        for row in &rows {
            let filename = row["song_filename"].as_str().unwrap_or_default();
            let seconds = row["timestamp"].as_f64().unwrap_or(0.0);
            let played = row["duration_played"].as_f64().unwrap_or(0.0);
            let length = row["total_length"].as_f64().unwrap_or(0.0);
            // Rows written before play_ratio existed derive it the way the Dart sample does.
            let ratio = row["play_ratio"].as_f64().unwrap_or_else(|| {
                if length > 0.0 {
                    (played / length).clamp(0.0, 1.0)
                } else {
                    0.0
                }
            });
            let timestamp_ms = (seconds * 1000.0).round() as i64;
            let Some(at) = Local.timestamp_millis_opt(timestamp_ms).single() else {
                continue;
            };
            let next = filenames.len() as u32;
            let index = *filename_index
                .entry(filename.to_owned())
                .or_insert_with(|| {
                    filenames.push(filename.to_owned());
                    next
                });
            bytes.extend_from_slice(&index.to_le_bytes());
            bytes.extend_from_slice(&timestamp_ms.to_le_bytes());
            bytes.extend_from_slice(&((played * 1000.0).round() as i64).to_le_bytes());
            bytes.extend_from_slice(&ratio.to_le_bytes());
            bytes.extend_from_slice(&at.year().to_le_bytes());
            bytes.push(at.month() as u8);
            bytes.push(at.day() as u8);
            bytes.push(at.hour() as u8);
            bytes.push(at.weekday().num_days_from_monday() as u8);
            artists.push(row["artist"].as_str().map(str::to_owned));
        }
        let today = Local::now();
        let epoch = Local
            .timestamp_millis_opt(0)
            .single()
            .ok_or("local epoch is ambiguous")?;
        let parts =
            |year: i32, month: u32, day: u32| json!({"year": year, "month": month, "day": day});
        let songs: Vec<_> = tracks
            .iter()
            .map(|track| {
                json!({
                    "filename": track.filename,
                    "title": track.title,
                    "artist": track.artist,
                    "album": track.album,
                })
            })
            .collect();
        let request = json!({
            "filenames": filenames,
            "eventArtists": artists,
            "songs": songs,
            "favorites": favorites,
            "range": range.id(),
            "today": parts(today.year(), today.month(), today.day()),
            "epochLocalDay": parts(epoch.year(), epoch.month(), epoch.day()),
            "topCount": top_count,
        });
        let result = insights::run(request, &bytes)?;
        serde_json::from_value(result).map_err(|error| format!("insights: {error}"))
    }
}
