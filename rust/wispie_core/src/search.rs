//! Search ranking and typo-tolerant matching, ported from `search_ranking.dart`
//! and `SearchService._fuzzyFieldCost`. Both run on every keystroke.

use crate::emitter::{Emit, Emitter};
use crate::model::{
    FuzzyField, FuzzyMatch, FuzzyRequest, FuzzySong, PrepareRequest, RankRequest, RankResult,
};
use serde_json::json;
use std::cmp::Ordering;
use std::collections::HashSet;
use std::sync::{OnceLock, RwLock};

mod fuzzy_index;
mod library_index;

pub use library_index::{LibrarySearchHit, LibrarySearchIndex, SearchFilter};

const FUZZY_LIMIT: usize = 30;

pub fn rank(request: RankRequest, emitter: &Emitter) -> Result<(), String> {
    let query = request.query.to_lowercase();
    let query = query.trim();
    if query.is_empty() {
        let order: Vec<usize> = (0..request.results.len()).collect();
        emitter.emit(Emit::Json(json!({ "order": order })));
        return Ok(());
    }

    let tokens: Vec<&str> = query.split_whitespace().collect();

    // Keys are computed once per result instead of once per comparison.
    let mut keyed: Vec<RankKey> = Vec::with_capacity(request.results.len());
    for (index, result) in request.results.iter().enumerate() {
        let text = matched_text(result);
        keyed.push(RankKey {
            index,
            priority: priority_of(result),
            score: word_match_score(&text, &tokens),
            taste: result.taste,
            position: match_position(&text, query),
        });
    }

    keyed.sort_by(|a, b| {
        a.priority
            .cmp(&b.priority)
            .then_with(|| a.score.cmp(&b.score))
            .then_with(|| b.taste.partial_cmp(&a.taste).unwrap_or(Ordering::Equal))
            .then_with(|| a.position.cmp(&b.position))
            .then_with(|| {
                let left = request.results[a.index].title.to_lowercase();
                let right = request.results[b.index].title.to_lowercase();
                left.cmp(&right)
            })
            // Dart's sort is unstable, so exact ties had no defined order.
            .then_with(|| a.index.cmp(&b.index))
    });

    let order: Vec<usize> = keyed.iter().map(|key| key.index).collect();
    emitter.emit(Emit::Json(json!({ "order": order })));
    Ok(())
}

struct RankKey {
    index: usize,
    priority: u8,
    score: u8,
    taste: f64,
    position: usize,
}

/// 0 for a title hit, then artist, album and lyrics.
fn priority_of(result: &RankResult) -> u8 {
    if result.matched_title {
        0
    } else if result.matched_artist {
        1
    } else if result.matched_album {
        2
    } else if result.lyrics_line.is_some() {
        3
    } else {
        4
    }
}

fn matched_text(result: &RankResult) -> String {
    let text = match &result.lyrics_line {
        Some(line) => line.as_str(),
        None if result.matched_title => result.title.as_str(),
        None if result.matched_artist => result.artist.as_str(),
        None if result.matched_album => result.album.as_str(),
        None => "",
    };
    text.to_lowercase()
}

/// 0 for a whole word, 1 for a word prefix, 2 otherwise.
fn word_match_score(text: &str, tokens: &[&str]) -> u8 {
    if text.is_empty() {
        return 2;
    }
    let mut score = 0;
    for token in tokens {
        let mut best = 2;
        for word in words(text) {
            if word == *token {
                best = 0;
                break;
            }
            if word.starts_with(token) {
                best = 1;
            }
        }
        if best == 2 {
            return best;
        }
        score = score.max(best);
    }
    score
}

fn match_position(text: &str, query: &str) -> usize {
    if text.is_empty() {
        return 999_999;
    }
    text.find(query).unwrap_or(999_999)
}

static PREPARED: OnceLock<RwLock<Option<Prepared>>> = OnceLock::new();

struct Prepared {
    generation: u64,
    songs: Vec<FuzzySong>,
    index: fuzzy_index::FuzzyIndex,
}

fn prepared_slot() -> &'static RwLock<Option<Prepared>> {
    PREPARED.get_or_init(|| RwLock::new(None))
}

/// Stages the whole library once, so a keystroke only crosses with its tokens.
pub fn prepare(request: PrepareRequest, emitter: &Emitter) -> Result<(), String> {
    let count = request.songs.len();
    let index = fuzzy_index::FuzzyIndex::new(request.songs.iter().map(|song| {
        [
            song.title().to_lowercase(),
            song.artist().to_lowercase(),
            song.album().to_lowercase(),
        ]
    }));
    let mut slot = prepared_slot()
        .write()
        .map_err(|_| "search cache poisoned".to_string())?;
    *slot = Some(Prepared {
        generation: request.generation,
        songs: request.songs,
        index,
    });
    emitter.emit(Emit::Json(json!({ "count": count })));
    Ok(())
}

pub fn fuzzy(request: FuzzyRequest, emitter: &Emitter) -> Result<(), String> {
    let guard = prepared_slot()
        .read()
        .map_err(|_| "search cache poisoned".to_string())?;
    let prepared = guard
        .as_ref()
        .ok_or_else(|| "search corpus not prepared".to_string())?;
    // The caller re-stages and retries when another isolate replaced the corpus.
    if prepared.generation != request.generation {
        return Err("stale search corpus".to_string());
    }

    let songs = &prepared.songs;
    let excluded: HashSet<_> = request.exclude.iter().map(String::as_str).collect();
    let fields = [request.titles, request.artists, request.albums];
    let mut scored: Vec<_> = prepared
        .index
        .query(request.tokens.iter().map(String::as_str))
        .matches(fields, |index| !excluded.contains(songs[index].filename()))
        .map(|(index, field, cost)| Scored {
            cost,
            field,
            taste: songs[index].taste(),
            index,
        })
        .collect();

    scored.sort_by(|a, b| {
        a.cost
            .cmp(&b.cost)
            .then_with(|| b.taste.partial_cmp(&a.taste).unwrap_or(Ordering::Equal))
            .then_with(|| {
                let left = songs[a.index].title().to_lowercase();
                let right = songs[b.index].title().to_lowercase();
                left.cmp(&right)
            })
            .then_with(|| a.index.cmp(&b.index))
    });

    let matches: Vec<FuzzyMatch> = scored
        .into_iter()
        .take(FUZZY_LIMIT)
        .map(|hit| FuzzyMatch {
            index: hit.index,
            field: hit.field,
        })
        .collect();
    emitter.emit(Emit::Json(json!({ "matches": matches })));
    Ok(())
}

struct Scored {
    cost: usize,
    field: FuzzyField,
    taste: f64,
    index: usize,
}

fn words(text: &str) -> impl Iterator<Item = &str> {
    text.split(|ch: char| !ch.is_alphanumeric())
        .filter(|word| !word.is_empty())
}
