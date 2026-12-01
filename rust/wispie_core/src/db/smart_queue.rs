use std::{
    collections::{HashMap, HashSet},
    time::{SystemTime, UNIX_EPOCH},
};

use serde::{Deserialize, Serialize};
use serde_json::{json, Map, Value};

use super::{playback::TASTE_SQL, read_rows, Library, LibraryList, LibraryTrack};
use crate::{
    playback::pick_variant,
    shuffle::smart_queue_order,
    shuffle_pool::{group_indices, recency},
    taste::{self, artist_key, Event, Inputs},
};

#[derive(Clone, Copy, PartialEq, Deserialize, Serialize)]
#[serde(default)]
pub struct SmartShuffleSettings {
    pub discovery_level: f64,
    pub anti_repeat_enabled: bool,
    pub streak_breaker_enabled: bool,
}

impl Default for SmartShuffleSettings {
    fn default() -> Self {
        Self {
            discovery_level: 0.35,
            anti_repeat_enabled: true,
            streak_breaker_enabled: true,
        }
    }
}

impl Library {
    /// Returns indices into `tracks`. Playback and queue mutation belong to the caller.
    pub fn smart_queue(
        &self,
        tracks: &[LibraryTrack],
        catalog: &[LibraryTrack],
        queue: &[LibraryTrack],
        current: Option<usize>,
        settings: SmartShuffleSettings,
    ) -> Result<Vec<usize>, String> {
        if tracks.len() <= 1 {
            return Ok((0..tracks.len()).collect());
        }

        let favorites: HashSet<_> = self
            .filenames(LibraryList::Favorites)?
            .into_iter()
            .collect();
        let suggest_less: HashSet<_> = self
            .filenames(LibraryList::SuggestLess)?
            .into_iter()
            .collect();
        let playlists: HashSet<_> = read_rows(
            &self.data,
            "SELECT DISTINCT ps.song_filename FROM playlist_song ps
             JOIN playlist p ON p.id = ps.playlist_id
             WHERE COALESCE(p.is_recommendation, 0) = 0",
            [],
        )?
        .into_iter()
        .filter_map(|row| row["song_filename"].as_str().map(str::to_owned))
        .collect();
        let mut group_by_filename = HashMap::new();
        let mut groups = HashMap::<_, Vec<_>>::new();
        let mut priorities = HashMap::new();
        for row in read_rows(
            &self.data,
            "SELECT g.id, g.priority_filename, m.filename FROM merged_song_group g
             JOIN merged_song m ON m.group_id = g.id",
            [],
        )? {
            let (Some(id), Some(filename)) = (row["id"].as_str(), row["filename"].as_str()) else {
                continue;
            };
            group_by_filename.insert(filename.to_owned(), id.to_owned());
            groups
                .entry(id.to_owned())
                .or_default()
                .push(filename.to_owned());
            if let Some(priority) = row["priority_filename"].as_str() {
                priorities.insert(id.to_owned(), priority.to_owned());
            }
        }
        let group_ids: Vec<_> = tracks
            .iter()
            .map(|track| group_by_filename.get(&track.filename).cloned())
            .collect();
        let candidates = group_indices(&group_ids);
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs_f64();
        let mut metadata = self.shuffle_metadata()?;
        for track in tracks.iter().chain(catalog).chain(queue) {
            metadata
                .entry(track.filename.clone())
                .or_insert_with(|| TrackInfo {
                    artist: track.artist.clone(),
                    genres: track.genres.clone(),
                    ..TrackInfo::default()
                });
        }
        let snapshot = self.shuffle_taste(now, &metadata)?;
        let history_limit = if settings.anti_repeat_enabled { 200 } else { 0 };
        let history = if history_limit > 0 {
            let latest = read_rows(
                &self.stats,
                "SELECT song_filename FROM playevent ORDER BY timestamp DESC LIMIT ?",
                [history_limit as i64],
            )?;
            recency(
                &queue
                    .iter()
                    .map(|track| track.filename.clone())
                    .collect::<Vec<_>>(),
                current,
                &latest
                    .into_iter()
                    .filter_map(|row| row["song_filename"].as_str().map(str::to_owned))
                    .collect::<Vec<_>>(),
                &group_by_filename,
                &groups,
                history_limit,
            )
        } else {
            HashMap::new()
        };
        let pool: Vec<_> = candidates.iter().map(|group| {
            let track = &tracks[group[0]];
            let filename = &track.filename;
            let info = &metadata[filename];
            json!({
                "filenames": group.iter().map(|&index| &tracks[index].filename).collect::<Vec<_>>(),
                "artistKey": artist_key(&track.artist, filename),
                "albumKey": track.album.trim().to_lowercase(),
                "genres": info.genres,
                "playCount": info.play_count,
                "isFavorite": favorites.contains(filename),
                "isSuggestLess": suggest_less.contains(filename),
                "isInPlaylist": playlists.contains(filename),
            })
        }).collect();
        let mut random = vec![0_u8; candidates.len() * 16];
        getrandom::getrandom(&mut random).map_err(|error| error.to_string())?;
        let draws: Vec<_> = random
            .as_chunks::<8>()
            .0
            .iter()
            .map(|chunk| (u64::from_le_bytes(*chunk) >> 11) as f64 / (1_u64 << 53) as f64)
            .collect();
        let last = current.and_then(|index| queue.get(index));
        let last_artist = last.map(|track| artist_key(&track.artist, &track.filename));
        let request = json!({
            "pool": pool,
            "taste": snapshot,
            "familiarity": 1.0 - settings.discovery_level,
            "currentArtistKey": last_artist,
            "historyIndex": history,
            "historyLimit": history_limit,
            "favoriteMultiplier": 1.2,
            "suggestLessMultiplier": 0.2,
            "streakBreakerEnabled": settings.streak_breaker_enabled,
            "draws": &draws[..candidates.len()],
            "lastArtist": last_artist,
            "lastAlbum": last.map(|track| &track.album),
        });
        let order = smart_queue_order(&request);
        let indices = order["order"]
            .as_array()
            .ok_or("missing smart queue order")?;
        indices.iter().map(|index| {
            let index = index.as_u64().ok_or("invalid smart queue index")? as usize;
            let group = &candidates[index];
            if group.len() == 1 {
                return Ok(group[0]);
            }
            let priority = group_ids[group[0]].as_ref().and_then(|id| priorities.get(id));
            let priority = group.iter().position(|&slot| Some(&tracks[slot].filename) == priority);
            let variants: Vec<_> = group.iter().map(|&slot| {
                let filename = &tracks[slot].filename;
                json!({"favorite": favorites.contains(filename), "suggestLess": suggest_less.contains(filename)})
            }).collect();
            let picked = pick_variant(&variants, priority.map(|slot| slot as i64), draws[candidates.len() + index])
                .ok_or("empty merged group")?;
            Ok(group[picked])
        }).collect()
    }

    fn shuffle_metadata(&self) -> Result<HashMap<String, TrackInfo>, String> {
        let rows = read_rows(
            &self.data,
            "SELECT filename, artist, genres, created_epoch_sec, play_count FROM song
             UNION ALL SELECT filename, artist, NULL, NULL, NULL FROM remote_song",
            [],
        )?;
        Ok(rows
            .into_iter()
            .rev()
            .filter_map(|row| {
                Some((
                    row["filename"].as_str()?.to_owned(),
                    TrackInfo {
                        artist: row["artist"].as_str().unwrap_or_default().to_owned(),
                        genres: row["genres"]
                            .as_str()
                            .and_then(|genres| serde_json::from_str(genres).ok())
                            .unwrap_or_default(),
                        added: row["created_epoch_sec"].as_f64(),
                        play_count: row["play_count"].as_i64().unwrap_or_default(),
                    },
                ))
            })
            .collect())
    }

    fn shuffle_taste(
        &self,
        now: f64,
        metadata: &HashMap<String, TrackInfo>,
    ) -> Result<Value, String> {
        let mut files = HashMap::new();
        let mut sessions = HashMap::new();
        let genres = Value::Object(
            metadata
                .iter()
                .filter(|(_, track)| !track.genres.is_empty())
                .map(|(filename, track)| (filename.clone(), json!(track.genres)))
                .collect::<Map<_, _>>(),
        );
        let (added_files, added_times) = metadata
            .iter()
            .filter_map(|(filename, track)| track.added.map(|added| (filename.clone(), added)))
            .unzip();
        let mut inputs = Inputs {
            now,
            filenames: Vec::new(),
            artists: Vec::new(),
            events: Vec::new(),
            sessions: Vec::new(),
            genres: &genres,
            added_files,
            added_times,
        };
        for row in read_rows(&self.stats, TASTE_SQL, [now - 365.0 * 86_400.0])? {
            let (Some(filename), Some(timestamp)) =
                (row["song_filename"].as_str(), row["timestamp"].as_f64())
            else {
                continue;
            };
            let file = *files.entry(filename.to_owned()).or_insert_with(|| {
                inputs.filenames.push(filename.to_owned());
                inputs.artists.push(
                    metadata
                        .get(filename)
                        .map(|track| track.artist.clone())
                        .unwrap_or_default(),
                );
                inputs.filenames.len() - 1
            });
            let session = row["session_id"].as_str().map(|id| {
                *sessions.entry(id.to_owned()).or_insert_with(|| {
                    inputs.sessions.push(id.to_owned());
                    inputs.sessions.len() - 1
                })
            });
            let seconds = row["duration_played"].as_f64().unwrap_or_default();
            let length = row["total_length"].as_f64().unwrap_or_default();
            inputs.events.push(Event {
                file,
                timestamp,
                seconds,
                session,
                ratio: row["play_ratio"].as_f64().unwrap_or_else(|| {
                    if length > 0.0 {
                        seconds / length
                    } else {
                        0.0
                    }
                }),
                source: match row["source"].as_str() {
                    Some("manual") => 1,
                    Some("shuffle") => 2,
                    Some("queued") => 3,
                    Some("linear") => 4,
                    _ => 0,
                },
            });
        }
        Ok(taste::build(inputs, false))
    }
}

#[derive(Default)]
struct TrackInfo {
    artist: String,
    genres: Vec<String>,
    added: Option<f64>,
    play_count: i64,
}
