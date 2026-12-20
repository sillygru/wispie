//! Turns a catalog and a taste profile into mixes: score every track for a mix,
//! sample with controlled variety, keep artists and versions apart, then order the
//! picks so each song leads naturally into the next.

use std::collections::{HashMap, HashSet};

use super::graph::{Graph, Node};
use super::profile::{ArtistTaste, Catalog, Profile, SongTaste};
use super::Recommendation;
use crate::taste::artist_key;

const DAY: f64 = 86_400.0;
/// Interludes and intros rarely belong in a discovery mix.
const SHORT_TRACK_MS: i64 = 45_000;

struct Track {
    taste: SongTaste,
    artist_taste: ArtistTaste,
    group: Option<usize>,
    favorite: bool,
    suggest_less: bool,
    lifetime: u64,
    last_played: Option<f64>,
    newness: f64,
    short: bool,
    /// 0..1, how much the listener likes this song from their own behaviour.
    preference: f64,
    /// 0..1, how close it is to everything they like.
    relevance: f64,
}

impl Track {
    fn heard(&self) -> bool {
        self.lifetime > 0 || self.taste.plays > 0
    }

    fn penalty(&self) -> f64 {
        if self.suggest_less {
            0.25
        } else {
            1.0
        }
    }

    fn skip_factor(&self, strength: f64) -> f64 {
        1.0 - strength * self.taste.skip_rate.clamp(0.0, 1.0)
    }
}

/// How one mix picks: its size, how adventurous the sampling is, and how far
/// artists and albums are kept apart.
struct Spec {
    size: usize,
    min: usize,
    temperature: f64,
    artist_cap: usize,
    album_cap: usize,
    /// Fewer repeats of songs other mixes already hold.
    spread: bool,
    /// (artist slot, cap) for the one artist a mix is about.
    focus: Option<(usize, usize)>,
    /// 0 keeps score order, 1 leans fully into song-to-song flow.
    flow: f64,
}

impl Spec {
    fn new(size: usize, min: usize, temperature: f64, artist_cap: usize) -> Self {
        Self {
            size,
            min,
            temperature,
            artist_cap,
            album_cap: artist_cap,
            spread: true,
            focus: None,
            flow: 1.0,
        }
    }
}

pub struct Engine {
    filenames: Vec<String>,
    tracks: Vec<Track>,
    graph: Graph,
    sessions: Vec<Vec<usize>>,
    current: HashMap<Recommendation, Vec<usize>>,
    now: f64,
    daypart: usize,
    familiarity: f64,
    has_taste: bool,
    rng: Rng,
}

impl Engine {
    pub(crate) fn new(
        catalog: Catalog,
        profile: Profile,
        now: f64,
        offset_minutes: i32,
        familiarity: f64,
    ) -> Result<Self, String> {
        let mut seed = [0_u8; 8];
        getrandom::getrandom(&mut seed).map_err(|error| error.to_string())?;
        let rng = Rng(u64::from_le_bytes(seed) | 1);

        let index: HashMap<&str, usize> = catalog
            .tracks
            .iter()
            .enumerate()
            .map(|(slot, track)| (track.filename.as_str(), slot))
            .collect();
        let mut slots = Slots::default();
        let mut album_slots = Slots::default();
        let mut genre_slots = Slots::default();
        let mut group_slots = Slots::default();
        let mut playlists_of: Vec<Vec<usize>> = vec![Vec::new(); catalog.tracks.len()];
        let mut playlist_members = Vec::new();
        for filenames in &catalog.playlists {
            let members: Vec<usize> = filenames
                .iter()
                .filter_map(|filename| index.get(filename.as_str()).copied())
                .collect::<HashSet<_>>()
                .into_iter()
                .collect();
            // A one-song playlist links nothing to anything.
            if members.len() < 2 {
                continue;
            }
            for &member in &members {
                playlists_of[member].push(playlist_members.len());
            }
            playlist_members.push(members);
        }

        let mut nodes = Vec::with_capacity(catalog.tracks.len());
        let mut tracks = Vec::with_capacity(catalog.tracks.len());
        for (slot, track) in catalog.tracks.iter().enumerate() {
            let key = artist_key(&track.artist, &track.filename);
            let artist = slots.slot(&key);
            let album = track.album.trim().to_lowercase();
            let album =
                (!album.is_empty()).then(|| album_slots.slot(&format!("{key}\u{1}{album}")));
            let mut genres: Vec<usize> = track
                .genres
                .iter()
                .map(|genre| genre.trim().to_lowercase())
                .filter(|genre| !genre.is_empty())
                .map(|genre| genre_slots.slot(&genre))
                .collect();
            genres.sort_unstable();
            genres.dedup();
            nodes.push(Node {
                artist,
                album,
                genres,
                playlists: std::mem::take(&mut playlists_of[slot]),
            });
            let taste = profile
                .songs
                .get(&track.filename)
                .copied()
                .unwrap_or_default();
            let (lifetime, lifetime_last) = catalog
                .lifetime
                .get(&track.filename)
                .copied()
                .unwrap_or_default();
            tracks.push(Track {
                taste,
                artist_taste: profile.artists.get(&key).copied().unwrap_or_default(),
                group: catalog
                    .groups
                    .get(&track.filename)
                    .map(|group| group_slots.slot(group)),
                favorite: catalog.favorites.contains(&track.filename),
                suggest_less: catalog.suggest_less.contains(&track.filename),
                lifetime,
                last_played: match (lifetime_last, taste.last_played) {
                    (Some(a), Some(b)) => Some(a.max(b)),
                    (a, b) => a.or(b),
                },
                newness: profile
                    .newness
                    .get(&track.filename)
                    .copied()
                    .unwrap_or_default(),
                short: track
                    .duration_ms
                    .is_some_and(|ms| ms > 0 && ms < SHORT_TRACK_MS),
                preference: 0.0,
                relevance: 0.0,
            });
        }
        // Without enough spread in add dates the snapshot reports no newness; the
        // newest additions still deserve a turn in Fresh Finds.
        if tracks.iter().all(|track| track.newness <= 0.0) {
            let mut dated: Vec<(usize, f64)> = catalog
                .tracks
                .iter()
                .enumerate()
                .filter_map(|(slot, track)| track.added.filter(|t| *t > 0.0).map(|t| (slot, t)))
                .collect();
            dated.sort_by(|a, b| b.1.total_cmp(&a.1));
            let window = (dated.len() / 10).clamp(10, 60);
            if dated.len() > window {
                for (rank, (slot, _)) in dated.iter().take(window).enumerate() {
                    tracks[*slot].newness = 1.0 - rank as f64 / window as f64;
                }
            }
        }

        let mut artist_co_play = vec![Vec::new(); slots.names.len()];
        for (source, targets) in &profile.artist_co_play {
            let Some(&source) = slots.index.get(source) else {
                continue;
            };
            artist_co_play[source] = targets
                .iter()
                .filter_map(|(target, weight)| Some((*slots.index.get(target)?, *weight)))
                .collect();
        }
        let mut co_play = vec![Vec::new(); tracks.len()];
        for (source, targets) in &profile.co_play {
            let Some(&source) = index.get(source.as_str()) else {
                continue;
            };
            co_play[source] = targets
                .iter()
                .filter_map(|(target, weight)| Some((*index.get(target.as_str())?, *weight)))
                .collect();
        }
        // Genres the listener actually plays pull harder than tags they ignore.
        let genre_bias: Vec<f64> = genre_slots
            .names
            .iter()
            .map(|genre| profile.genre_mass.get(genre).copied().unwrap_or_default())
            .collect();
        let mut graph = Graph {
            nodes,
            artists: Vec::new(),
            albums: Vec::new(),
            genres: Vec::new(),
            playlists: playlist_members,
            co_play,
            artist_co_play,
        };
        graph.artists = bucket(&graph.nodes, slots.names.len(), |node| vec![node.artist]);
        graph.albums = bucket(&graph.nodes, album_slots.names.len(), |node| {
            node.album.into_iter().collect()
        });
        graph.genres = bucket(&graph.nodes, genre_slots.names.len(), |node| {
            node.genres.clone()
        });

        let current_slots = catalog
            .current
            .iter()
            .map(|(kind, filenames)| {
                (
                    *kind,
                    filenames
                        .iter()
                        .filter_map(|filename| index.get(filename.as_str()).copied())
                        .collect(),
                )
            })
            .collect();
        let sessions = catalog
            .sessions
            .iter()
            .map(|session| {
                session
                    .iter()
                    .filter_map(|filename| index.get(filename.as_str()).copied())
                    .collect()
            })
            .collect();
        let offset = offset_minutes as f64 * 60.0;
        let mut engine = Self {
            filenames: catalog
                .tracks
                .into_iter()
                .map(|track| track.filename)
                .collect(),
            tracks,
            graph,
            sessions,
            current: current_slots,
            now,
            daypart: daypart_at(now, offset),
            familiarity: familiarity.clamp(0.0, 1.0),
            has_taste: false,
            rng,
        };
        engine.score_preferences(&genre_bias);
        Ok(engine)
    }

    fn score_preferences(&mut self, genre_bias: &[f64]) {
        let raw: Vec<f64> = self
            .tracks
            .iter()
            .map(|track| {
                let taste = &track.taste;
                let mut value = taste.long.ln_1p()
                    + 0.6 * taste.trend.ln_1p()
                    + 0.5 * taste.intent.ln_1p()
                    + 0.25 * (track.lifetime as f64).ln_1p()
                    + if track.favorite { 1.0 } else { 0.0 }
                    + 0.4 * taste.momentum;
                if taste.plays >= 2 {
                    value -= 1.2 * taste.skip_rate;
                }
                if track.suggest_less {
                    value = value * 0.3 - 0.3;
                }
                value.max(0.0)
            })
            .collect();
        let scale = quantile(&raw, 0.95);
        self.has_taste = scale > 0.0;
        for (track, value) in self.tracks.iter_mut().zip(&raw) {
            track.preference = if scale > 0.0 {
                (value / scale).min(1.0)
            } else {
                0.0
            };
        }
        let mut seeds: Vec<f64> = self.tracks.iter().map(|track| track.preference).collect();
        // A genre the listener plays a lot seeds a little even before any one song does.
        let genre_peak = genre_bias.iter().copied().fold(0.0, f64::max);
        if genre_peak > 0.0 {
            for (seed, node) in seeds.iter_mut().zip(&self.graph.nodes) {
                let lift = node
                    .genres
                    .iter()
                    .map(|&genre| genre_bias[genre] / genre_peak)
                    .fold(0.0, f64::max);
                *seed *= 1.0 + 0.25 * lift;
            }
        }
        let relevance = self.graph.propagate(&seeds);
        for (track, value) in self.tracks.iter_mut().zip(relevance) {
            track.relevance = value;
        }
    }

    /// Builds one mix. `used` counts how many mixes already hold each song, by
    /// filename; the mix's own picks are added to it.
    pub fn build(&mut self, kind: Recommendation, used: &mut HashMap<String, u32>) -> Vec<String> {
        let (scores, spec) = match kind {
            Recommendation::QuickPicks => self.quick_picks(),
            Recommendation::OnRepeat => self.on_repeat(),
            Recommendation::TopHits => self.top_hits(),
            Recommendation::FreshFinds => self.fresh_finds(),
            Recommendation::ForgottenFavorites => self.forgotten_favorites(),
            Recommendation::QuickRefresh => self.quick_refresh(),
            Recommendation::DeepCuts => self.deep_cuts(),
            Recommendation::ArtistMix => self.artist_mix(),
            Recommendation::RightNow => self.right_now(),
            Recommendation::KeepGoing => self.keep_going(),
        };
        let picks = self.select(scores, &spec, used);
        let ordered = self.sequence(picks, spec.flow);
        let filenames: Vec<String> = ordered
            .into_iter()
            .map(|slot| self.filenames[slot].clone())
            .collect();
        for filename in &filenames {
            *used.entry(filename.clone()).or_insert(0) += 1;
        }
        filenames
    }

    fn rest(&self, track: &Track) -> f64 {
        let mut rest = 1.0 / (1.0 + 0.5 * track.taste.saturation);
        if let Some(last) = track.last_played {
            if self.now - last < 6.0 * 3600.0 {
                rest *= 0.5;
            }
        }
        rest
    }

    /// 0.5..2, how much more this song (or its artist) gets played at this time of day.
    fn daypart_fit(&self, track: &Track) -> Option<f64> {
        track
            .taste
            .daypart
            .or(track.artist_taste.daypart)
            .map(|lift| lift[self.daypart])
    }

    fn days_since(&self, track: &Track) -> Option<f64> {
        track
            .last_played
            .map(|last| ((self.now - last) / DAY).max(0.0))
    }

    fn quick_picks(&self) -> (Vec<(usize, f64)>, Spec) {
        let familiar = 0.35 + 0.65 * self.familiarity;
        let discover = 0.35 + 0.65 * (1.0 - self.familiarity);
        let scores = self
            .tracks
            .iter()
            .enumerate()
            .map(|(slot, track)| {
                if !self.has_taste {
                    // Nothing to go on yet: lean on what was added lately, with plenty of variety.
                    return (slot, 0.2 + 0.8 * track.newness);
                }
                let base = familiar * track.preference + discover * 0.85 * track.relevance;
                let fit = self.daypart_fit(track).unwrap_or(1.0).sqrt();
                (
                    slot,
                    base * fit * self.rest(track) * track.penalty() * track.skip_factor(0.6),
                )
            })
            .collect();
        let mut spec = Spec::new(12, 1, if self.has_taste { 0.3 } else { 1.0 }, 2);
        spec.spread = false;
        (scores, spec)
    }

    fn on_repeat(&self) -> (Vec<(usize, f64)>, Spec) {
        let scores = self
            .tracks
            .iter()
            .enumerate()
            .filter(|(_, track)| track.taste.plays >= 2 && track.taste.trend > 0.5)
            .map(|(slot, track)| {
                let lift = (1.0 + 0.5 * track.taste.momentum).max(0.1);
                (
                    slot,
                    track.taste.trend * lift * track.skip_factor(1.0) * track.penalty(),
                )
            })
            .collect();
        let mut spec = Spec::new(25, 5, 0.08, 4);
        spec.spread = false;
        spec.flow = 0.4;
        (scores, spec)
    }

    fn top_hits(&self) -> (Vec<(usize, f64)>, Spec) {
        let scores = self
            .tracks
            .iter()
            .enumerate()
            .filter(|(_, track)| track.lifetime >= 3 || (track.favorite && track.heard()))
            .map(|(slot, track)| {
                let taste = &track.taste;
                let strength = taste.long.ln_1p()
                    + 0.6 * (track.lifetime as f64).ln_1p()
                    + if track.favorite { 0.8 } else { 0.0 }
                    + 0.4 * taste.intent.ln_1p();
                // A favourite the listener now skips has stopped being a top hit.
                let cooling = 1.0 + 0.5 * taste.momentum.min(0.0);
                (
                    slot,
                    strength * cooling * track.skip_factor(0.7) * track.penalty(),
                )
            })
            .collect();
        let mut spec = Spec::new(25, 5, 0.1, 3);
        spec.spread = false;
        spec.flow = 0.4;
        (scores, spec)
    }

    fn fresh_finds(&self) -> (Vec<(usize, f64)>, Spec) {
        let scores = self
            .tracks
            .iter()
            .enumerate()
            .filter(|(_, track)| track.newness > 0.0 && !track.short)
            .map(|(slot, track)| {
                let fit = if self.has_taste {
                    0.3 + 0.7 * track.relevance
                } else {
                    1.0
                };
                let novelty = if track.heard() {
                    0.55 + 0.45 * track.preference
                } else {
                    1.0
                };
                (
                    slot,
                    track.newness.powf(0.6)
                        * fit
                        * novelty
                        * track.skip_factor(0.8)
                        * track.penalty(),
                )
            })
            .collect();
        (scores, Spec::new(25, 5, 0.3, 3))
    }

    fn forgotten_favorites(&self) -> (Vec<(usize, f64)>, Spec) {
        let recent: HashSet<usize> = self.sessions.iter().take(5).flatten().copied().collect();
        let scores = self
            .tracks
            .iter()
            .enumerate()
            .filter(|(slot, track)| {
                let loved = track.lifetime >= 4 || track.favorite || track.taste.long >= 1.5;
                let rested = self.days_since(track).is_none_or(|days| days >= 30.0);
                loved
                    && rested
                    && (track.heard() || track.favorite)
                    && track.taste.momentum > -0.4
                    && !recent.contains(slot)
            })
            .map(|(slot, track)| {
                let strength = 0.6 * (track.lifetime as f64).ln_1p()
                    + if track.favorite { 1.0 } else { 0.0 }
                    + 0.8 * track.taste.long.ln_1p()
                    + 0.4 * track.taste.intent.ln_1p();
                let absence = self
                    .days_since(track)
                    .map_or(1.0, |days| (days / 120.0).min(1.0).sqrt());
                (
                    slot,
                    strength * absence * track.skip_factor(0.7) * track.penalty(),
                )
            })
            .collect();
        (scores, Spec::new(25, 5, 0.3, 2))
    }

    fn quick_refresh(&self) -> (Vec<(usize, f64)>, Spec) {
        let scores = self
            .tracks
            .iter()
            .enumerate()
            .filter(|(_, track)| {
                (1..=3).contains(&track.lifetime)
                    && !track.favorite
                    && !track.short
                    && track.taste.skip_rate < 0.6
                    && self.days_since(track).is_none_or(|days| days >= 7.0)
            })
            .map(|(slot, track)| {
                (
                    slot,
                    (0.25 + track.relevance)
                        * track.skip_factor(1.0)
                        * self.rest(track)
                        * track.penalty(),
                )
            })
            .collect();
        (scores, Spec::new(25, 5, 0.4, 2))
    }

    fn deep_cuts(&self) -> (Vec<(usize, f64)>, Spec) {
        if !self.has_taste {
            return (Vec::new(), Spec::new(25, 5, 0.45, 2));
        }
        let scores = self
            .tracks
            .iter()
            .enumerate()
            .filter(|(_, track)| {
                !track.heard() && !track.favorite && !track.short && track.relevance > 0.02
            })
            .map(|(slot, track)| {
                let fit = self.daypart_fit(track).unwrap_or(1.0).sqrt();
                (slot, track.relevance.powf(1.3) * fit * track.penalty())
            })
            .collect();
        let mut spec = Spec::new(25, 5, 0.45, 2);
        spec.album_cap = 1;
        (scores, spec)
    }

    /// The artist of the day: one the listener is into, rotated so it is not the
    /// same face every morning, plus the artists they play alongside.
    fn artist_mix(&mut self) -> (Vec<(usize, f64)>, Spec) {
        let empty = (Vec::new(), Spec::new(25, 5, 0.25, 2));
        let mut members: HashMap<usize, Vec<usize>> = HashMap::new();
        for (slot, node) in self.graph.nodes.iter().enumerate() {
            if !self.tracks[slot].suggest_less {
                members.entry(node.artist).or_default().push(slot);
            }
        }
        let mut ranked: Vec<(usize, f64)> = members
            .iter()
            .filter(|(_, songs)| songs.len() >= 4)
            .map(|(&artist, songs)| {
                let taste = self.tracks[songs[0]].artist_taste;
                let favorites = songs
                    .iter()
                    .filter(|&&slot| self.tracks[slot].favorite)
                    .count();
                let preference: f64 = songs.iter().map(|&slot| self.tracks[slot].preference).sum();
                let score = 1.5 * taste.trend.ln_1p()
                    + taste.long.ln_1p()
                    + 0.5 * taste.momentum
                    + 0.2 * favorites as f64
                    + 0.3 * preference.ln_1p();
                (artist, score)
            })
            .filter(|(_, score)| *score > 0.0)
            .collect();
        if ranked.is_empty() {
            return empty;
        }
        ranked.sort_by(|a, b| b.1.total_cmp(&a.1).then(a.0.cmp(&b.0)));
        ranked.truncate(5);
        let previous = self
            .current
            .get(&Recommendation::ArtistMix)
            .and_then(|songs| {
                let mut counts: HashMap<usize, usize> = HashMap::new();
                for &slot in songs {
                    *counts.entry(self.graph.nodes[slot].artist).or_default() += 1;
                }
                counts
                    .into_iter()
                    .max_by_key(|(_, count)| *count)
                    .map(|(artist, _)| artist)
            });
        if ranked.len() > 1 {
            ranked.retain(|(artist, _)| Some(*artist) != previous);
        }
        let total: f64 = ranked.iter().map(|(_, score)| score * score).sum();
        let mut roll = self.rng.unit() * total;
        let mut focus = ranked[0].0;
        for (artist, score) in &ranked {
            roll -= score * score;
            if roll <= 0.0 {
                focus = *artist;
                break;
            }
        }
        let own = &members[&focus];
        let mut seeds = vec![0.0; self.tracks.len()];
        for &slot in own {
            seeds[slot] = 0.2 + self.tracks[slot].preference;
        }
        let likeness = self.graph.propagate(&seeds);
        let scores = self
            .tracks
            .iter()
            .enumerate()
            .filter_map(|(slot, track)| {
                if self.graph.nodes[slot].artist == focus {
                    let depth = if track.heard() { 1.0 } else { 0.7 };
                    return Some((
                        slot,
                        (1.0 + track.preference + 0.3 * likeness[slot])
                            * depth
                            * track.skip_factor(0.6),
                    ));
                }
                (likeness[slot] > 0.1 && !track.short).then(|| {
                    (
                        slot,
                        likeness[slot]
                            * 0.9
                            * (0.6 + 0.4 * track.preference.max(track.relevance))
                            * track.penalty(),
                    )
                })
            })
            .collect();
        let mut spec = Spec::new(25, 5, 0.25, 2);
        spec.focus = Some((focus, 18));
        spec.spread = false;
        (scores, spec)
    }

    /// What this listener reaches for at this hour, and songs that sound like it.
    fn right_now(&self) -> (Vec<(usize, f64)>, Spec) {
        let spec = Spec::new(20, 8, 0.3, 2);
        let informed = self
            .tracks
            .iter()
            .filter(|track| track.taste.daypart.is_some())
            .count();
        if informed < 8 {
            return (Vec::new(), spec);
        }
        let fits: Vec<f64> = self
            .tracks
            .iter()
            .map(|track| self.daypart_fit(track).unwrap_or(1.0))
            .collect();
        let seeds: Vec<f64> = self
            .tracks
            .iter()
            .zip(&fits)
            .map(|(track, fit)| track.preference * fit * fit)
            .collect();
        let likeness = self.graph.propagate(&seeds);
        let scores = self
            .tracks
            .iter()
            .enumerate()
            .filter(|(slot, track)| !track.short && (fits[*slot] >= 1.05 || likeness[*slot] > 0.3))
            .map(|(slot, track)| {
                let fit = fits[slot];
                (
                    slot,
                    (0.6 * track.preference * fit * fit + 0.4 * likeness[slot])
                        * self.rest(track)
                        * track.skip_factor(0.6)
                        * track.penalty(),
                )
            })
            .collect();
        (scores, spec)
    }

    /// More like the last thing the listener played, picking up where they stopped.
    fn keep_going(&self) -> (Vec<(usize, f64)>, Spec) {
        let spec = Spec::new(20, 5, 0.25, 2);
        // The latest session that says something: a run of skips does not.
        let Some((session, played)) = self.sessions.iter().find_map(|session| {
            let played: HashSet<usize> = session.iter().copied().collect();
            (played.len() >= 2).then_some((session, played))
        }) else {
            return (Vec::new(), spec);
        };
        let mut seeds = vec![0.0; self.tracks.len()];
        let count = session.len() as f64;
        for (position, &slot) in session.iter().enumerate() {
            // Where the session ended says more about the mood than where it began.
            let weight = 0.5 + 0.5 * (position as f64 + 1.0) / count;
            seeds[slot] = f64::max(seeds[slot], weight * self.tracks[slot].penalty());
        }
        let played_groups: HashSet<usize> = played
            .iter()
            .filter_map(|&slot| self.tracks[slot].group)
            .collect();
        let likeness = self.graph.propagate(&seeds);
        let scores = self
            .tracks
            .iter()
            .enumerate()
            .filter(|(slot, track)| {
                !played.contains(slot)
                    && track
                        .group
                        .is_none_or(|group| !played_groups.contains(&group))
                    && !track.short
                    && likeness[*slot] > 0.05
            })
            .map(|(slot, track)| {
                (
                    slot,
                    likeness[slot]
                        * (0.5 + 0.5 * track.preference.max(track.relevance))
                        * self.rest(track)
                        * track.skip_factor(0.6)
                        * track.penalty(),
                )
            })
            .collect();
        (scores, spec)
    }

    /// Gumbel top-k: a weighted draw without replacement, so the best songs usually
    /// make it while each refresh still finds something different.
    fn select(
        &mut self,
        scores: Vec<(usize, f64)>,
        spec: &Spec,
        used: &HashMap<String, u32>,
    ) -> Vec<(usize, f64)> {
        let mut keyed: Vec<(usize, f64, f64)> = scores
            .into_iter()
            .filter(|(_, score)| score.is_finite() && *score > 0.0)
            .map(|(slot, mut score)| {
                if spec.spread {
                    let repeats = used.get(&self.filenames[slot]).copied().unwrap_or(0);
                    score *= 0.45_f64.powi(repeats as i32);
                }
                let gumbel = -(-self.rng.unit_open().ln()).ln();
                (slot, score, score.ln() + spec.temperature * gumbel)
            })
            .collect();
        keyed.sort_by(|a, b| b.2.total_cmp(&a.2).then(a.0.cmp(&b.0)));
        // Caps keep variety, not emptiness: a listener who plays three artists still
        // gets a full mix, with the sequencer keeping those artists apart.
        let distinct = |key: &dyn Fn(usize) -> Option<usize>| {
            keyed
                .iter()
                .filter_map(|(slot, _, _)| key(*slot))
                .collect::<HashSet<_>>()
                .len()
                .max(1)
        };
        let artist_cap = spec.artist_cap.max(
            spec.size
                .div_ceil(distinct(&|slot| Some(self.graph.nodes[slot].artist))),
        );
        let album_cap = spec.album_cap.max(
            spec.size
                .div_ceil(distinct(&|slot| self.graph.nodes[slot].album)),
        );

        let mut artists: HashMap<usize, usize> = HashMap::new();
        let mut albums: HashMap<usize, usize> = HashMap::new();
        let mut groups = HashSet::new();
        let mut picks = Vec::with_capacity(spec.size);
        for (slot, score, _) in keyed {
            if picks.len() >= spec.size {
                break;
            }
            let node = &self.graph.nodes[slot];
            let cap = match spec.focus {
                Some((artist, cap)) if artist == node.artist => cap,
                _ => artist_cap,
            };
            if artists.get(&node.artist).copied().unwrap_or(0) >= cap {
                continue;
            }
            let album_cap = if spec.focus.is_some_and(|(artist, _)| artist == node.artist) {
                cap
            } else {
                album_cap
            };
            if let Some(album) = node.album {
                if albums.get(&album).copied().unwrap_or(0) >= album_cap {
                    continue;
                }
            }
            if let Some(group) = self.tracks[slot].group {
                if !groups.insert(group) {
                    continue;
                }
            }
            *artists.entry(node.artist).or_default() += 1;
            if let Some(album) = node.album {
                *albums.entry(album).or_default() += 1;
            }
            picks.push((slot, score));
        }
        if picks.len() < spec.min {
            return Vec::new();
        }
        picks
    }

    /// Orders picks for listening: strong songs early, each next song chosen for how
    /// well it follows the last one, and the same artist never back to back when
    /// anything else is left.
    fn sequence(&self, picks: Vec<(usize, f64)>, flow: f64) -> Vec<usize> {
        if picks.len() <= 2 {
            return picks.into_iter().map(|(slot, _)| slot).collect();
        }
        let peak = picks.iter().map(|(_, score)| *score).fold(0.0, f64::max);
        let mut remaining: Vec<(usize, f64)> = picks
            .into_iter()
            .map(|(slot, score)| (slot, if peak > 0.0 { score / peak } else { 0.0 }))
            .collect();
        let mut order: Vec<usize> = Vec::with_capacity(remaining.len());
        let first = remaining
            .iter()
            .enumerate()
            .max_by(|a, b| a.1 .1.total_cmp(&b.1 .1))
            .map_or(0, |(position, _)| position);
        order.push(remaining.swap_remove(first).0);
        while !remaining.is_empty() {
            let previous = *order.last().unwrap_or(&0);
            let before = order.len().checked_sub(2).map(|position| order[position]);
            let previous_artist = self.graph.nodes[previous].artist;
            let best = remaining
                .iter()
                .enumerate()
                .map(|(position, &(slot, score))| {
                    let artist = self.graph.nodes[slot].artist;
                    let mut value = score;
                    value += flow
                        * (0.35 * self.graph.co_play_between(previous, slot)
                            + 0.15 * self.graph.artists_related(previous_artist, artist)
                            + if self.graph.share_genre(previous, slot) {
                                0.1
                            } else {
                                0.0
                            });
                    if artist == previous_artist {
                        value -= 1.0;
                    }
                    if before.is_some_and(|other| self.graph.nodes[other].artist == artist) {
                        value -= 0.4;
                    }
                    (position, value)
                })
                .max_by(|a, b| a.1.total_cmp(&b.1))
                .map_or(0, |(position, _)| position);
            order.push(remaining.remove(best).0);
        }
        order
    }
}

pub(crate) fn daypart_at(now: f64, offset_seconds: f64) -> usize {
    (((now + offset_seconds).rem_euclid(DAY) / 21_600.0) as usize).min(3)
}

#[derive(Default)]
struct Slots {
    index: HashMap<String, usize>,
    names: Vec<String>,
}

impl Slots {
    fn slot(&mut self, key: &str) -> usize {
        if let Some(slot) = self.index.get(key) {
            return *slot;
        }
        self.names.push(key.to_owned());
        self.index.insert(key.to_owned(), self.names.len() - 1);
        self.names.len() - 1
    }
}

fn bucket(nodes: &[Node], count: usize, keys: impl Fn(&Node) -> Vec<usize>) -> Vec<Vec<usize>> {
    let mut out = vec![Vec::new(); count];
    for (slot, node) in nodes.iter().enumerate() {
        for key in keys(node) {
            out[key].push(slot);
        }
    }
    out
}

fn quantile(values: &[f64], q: f64) -> f64 {
    let mut positive: Vec<f64> = values.iter().copied().filter(|v| *v > 0.0).collect();
    if positive.is_empty() {
        return 0.0;
    }
    positive.sort_by(f64::total_cmp);
    positive[((positive.len() - 1) as f64 * q).round() as usize]
}

/// xorshift64*: one OS seed per refresh instead of a syscall per draw.
struct Rng(u64);

impl Rng {
    fn next(&mut self) -> u64 {
        self.0 ^= self.0 >> 12;
        self.0 ^= self.0 << 25;
        self.0 ^= self.0 >> 27;
        self.0.wrapping_mul(0x2545_F491_4F6C_DD1D)
    }

    fn unit(&mut self) -> f64 {
        (self.next() >> 11) as f64 / (1_u64 << 53) as f64
    }

    /// Strictly inside (0, 1), safe under a double logarithm.
    fn unit_open(&mut self) -> f64 {
        ((self.next() >> 11) as f64 + 0.5) / (1_u64 << 53) as f64
    }
}
