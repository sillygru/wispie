use std::{
    collections::{HashMap, HashSet},
    time::{SystemTime, UNIX_EPOCH},
};

use serde_json::{json, Value};

use super::{read_rows, Library, LibraryList, LibraryTrack};
use crate::{model::SongJson, taste::artist_key};

/// The library's song orders, the same rules as the Flutter sort menu.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TrackOrder {
    Title,
    Artist,
    Album,
    /// Newest first.
    DateAdded,
    ReleaseNewest,
    ReleaseOldest,
    /// Most played first.
    PlayCount,
    /// Most recent first.
    RecentlyPlayed,
    /// Best match for the listener's taste first, as shuffle would pick.
    Recommended,
}

impl TrackOrder {
    fn id(self) -> &'static str {
        match self {
            Self::Title => "title",
            Self::Artist => "artist",
            Self::Album => "album",
            Self::DateAdded => "dateAdded",
            Self::ReleaseNewest => "songDateNewOld",
            Self::ReleaseOldest => "songDateOldNew",
            Self::PlayCount => "playCount",
            Self::RecentlyPlayed => "recentlyPlayed",
            Self::Recommended => "recommended",
        }
    }
}

impl Library {
    /// Returns indices into `tracks` in `order`. `familiarity` only shapes `Recommended`.
    pub fn sort_tracks(
        &self,
        tracks: &[LibraryTrack],
        order: TrackOrder,
        familiarity: f64,
    ) -> Result<Vec<usize>, String> {
        if tracks.len() <= 1 {
            return Ok((0..tracks.len()).collect());
        }
        let facts: HashMap<String, Value> = read_rows(
            &self.data,
            "SELECT filename, play_count, mtime, created_epoch_sec, song_date_epoch_sec FROM song",
            [],
        )?
        .into_iter()
        .filter_map(|row| Some((row["filename"].as_str()?.to_owned(), row)))
        .collect();
        let songs: Vec<SongJson> = tracks
            .iter()
            .map(|track| {
                let fact = facts.get(&track.filename);
                let number = |field: &str| fact.and_then(|row| row[field].as_f64());
                SongJson {
                    title: track.title.clone(),
                    artist: track.artist.clone(),
                    album: track.album.clone(),
                    genres: Some(track.genres.clone()),
                    filename: track.filename.clone(),
                    url: track.path.clone(),
                    play_count: fact
                        .and_then(|row| row["play_count"].as_i64())
                        .unwrap_or_default(),
                    mtime: number("mtime"),
                    created_epoch_sec: number("created_epoch_sec"),
                    song_date_epoch_sec: number("song_date_epoch_sec"),
                    ..SongJson::default()
                }
            })
            .collect();
        let mut request = json!({ "op": "sort", "songs": songs, "order": order.id() });
        match order {
            TrackOrder::RecentlyPlayed => {
                let last_played: serde_json::Map<String, Value> = read_rows(
                    &self.stats,
                    "SELECT song_filename, MAX(timestamp) AS last_played FROM playevent
                     WHERE play_ratio > 0.25 GROUP BY song_filename",
                    [],
                )?
                .into_iter()
                .filter_map(|row| {
                    Some((
                        row["song_filename"].as_str()?.to_owned(),
                        row["last_played"].clone(),
                    ))
                })
                .collect();
                request["lastPlayed"] = Value::Object(last_played);
            }
            TrackOrder::Recommended => {
                self.recommendation_inputs(tracks, familiarity, &mut request)?
            }
            _ => {}
        }
        let reply = crate::library_view::run(request);
        reply["order"]
            .as_array()
            .ok_or("missing sort order")?
            .iter()
            .map(|index| {
                index
                    .as_u64()
                    .map(|index| index as usize)
                    .filter(|&index| index < tracks.len())
                    .ok_or_else(|| "invalid sort index".to_owned())
            })
            .collect()
    }

    fn recommendation_inputs(
        &self,
        tracks: &[LibraryTrack],
        familiarity: f64,
        request: &mut Value,
    ) -> Result<(), String> {
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs_f64();
        let mut metadata = self.shuffle_metadata()?;
        for track in tracks {
            metadata.entry(track.filename.clone()).or_insert_with(|| {
                super::smart_queue::TrackInfo {
                    artist: track.artist.clone(),
                    genres: track.genres.clone(),
                    ..Default::default()
                }
            });
        }
        let present: HashSet<&str> = tracks.iter().map(|track| track.filename.as_str()).collect();
        let keep = |names: Vec<String>| -> Vec<String> {
            names
                .into_iter()
                .filter(|name| present.contains(name.as_str()))
                .collect()
        };
        let playlist: Vec<String> = read_rows(
            &self.data,
            "SELECT DISTINCT ps.song_filename FROM playlist_song ps
             JOIN playlist p ON p.id = ps.playlist_id
             WHERE COALESCE(p.is_recommendation, 0) = 0",
            [],
        )?
        .into_iter()
        .filter_map(|row| row["song_filename"].as_str().map(str::to_owned))
        .collect();
        let artist_keys: serde_json::Map<String, Value> = tracks
            .iter()
            .map(|track| {
                (
                    track.filename.clone(),
                    json!(artist_key(&track.artist, &track.filename)),
                )
            })
            .collect();
        // Only its presence matters once a taste snapshot is supplied.
        request["weights"] = json!({});
        request["taste"] = self.shuffle_taste(now, &metadata, false)?;
        request["familiarity"] = json!(familiarity.clamp(0.0, 1.0));
        request["favoriteMultiplier"] = json!(1.2);
        request["suggestLessMultiplier"] = json!(0.2);
        request["artistKeys"] = Value::Object(artist_keys);
        request["favorites"] = json!(keep(self.filenames(LibraryList::Favorites)?));
        request["suggestLess"] = json!(keep(self.filenames(LibraryList::SuggestLess)?));
        request["playlist"] = json!(keep(playlist));
        Ok(())
    }
}
