//! Recommendation mixes: which ones are due, loading what the engine reads, and
//! writing the results back as playlists.

use std::collections::{HashMap, HashSet};

use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

use super::{
    library_playlists, library_tracks, playlist_delete, playlist_save, read_rows,
    smart_queue::TrackInfo, Library, LibraryList, LibraryPlaylist, LibraryTrack,
};
use crate::recommendations::{
    Catalog, CatalogTrack, Engine, Profile, Recommendation, RecommendationRefresh,
};

/// Sessions shorter than this with no listens are noise, as in the listening history.
const SESSION_MIN_SECONDS: f64 = 30.0;
const SESSION_LIMIT: i64 = 40;
/// Keep Going follows the listener's latest session only while it is still recent.
const SESSION_MAX_AGE: f64 = 30.0 * 86_400.0;

/// A mix's name and description in the caller's language, used when it is first saved.
#[derive(Clone, Deserialize)]
pub struct MixLabel {
    pub title: String,
    pub description: String,
}

#[derive(Deserialize)]
pub struct MixRequest {
    pub now: f64,
    #[serde(default)]
    pub force: bool,
    /// The playlist playing right now: rewriting it would pull the queue from under it.
    #[serde(default)]
    pub playing: Option<String>,
    /// 1 keeps Quick Picks to what the listener knows, 0 leans to discovery.
    pub familiarity: f64,
    /// Filenames the mixes may draw from. Without it, every library song plus every
    /// streamed track with real metadata. Hidden songs are dropped either way.
    #[serde(default)]
    pub pool: Option<Vec<String>>,
    /// Keyed by mix id.
    #[serde(default)]
    pub labels: HashMap<String, MixLabel>,
    /// The caller's own clock, so every stamp written here sorts after its writes.
    #[serde(default)]
    pub hlc: Option<i64>,
}

#[derive(Serialize)]
pub struct MixOutcome {
    pub changed: bool,
    /// The last stamp written, for a caller with its own clock to observe.
    pub hlc: i64,
}

impl Library {
    /// Rebuilds every mix that is due and saves it, or deletes a mix nothing qualifies for.
    pub fn refresh_mixes(&mut self, request: &MixRequest) -> Result<MixOutcome, String> {
        if let Some(hlc) = request.hlc {
            crate::hlc::observe(hlc);
        }
        let mut outcome = MixOutcome {
            changed: false,
            hlc: request.hlc.unwrap_or_default(),
        };
        let existing: HashMap<String, LibraryPlaylist> = library_playlists(&self.data)?
            .into_iter()
            .map(|playlist| (playlist.id.clone(), playlist))
            .collect();
        let preferences: HashMap<String, (Option<String>, bool)> = read_rows(
            &self.data,
            "SELECT id, custom_title, is_pinned FROM recommendation_preference",
            [],
        )?
        .into_iter()
        .filter_map(|row| {
            Some((
                row["id"].as_str()?.to_owned(),
                (
                    row["custom_title"].as_str().map(str::to_owned),
                    row["is_pinned"].as_i64() == Some(1),
                ),
            ))
        })
        .collect();
        let removed: HashSet<String> = column(
            read_rows(&self.data, "SELECT id FROM recommendation_removal", [])?,
            "id",
        );
        let offset_minutes = crate::listening::local_offset_minutes();
        let due: Vec<Recommendation> = Recommendation::ALL
            .into_iter()
            .filter(|kind| {
                let id = kind.id();
                let current = existing.get(id);
                kind.is_due(&RecommendationRefresh {
                    now: request.now,
                    updated: current.map(|playlist| playlist.updated_at),
                    empty: current.is_none_or(|playlist| playlist.songs.is_empty()),
                    force: request.force,
                    pinned: preferences.get(id).is_some_and(|(_, pinned)| *pinned),
                    playing: request.playing.as_deref() == Some(id),
                    removed: removed.contains(id),
                    offset_minutes,
                })
            })
            .collect();
        if due.is_empty() {
            return Ok(outcome);
        }
        let (pool, added) = self.mix_pool(request.pool.as_deref())?;
        if pool.is_empty() {
            return Ok(outcome);
        }
        let current: HashMap<Recommendation, Vec<String>> = existing
            .values()
            .filter_map(|playlist| {
                Some((
                    Recommendation::from_id(&playlist.id)?,
                    playlist
                        .songs
                        .iter()
                        .map(|song| song.song_filename.clone())
                        .collect(),
                ))
            })
            .collect();
        // Mixes left as they are still count, so a rebuilt one steers around their songs.
        let mut used: HashMap<String, u32> = HashMap::new();
        for (kind, songs) in &current {
            if due.contains(kind) {
                continue;
            }
            for filename in songs {
                *used.entry(filename.clone()).or_insert(0) += 1;
            }
        }
        let profile = self.mix_profile(request.now, &pool)?;
        let catalog = self.mix_catalog(pool, added, current, request.now)?;
        let mut engine = Engine::new(
            catalog,
            profile,
            request.now,
            offset_minutes,
            request.familiarity,
        )?;

        for kind in due {
            let id = kind.id();
            let filenames = engine.build(kind, &mut used);
            let current = existing.get(id);
            let hlc = crate::hlc::now();
            if !filenames.is_empty() {
                let label = request.labels.get(id);
                // A rename lives in the preference; otherwise the caller's language wins,
                // so a mix follows the app when it changes language.
                let name = preferences
                    .get(id)
                    .and_then(|(title, _)| title.clone())
                    .or_else(|| label.map(|label| label.title.clone()))
                    .or_else(|| current.map(|playlist| playlist.name.clone()))
                    .unwrap_or_else(|| id.to_owned());
                let description = label
                    .map(|label| label.description.clone())
                    .or_else(|| current.and_then(|playlist| playlist.description.clone()));
                let songs: Vec<Value> = filenames
                    .iter()
                    .map(|filename| json!({"song_filename": filename, "added_at": request.now}))
                    .collect();
                playlist_save(
                    &json!({
                        "playlist": {
                            "id": id,
                            "name": name,
                            "description": description,
                            "is_recommendation": 1,
                            "created_at": current.map_or(request.now, |playlist| playlist.created_at),
                            "updated_at": request.now,
                            "songs": songs,
                        },
                        "hlc": hlc,
                    }),
                    &mut self.data,
                )?;
            } else if current.is_some() {
                playlist_delete(&json!({"playlistId": id, "hlc": hlc}), &mut self.data)?;
            } else {
                continue;
            }
            outcome.changed = true;
            outcome.hlc = hlc;
        }
        Ok(outcome)
    }

    /// The tracks a mix may use and when each was added, in library order.
    fn mix_pool(
        &self,
        only: Option<&[String]>,
    ) -> Result<(Vec<LibraryTrack>, Vec<Option<f64>>), String> {
        let added: HashMap<String, f64> = read_rows(
            &self.data,
            "SELECT filename, created_epoch_sec FROM song WHERE created_epoch_sec > 0",
            [],
        )?
        .into_iter()
        .filter_map(|row| {
            Some((
                row["filename"].as_str()?.to_owned(),
                row["created_epoch_sec"].as_f64()?,
            ))
        })
        .collect();
        let local = library_tracks(&self.data)?;
        let streamed: Vec<(LibraryTrack, bool)> = read_rows(
            &self.data,
            "SELECT filename, remote_id, title, artist, album, cover_url, duration_ms FROM remote_song",
            [],
        )?
        .into_iter()
        .filter_map(|row| {
            let text = |field: &str| row[field].as_str().unwrap_or_default().to_owned();
            let title = text("title");
            // A placeholder row is titled with its own video id until the track is played.
            let described = !title.trim().is_empty() && title != text("remote_id");
            Some((
                LibraryTrack {
                    filename: row["filename"].as_str()?.to_owned(),
                    title,
                    artist: text("artist"),
                    album: text("album"),
                    genres: Vec::new(),
                    path: String::new(),
                    cover: row["cover_url"].as_str().map(str::to_owned),
                    duration_ms: row["duration_ms"].as_i64(),
                    has_lyrics: false,
                },
                described,
            ))
        })
        .collect();
        // Hidden songs stay out of every mix, whoever supplied the pool.
        let mut seen: HashSet<String> = self.filenames(LibraryList::Hidden)?.into_iter().collect();
        let pool: Vec<LibraryTrack> = match only {
            Some(filenames) => {
                let mut known: HashMap<String, LibraryTrack> = streamed
                    .into_iter()
                    .map(|(track, _)| (track.filename.clone(), track))
                    .collect();
                known.extend(
                    local
                        .into_iter()
                        .map(|track| (track.filename.clone(), track)),
                );
                filenames
                    .iter()
                    .filter(|filename| seen.insert((*filename).clone()))
                    .filter_map(|filename| known.remove(filename))
                    .collect()
            }
            None => local
                .into_iter()
                .chain(
                    streamed
                        .into_iter()
                        .filter(|(_, described)| *described)
                        .map(|(track, _)| track),
                )
                .filter(|track| seen.insert(track.filename.clone()))
                .collect(),
        };
        let added = pool
            .iter()
            .map(|track| added.get(&track.filename).copied())
            .collect();
        Ok((pool, added))
    }

    /// The shared smart shuffle taste snapshot, typed for the engine.
    fn mix_profile(&self, now: f64, pool: &[LibraryTrack]) -> Result<Profile, String> {
        let mut metadata = self.shuffle_metadata()?;
        for track in pool {
            metadata
                .entry(track.filename.clone())
                .or_insert_with(|| TrackInfo {
                    artist: track.artist.clone(),
                    genres: track.genres.clone(),
                    ..TrackInfo::default()
                });
        }
        Ok(Profile::from_snapshot(
            &self.shuffle_taste(now, &metadata, true)?,
        ))
    }

    fn mix_catalog(
        &self,
        pool: Vec<LibraryTrack>,
        added: Vec<Option<f64>>,
        current: HashMap<Recommendation, Vec<String>>,
        now: f64,
    ) -> Result<Catalog, String> {
        let lifetime = read_rows(
            &self.stats,
            "SELECT song_filename, COUNT(CASE WHEN play_ratio > 0.25 THEN 1 END) AS plays,
                    MAX(CASE WHEN play_ratio > 0.25 THEN timestamp END) AS last
             FROM playevent GROUP BY song_filename",
            [],
        )?
        .into_iter()
        .filter_map(|row| {
            Some((
                row["song_filename"].as_str()?.to_owned(),
                (
                    row["plays"].as_u64().unwrap_or_default(),
                    row["last"].as_f64(),
                ),
            ))
        })
        .collect();
        let groups = read_rows(&self.data, "SELECT filename, group_id FROM merged_song", [])?
            .into_iter()
            .filter_map(|row| {
                Some((
                    row["filename"].as_str()?.to_owned(),
                    row["group_id"].as_str()?.to_owned(),
                ))
            })
            .collect();
        let mut playlists: HashMap<String, Vec<String>> = HashMap::new();
        for row in read_rows(
            &self.data,
            "SELECT ps.playlist_id, ps.song_filename FROM playlist_song ps
             JOIN playlist p ON p.id = ps.playlist_id
             WHERE COALESCE(p.is_recommendation, 0) = 0",
            [],
        )? {
            let (Some(playlist), Some(filename)) =
                (row["playlist_id"].as_str(), row["song_filename"].as_str())
            else {
                continue;
            };
            playlists
                .entry(playlist.to_owned())
                .or_default()
                .push(filename.to_owned());
        }
        let tracks = pool
            .into_iter()
            .zip(added)
            .map(|(track, added)| CatalogTrack {
                filename: track.filename,
                artist: track.artist,
                album: track.album,
                genres: track.genres,
                added,
                duration_ms: track.duration_ms,
            })
            .collect();
        Ok(Catalog {
            tracks,
            favorites: self
                .filenames(LibraryList::Favorites)?
                .into_iter()
                .collect(),
            suggest_less: self
                .filenames(LibraryList::SuggestLess)?
                .into_iter()
                .collect(),
            groups,
            playlists: playlists.into_values().collect(),
            lifetime,
            sessions: self.mix_sessions(now)?,
            current,
        })
    }

    /// The latest listening sessions, newest first, each listen in the order it played.
    fn mix_sessions(&self, now: f64) -> Result<Vec<Vec<String>>, String> {
        let sessions: Vec<String> = read_rows(
            &self.stats,
            "SELECT ps.id FROM playsession ps LEFT JOIN playevent pe ON ps.id = pe.session_id
             WHERE ps.start_time >= ?3
             GROUP BY ps.id HAVING (ps.end_time - ps.start_time) >= ?1 OR COUNT(pe.id) > 0
             ORDER BY ps.start_time DESC LIMIT ?2",
            rusqlite::params![SESSION_MIN_SECONDS, SESSION_LIMIT, now - SESSION_MAX_AGE],
        )?
        .into_iter()
        .filter_map(|row| row["id"].as_str().map(str::to_owned))
        .collect();
        sessions
            .iter()
            .map(|session| {
                // Skipped listens say nothing about where the session was heading.
                Ok(read_rows(
                    &self.stats,
                    "SELECT song_filename FROM playevent
                     WHERE session_id = ?1 AND play_ratio > 0.25 ORDER BY timestamp ASC",
                    [session],
                )?
                .into_iter()
                .filter_map(|row| row["song_filename"].as_str().map(str::to_owned))
                .collect())
            })
            .collect::<Result<Vec<Vec<String>>, String>>()
            .map(|sessions| sessions.into_iter().filter(|s| !s.is_empty()).collect())
    }
}

fn column(rows: Vec<Value>, field: &str) -> HashSet<String> {
    rows.into_iter()
        .filter_map(|row| row[field].as_str().map(str::to_owned))
        .collect()
}
