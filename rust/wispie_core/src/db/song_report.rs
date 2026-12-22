use std::{collections::HashMap, path::Path};

use serde_json::{json, Value};

use super::{local_timestamp, read_rows, Library, LibraryList, LocalMoment};
use crate::{affinity, meta};

/// What the library and the play log know about one song. Shares run from 0 to 1.
#[derive(Clone, Debug, Default)]
pub struct SongReport {
    pub plays: i64,
    /// Place among the library's songs by plays, once it has been played.
    pub rank: Option<usize>,
    pub last_played: Option<LocalMoment>,
    pub added: Option<LocalMoment>,
    /// How strongly the song matches the listener's taste.
    pub taste: Option<f64>,
    /// How much of the song is usually heard.
    pub heard: Option<f64>,
    pub skipped: Option<f64>,
    pub file_size: Option<u64>,
    pub sample_rate: Option<u32>,
    /// Kilobits per second.
    pub bitrate: Option<u32>,
}

/// The affinity model decays older plays to almost nothing.
const AFFINITY_WINDOW: f64 = 365.0 * 86_400.0;

impl Library {
    /// `library` names the songs `filename` is ranked among.
    pub fn song_report<'a>(
        &self,
        filename: &str,
        path: Option<&Path>,
        library: impl IntoIterator<Item = &'a str>,
    ) -> Result<SongReport, String> {
        let songs: HashMap<String, Value> = read_rows(
            &self.data,
            "SELECT filename, play_count, created_epoch_sec FROM song",
            [],
        )?
        .into_iter()
        .filter_map(|row| Some((row["filename"].as_str()?.to_owned(), row)))
        .collect();
        // The saved counts lag behind listens the desktop client logs.
        let logged: HashMap<String, i64> = read_rows(
            &self.stats,
            "SELECT song_filename, COUNT(*) AS count FROM playevent
             WHERE play_ratio > 0.25 GROUP BY song_filename",
            [],
        )?
        .into_iter()
        .filter_map(|row| {
            Some((
                row["song_filename"].as_str()?.to_owned(),
                row["count"].as_i64()?,
            ))
        })
        .collect();
        let plays_of = |name: &str| {
            let saved = songs.get(name).and_then(|row| row["play_count"].as_i64());
            saved
                .unwrap_or_default()
                .max(logged.get(name).copied().unwrap_or_default())
        };
        let plays = plays_of(filename);
        let last_played = read_rows(
            &self.stats,
            "SELECT MAX(timestamp) AS at FROM playevent WHERE song_filename = ?1",
            [filename],
        )?
        .first()
        .and_then(|row| row["at"].as_f64())
        .and_then(LocalMoment::new);
        let affinity = self.affinity(filename)?;
        let share = |key: &str| affinity.as_ref().and_then(|row| row[key].as_f64());
        let (sample_rate, bitrate) = path.map(meta::audio_rates).unwrap_or_default();
        Ok(SongReport {
            plays,
            rank: (plays > 0).then(|| {
                1 + library
                    .into_iter()
                    .filter(|name| plays_of(name) > plays)
                    .count()
            }),
            taste: share("affinity"),
            heard: last_played.as_ref().and(share("completionRate")),
            skipped: last_played.as_ref().and(share("skipRate")),
            last_played,
            added: songs
                .get(filename)
                .and_then(|row| row["created_epoch_sec"].as_f64())
                .filter(|seconds| *seconds > 0.0)
                .and_then(LocalMoment::new),
            file_size: path
                .and_then(|path| std::fs::metadata(path).ok())
                .map(|metadata| metadata.len()),
            sample_rate,
            bitrate,
        })
    }

    /// The affinity row of a song that was played or favorited, normalised over all of them.
    fn affinity(&self, filename: &str) -> Result<Option<Value>, String> {
        let now = local_timestamp();
        let mut filenames: Vec<String> = Vec::new();
        let mut positions = HashMap::<String, u32>::new();
        let mut position = |name: &str| {
            *positions.entry(name.to_owned()).or_insert_with(|| {
                filenames.push(name.to_owned());
                filenames.len() as u32 - 1
            })
        };
        let mut events = Vec::new();
        for row in read_rows(
            &self.stats,
            "SELECT song_filename, timestamp,
                    COALESCE(play_ratio, CASE WHEN total_length > 0
                        THEN duration_played / total_length ELSE 0.0 END) AS ratio
             FROM playevent WHERE timestamp >= ?1",
            [now - AFFINITY_WINDOW],
        )? {
            let (Some(name), Some(at)) = (row["song_filename"].as_str(), row["timestamp"].as_f64())
            else {
                continue;
            };
            events.extend_from_slice(&position(name).to_le_bytes());
            events.extend_from_slice(&at.to_le_bytes());
            events.extend_from_slice(&row["ratio"].as_f64().unwrap_or_default().to_le_bytes());
        }
        let favorites = self.filenames(LibraryList::Favorites)?;
        for name in &favorites {
            position(name);
        }
        let reply = affinity::run(
            &json!({ "filenames": filenames, "favorites": favorites, "nowSeconds": now }),
            &events,
        )?;
        Ok(reply["rows"]
            .as_array()
            .and_then(|rows| rows.iter().find(|row| row["filename"] == filename))
            .cloned())
    }
}
