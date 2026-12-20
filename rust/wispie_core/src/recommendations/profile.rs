//! What the engine reads: the library side (`Catalog`) and the listener side (`Profile`),
//! both keyed by filename so either can mention songs the other does not hold.

use std::collections::{HashMap, HashSet};

use serde_json::Value;

use super::Recommendation;

pub(crate) struct CatalogTrack {
    pub filename: String,
    pub artist: String,
    pub album: String,
    pub genres: Vec<String>,
    pub added: Option<f64>,
    pub duration_ms: Option<i64>,
}

#[derive(Default)]
pub(crate) struct Catalog {
    /// The pool every mix draws from, hidden songs already removed.
    pub tracks: Vec<CatalogTrack>,
    pub favorites: HashSet<String>,
    pub suggest_less: HashSet<String>,
    /// filename -> merged group id. A mix never holds two versions of one song.
    pub groups: HashMap<String, String>,
    /// The listener's own playlists, each as its filenames.
    pub playlists: Vec<Vec<String>>,
    /// Every kept play ever recorded (count, latest), beyond the taste window.
    pub lifetime: HashMap<String, (u64, Option<f64>)>,
    /// Latest listening sessions, newest first, listens in play order.
    pub sessions: Vec<Vec<String>>,
    /// Songs each saved mix holds now: what keeps mixes apart and rotates the artist mix.
    pub current: HashMap<Recommendation, Vec<String>>,
}

#[derive(Clone, Copy, Default)]
pub(crate) struct SongTaste {
    pub long: f64,
    pub trend: f64,
    pub saturation: f64,
    pub skip_rate: f64,
    pub momentum: f64,
    pub intent: f64,
    pub plays: i64,
    pub daypart: Option<[f64; 4]>,
    pub last_played: Option<f64>,
}

#[derive(Clone, Copy, Default)]
pub(crate) struct ArtistTaste {
    pub long: f64,
    pub trend: f64,
    pub momentum: f64,
    pub daypart: Option<[f64; 4]>,
}

/// The smart shuffle taste snapshot, typed. Built from its columnar reply so the
/// mixes and shuffle can never disagree on what the listener likes.
#[derive(Default)]
pub(crate) struct Profile {
    pub songs: HashMap<String, SongTaste>,
    pub artists: HashMap<String, ArtistTaste>,
    pub co_play: HashMap<String, Vec<(String, f64)>>,
    pub artist_co_play: HashMap<String, Vec<(String, f64)>>,
    pub newness: HashMap<String, f64>,
    /// Lowercased genre -> listening mass.
    pub genre_mass: HashMap<String, f64>,
}

impl Profile {
    pub fn from_snapshot(snapshot: &Value) -> Self {
        let songs = &snapshot["songs"];
        let artists = &snapshot["artists"];
        let column = |table: &Value, key: &str, index: usize| -> f64 {
            table[key][index].as_f64().unwrap_or_default()
        };
        let song_names = songs["filenames"].as_array().cloned().unwrap_or_default();
        let artist_names = artists["keys"].as_array().cloned().unwrap_or_default();
        Self {
            songs: song_names
                .iter()
                .enumerate()
                .filter_map(|(index, name)| {
                    Some((
                        name.as_str()?.to_owned(),
                        SongTaste {
                            long: column(songs, "longMass", index),
                            trend: column(songs, "trendMass", index),
                            saturation: column(songs, "saturation", index),
                            skip_rate: column(songs, "skipRate", index),
                            momentum: column(songs, "momentum", index),
                            intent: column(songs, "intentMass", index),
                            plays: songs["playCount"][index].as_i64().unwrap_or_default(),
                            daypart: daypart(&songs["daypart"][index]),
                            last_played: songs["lastPlayed"][index].as_f64(),
                        },
                    ))
                })
                .collect(),
            artists: artist_names
                .iter()
                .enumerate()
                .filter_map(|(index, name)| {
                    Some((
                        name.as_str()?.to_owned(),
                        ArtistTaste {
                            long: column(artists, "longMass", index),
                            trend: column(artists, "trendMass", index),
                            momentum: column(artists, "momentum", index),
                            daypart: daypart(&artists["daypart"][index]),
                        },
                    ))
                })
                .collect(),
            co_play: edges(&snapshot["coPlay"]),
            artist_co_play: edges(&snapshot["artistCoPlay"]),
            newness: snapshot["newness"]["filenames"]
                .as_array()
                .into_iter()
                .flatten()
                .zip(
                    snapshot["newness"]["values"]
                        .as_array()
                        .into_iter()
                        .flatten(),
                )
                .filter_map(|(name, value)| Some((name.as_str()?.to_owned(), value.as_f64()?)))
                .collect(),
            genre_mass: snapshot["genreMass"]
                .as_object()
                .into_iter()
                .flatten()
                .filter_map(|(genre, mass)| Some((genre.trim().to_lowercase(), mass.as_f64()?)))
                .fold(HashMap::new(), |mut acc, (genre, mass)| {
                    *acc.entry(genre).or_insert(0.0) += mass;
                    acc
                }),
        }
    }
}

fn daypart(value: &Value) -> Option<[f64; 4]> {
    let values = value.as_array()?;
    let mut out = [1.0; 4];
    for (slot, value) in out.iter_mut().zip(values) {
        *slot = value.as_f64()?;
    }
    (values.len() == 4).then_some(out)
}

fn edges(value: &Value) -> HashMap<String, Vec<(String, f64)>> {
    value
        .as_object()
        .into_iter()
        .flatten()
        .map(|(source, targets)| {
            (
                source.clone(),
                targets
                    .as_object()
                    .into_iter()
                    .flatten()
                    .filter_map(|(target, weight)| Some((target.clone(), weight.as_f64()?)))
                    .collect(),
            )
        })
        .collect()
}
