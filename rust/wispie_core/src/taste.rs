//! Smart shuffle's taste model: play history into decayed evidence per song and
//! per artist, plus co-play, artist transitions and library newness.
//!
//! Ported from `taste_model.dart`. Events arrive as fixed-stride rows over the
//! binary channel (the way `affinity` does) and the reply is columnar, because a
//! library-sized history would otherwise pay for JSON on both sides.

use crate::affinity::decay_factor;
use crate::taste_listen::{interpret, trajectory};
use serde_json::{json, Map, Value};
use std::collections::HashMap;

const NEGATIVE_CAP: f64 = 3.0;
const CO_PLAY_TOP: usize = 20;
const ARTIST_CO_PLAY_TOP: usize = 10;
const FRESHNESS_MIN_LIBRARY_AGE_DAYS: f64 = 30.0;
const FRESHNESS_WINDOW_DAYS: f64 = 90.0;
/// Positive mass a song or artist needs before its hours mean anything.
const DAYPART_MIN_MASS: f64 = 1.5;
const DAYPART_PRIOR: f64 = 2.0;
const DAYPARTS: usize = 4;

/// filename u32 | timestamp f64 | ratio f64 | seconds f64 | session u32 | source u8
const LEGACY_STRIDE: usize = 33;
/// The legacy row, then origin u8 | entry u8 | exit u8 | start f32 | end f32 |
/// length f32 | seek forward f32 | seek back f32 | seeks u16 | pauses u16 |
/// tz offset i16 (i16::MIN when unknown) | 2 bytes padding.
const CONTEXT_STRIDE: usize = 64;
const NO_SESSION: u32 = u32::MAX;

/// Normalized artist key. Untagged songs get a per-file key so they never pool.
///
/// YouTube channel decoration is stripped: a streamed track credited to
/// `Aurora - Topic` or `AuroraVEVO` is the same artist as a local file tagged
/// `Aurora`.
pub fn artist_key(artist: &str, filename: &str) -> String {
    let stripped = strip_channel_decoration(artist);
    let lower = stripped.to_lowercase();
    if lower.is_empty() {
        format!("\u{0}{filename}")
    } else {
        lower
    }
}

fn strip_channel_decoration(raw: &str) -> String {
    const TOPIC: &[u8] = b" - topic";
    let mut value = raw.trim();

    if value.len() >= TOPIC.len()
        && value.as_bytes()[value.len() - TOPIC.len()..].eq_ignore_ascii_case(TOPIC)
    {
        value = value[..value.len() - TOPIC.len()].trim();
    }

    let trimmed = value.trim_end();
    if trimmed.len() >= 4 && trimmed.as_bytes()[trimmed.len() - 4..].eq_ignore_ascii_case(b"vevo") {
        let head = trimmed[..trimmed.len() - 4].trim_end();
        value = head.strip_suffix('-').map(str::trim_end).unwrap_or(head);
    }

    value.trim().to_string()
}

pub fn artist_keys_json(payload: &Value) -> Result<Value, String> {
    let items = payload
        .get("items")
        .and_then(Value::as_array)
        .ok_or_else(|| "taste_artist_keys needs items".to_string())?;
    let keys: Vec<String> = items
        .iter()
        .map(|item| {
            let row = item.as_array();
            let artist = row
                .and_then(|row| row.first())
                .and_then(Value::as_str)
                .unwrap_or("");
            let filename = row
                .and_then(|row| row.get(1))
                .and_then(Value::as_str)
                .unwrap_or("");
            artist_key(artist, filename)
        })
        .collect();
    Ok(json!({ "keys": keys }))
}

fn strings(payload: &Value, key: &str) -> Result<Vec<String>, String> {
    match payload.get(key) {
        Some(Value::Array(rows)) => Ok(rows
            .iter()
            .map(|row| row.as_str().unwrap_or("").to_string())
            .collect()),
        Some(_) => Err(format!("{key} must be an array")),
        None => Ok(Vec::new()),
    }
}

pub(crate) use crate::taste_listen::{Context, Event};

impl Event {
    /// One `TASTE_SQL` row. `file` and `session` index the caller's tables.
    pub(crate) fn from_row(
        row: &Value,
        file: usize,
        session: Option<usize>,
        timestamp: f64,
    ) -> Self {
        let seconds = row["duration_played"].as_f64().unwrap_or_default();
        let length = row["total_length"].as_f64().unwrap_or_default();
        Self {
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
            context: Context::from_row(row),
        }
    }
}

pub(crate) struct Inputs<'a> {
    pub now: f64,
    pub filenames: Vec<String>,
    pub artists: Vec<String>,
    pub sessions: Vec<String>,
    pub events: Vec<Event>,
    pub genres: &'a Value,
    pub added_files: Vec<String>,
    pub added_times: Vec<f64>,
    /// Minutes east of UTC assumed for rows recorded without an offset, so
    /// older history still has a time of day.
    pub fallback_offset: Option<i32>,
}

pub fn run(payload: &Value, bytes: &[u8]) -> Result<Value, String> {
    let now = payload
        .get("now")
        .and_then(Value::as_f64)
        .ok_or_else(|| "taste_snapshot needs now".to_string())?;
    let filenames = strings(payload, "filenames")?;
    let sessions = strings(payload, "sessions")?;
    let artists = strings(payload, "artists")?;
    let added_files = strings(payload, "addedFiles")?;
    let count = payload
        .get("eventCount")
        .and_then(Value::as_u64)
        .unwrap_or(0) as usize;
    let stride = match payload.get("stride").and_then(Value::as_u64) {
        None => LEGACY_STRIDE,
        Some(value) if value as usize == LEGACY_STRIDE => LEGACY_STRIDE,
        Some(value) if value as usize == CONTEXT_STRIDE => CONTEXT_STRIDE,
        Some(_) => return Err("unsupported taste event stride".to_string()),
    };
    let rows_len = count * stride;
    if rows_len > bytes.len() {
        return Err("taste event payload is shorter than eventCount".to_string());
    }
    let (rows, added) = bytes.split_at(rows_len);
    if added.len() != added_files.len() * 8 {
        return Err("taste added payload does not match addedFiles".to_string());
    }

    let mut events: Vec<Event> = Vec::with_capacity(count);
    for row in rows.chunks_exact(stride) {
        let file = u32::from_le_bytes(row[0..4].try_into().unwrap()) as usize;
        if file >= filenames.len() {
            return Err("taste event filename index is out of range".to_string());
        }
        let session = u32::from_le_bytes(row[28..32].try_into().unwrap());
        let session = if session == NO_SESSION {
            None
        } else {
            let index = session as usize;
            if index >= sessions.len() {
                return Err("taste event session index is out of range".to_string());
            }
            Some(index)
        };
        events.push(Event {
            file,
            timestamp: f64::from_le_bytes(row[4..12].try_into().unwrap()),
            ratio: f64::from_le_bytes(row[12..20].try_into().unwrap()),
            seconds: f64::from_le_bytes(row[20..28].try_into().unwrap()),
            session,
            source: row[32],
            context: if stride == CONTEXT_STRIDE {
                context_from(row)
            } else {
                Context::default()
            },
        });
    }

    Ok(build(
        Inputs {
            now,
            filenames,
            artists,
            sessions,
            events,
            genres: &payload["genresByFilename"],
            added_files,
            added_times: added
                .as_chunks::<8>()
                .0
                .iter()
                .map(|chunk| f64::from_le_bytes(*chunk))
                .collect(),
            fallback_offset: payload
                .get("tzOffset")
                .and_then(Value::as_i64)
                .filter(|offset| offset.abs() <= 1440)
                .map(|offset| offset as i32),
        },
        true,
    ))
}

fn context_from(row: &[u8]) -> Context {
    let real = |at: usize| f32::from_le_bytes(row[at..at + 4].try_into().unwrap()) as f64;
    let short = |at: usize| u16::from_le_bytes(row[at..at + 2].try_into().unwrap());
    let offset = i16::from_le_bytes(row[60..62].try_into().unwrap());
    Context {
        origin: row[33],
        entry: row[34],
        exit: row[35],
        start: real(36),
        end: real(40),
        length: real(44),
        seek_forward: real(48).max(0.0),
        seek_back: real(52).max(0.0),
        // Pauses (bytes 58..60) are stored for insights, not read as taste.
        seek_count: short(56) as u32,
        tz_offset: (offset != i16::MIN).then_some(offset as i32),
    }
}

pub(crate) fn build(inputs: Inputs<'_>, columnar: bool) -> Value {
    let Inputs {
        now,
        filenames,
        artists,
        sessions,
        mut events,
        genres,
        added_files,
        added_times,
        fallback_offset,
    } = inputs;
    events.sort_by(|a, b| {
        let left = a.session.map(|i| sessions[i].as_str()).unwrap_or("");
        let right = b.session.map(|i| sessions[i].as_str()).unwrap_or("");
        left.cmp(right)
            .then_with(|| a.timestamp.total_cmp(&b.timestamp))
    });
    let count = events.len();
    let readings = interpret(&events, fallback_offset);
    let artist_of: Vec<String> = filenames
        .iter()
        .enumerate()
        .map(|(index, filename)| {
            artist_key(
                artists.get(index).map(String::as_str).unwrap_or(""),
                filename,
            )
        })
        .collect();

    let mut songs: Vec<Acc> = (0..filenames.len()).map(|_| Acc::new()).collect();
    let mut song_credited = vec![false; filenames.len()];
    let mut artists_ledger = ArtistLedger::default();
    let mut co_raw: HashMap<usize, HashMap<usize, f64>> = HashMap::new();
    let mut artist_co_raw: HashMap<usize, HashMap<usize, f64>> = HashMap::new();
    let mut global_daypart = [0.0; DAYPARTS];
    let mut previous_live: Option<usize> = None;

    for index in 0..count {
        let event = &events[index];
        let reading = &readings[index];
        if index > 0 && events[index - 1].session != event.session {
            previous_live = None;
        }
        if !reading.live() {
            continue;
        }
        let decay = decay_at((now - event.timestamp) / 86400.0);
        let slot = artists_ledger.slot(&artist_of[event.file]);
        song_credited[event.file] = true;
        songs[event.file].add(reading.weight, event.timestamp, &decay, true);
        artists_ledger.accs[slot].add(reading.weight, event.timestamp, &decay, true);
        if reading.bonus > 0.0 {
            songs[event.file].add(reading.bonus, event.timestamp, &decay, false);
            artists_ledger.accs[slot].add(reading.bonus, event.timestamp, &decay, false);
        }
        songs[event.file].intent += reading.intent * decay.long;
        artists_ledger.accs[slot].intent += reading.intent * decay.long;
        if let Some(outcome) = reading.outcome {
            songs[event.file].outcomes.push((event.timestamp, outcome));
            artists_ledger.accs[slot]
                .outcomes
                .push((event.timestamp, outcome));
        }
        if let (Some(hour), true) = (reading.local_hour, reading.weight > 0.0) {
            let part = ((hour / 6.0) as usize).min(DAYPARTS - 1);
            let mass = reading.weight * decay.long;
            songs[event.file].daypart[part] += mass;
            artists_ledger.accs[slot].daypart[part] += mass;
            global_daypart[part] += mass;
        }

        if let Some(previous_index) = previous_live {
            let previous = &events[previous_index];
            if event.session.is_some()
                && readings[previous_index].quality >= 0.5
                && reading.quality >= 0.5
                && decay.trend > 0.0
            {
                if previous.file != event.file {
                    *co_raw
                        .entry(previous.file)
                        .or_default()
                        .entry(event.file)
                        .or_insert(0.0) += decay.trend;
                }
                let previous_artist = artists_ledger.slot(&artist_of[previous.file]);
                if previous_artist != slot {
                    *artist_co_raw
                        .entry(previous_artist)
                        .or_default()
                        .entry(slot)
                        .or_insert(0.0) += decay.trend;
                }
            }
        }
        previous_live = Some(index);
    }

    for acc in songs.iter_mut().chain(artists_ledger.accs.iter_mut()) {
        acc.settle(now);
    }
    let global_total: f64 = global_daypart.iter().sum();
    let global_share = global_daypart.map(|mass| {
        if global_total > 0.0 {
            mass / global_total
        } else {
            0.25
        }
    });

    let artist_keys = artists_ledger.names.clone();
    let mut song_order: Vec<usize> = Vec::new();
    for (index, credited) in song_credited.iter().enumerate() {
        if *credited {
            song_order.push(index);
        }
    }

    let mut genre_mass = HashMap::<&str, f64>::new();
    for &index in &song_order {
        let evidence = songs[index].long_mass();
        if evidence <= 0.0 {
            continue;
        }
        let Some(genres) = genres[&filenames[index]].as_array() else {
            continue;
        };
        let share = evidence.sqrt() / genres.len().max(1) as f64;
        for genre in genres.iter().filter_map(Value::as_str) {
            *genre_mass.entry(genre).or_default() += share;
        }
    }

    let (fresh_names, fresh_scores) = freshness_of(&added_files, &added_times, now);
    if !columnar {
        let songs = song_order
            .iter()
            .map(|&index| {
                let song = &songs[index];
                (
                    filenames[index].clone(),
                    json!({
                        "trendMass": song.trend_mass(),
                        "longMass": song.long_mass(),
                        "saturation": song.saturation,
                        "skipRate": song.skip_rate(),
                        "playCount": song.play_count,
                        "momentum": song.momentum,
                        "intentMass": song.intent,
                        "daypart": daypart_json(song.daypart_lift(&global_share)),
                    }),
                )
            })
            .collect::<Map<_, _>>();
        let artists = artists_ledger
            .names
            .iter()
            .zip(&artists_ledger.accs)
            .map(|(name, artist)| {
                (
                    name.clone(),
                    json!({
                        "trendMass": artist.trend_mass(),
                        "longMass": artist.long_mass(),
                        "momentum": artist.momentum,
                        "daypart": daypart_json(artist.daypart_lift(&global_share)),
                    }),
                )
            })
            .collect::<Map<_, _>>();
        let newness = fresh_names
            .into_iter()
            .zip(fresh_scores)
            .collect::<HashMap<_, _>>();
        return json!({
            "songs": songs,
            "artists": artists,
            "artistCoPlay": top_normalized(artist_co_raw, &artist_keys, ARTIST_CO_PLAY_TOP),
            "newness": newness,
            "genreMass": genre_mass,
        });
    }

    json!({
        "songs": {
            "filenames": song_order.iter().map(|i| json!(filenames[*i])).collect::<Vec<_>>(),
            "trendMass": song_order.iter().map(|i| json!(songs[*i].trend_mass())).collect::<Vec<_>>(),
            "longMass": song_order.iter().map(|i| json!(songs[*i].long_mass())).collect::<Vec<_>>(),
            "saturation": song_order.iter().map(|i| json!(songs[*i].saturation)).collect::<Vec<_>>(),
            "skipRate": song_order.iter().map(|i| json!(songs[*i].skip_rate())).collect::<Vec<_>>(),
            "playCount": song_order.iter().map(|i| json!(songs[*i].play_count)).collect::<Vec<_>>(),
            "momentum": song_order.iter().map(|i| json!(songs[*i].momentum)).collect::<Vec<_>>(),
            "intentMass": song_order.iter().map(|i| json!(songs[*i].intent)).collect::<Vec<_>>(),
            "daypart": song_order.iter().map(|i| daypart_json(songs[*i].daypart_lift(&global_share))).collect::<Vec<_>>(),
            "lastPlayed": song_order.iter().map(|i| if songs[*i].last_played.is_finite() {
                json!(songs[*i].last_played)
            } else {
                Value::Null
            }).collect::<Vec<_>>(),
        },
        "artists": {
            "keys": artists_ledger.names,
            "trendMass": artists_ledger.accs.iter().map(|acc| json!(acc.trend_mass())).collect::<Vec<_>>(),
            "longMass": artists_ledger.accs.iter().map(|acc| json!(acc.long_mass())).collect::<Vec<_>>(),
            "momentum": artists_ledger.accs.iter().map(|acc| json!(acc.momentum)).collect::<Vec<_>>(),
            "daypart": artists_ledger.accs.iter().map(|acc| daypart_json(acc.daypart_lift(&global_share))).collect::<Vec<_>>(),
        },
        "coPlay": top_normalized(co_raw, &filenames, CO_PLAY_TOP),
        "artistCoPlay": top_normalized(artist_co_raw, &artist_keys, ARTIST_CO_PLAY_TOP),
        "newness": { "filenames": fresh_names, "values": fresh_scores },
        "genreMass": genre_mass,
    })
}

struct Decay {
    long: f64,
    trend: f64,
    neg: f64,
    neg_trend: f64,
    sat: f64,
}

/// Positive evidence decays on the long/trend half-lives. Negative evidence
/// decays fast (10 days) so old skips stop mattering quickly.
fn decay_at(age_days: f64) -> Decay {
    let age = age_days.max(0.0);
    let neg = decay_factor(age, 10.0);
    Decay {
        long: decay_factor(age, 90.0),
        trend: if age <= 30.0 {
            decay_factor(age, 10.0)
        } else {
            0.0
        },
        neg,
        neg_trend: if age <= 30.0 { neg } else { 0.0 },
        sat: decay_factor(age, 2.0),
    }
}

#[derive(Default)]
struct ArtistLedger {
    index: HashMap<String, usize>,
    names: Vec<String>,
    accs: Vec<Acc>,
}

impl ArtistLedger {
    fn slot(&mut self, key: &str) -> usize {
        if let Some(index) = self.index.get(key) {
            return *index;
        }
        let index = self.names.len();
        self.names.push(key.to_string());
        self.accs.push(Acc::new());
        self.index.insert(key.to_string(), index);
        index
    }
}

struct Acc {
    pos_long: f64,
    neg_long: f64,
    pos_trend: f64,
    neg_trend: f64,
    saturation: f64,
    skip_w: f64,
    total_w: f64,
    play_count: i64,
    last_played: f64,
    /// Decayed strength of explicit, kept choices.
    intent: f64,
    /// (timestamp, -1..1) verdicts, in event order until `settle` sorts them.
    outcomes: Vec<(f64, f64)>,
    daypart: [f64; DAYPARTS],
    momentum: f64,
}

impl Acc {
    fn new() -> Self {
        Self {
            pos_long: 0.0,
            neg_long: 0.0,
            pos_trend: 0.0,
            neg_trend: 0.0,
            saturation: 0.0,
            skip_w: 0.0,
            total_w: 0.0,
            play_count: 0,
            last_played: f64::NEG_INFINITY,
            intent: 0.0,
            outcomes: Vec::new(),
            daypart: [0.0; DAYPARTS],
            momentum: 0.0,
        }
    }

    fn long_mass(&self) -> f64 {
        (self.pos_long - self.neg_long.min(NEGATIVE_CAP)).max(0.0)
    }

    fn trend_mass(&self) -> f64 {
        (self.pos_trend - self.neg_trend.min(NEGATIVE_CAP)).max(0.0)
    }

    fn skip_rate(&self) -> f64 {
        if self.total_w > 0.0 {
            self.skip_w / self.total_w
        } else {
            0.0
        }
    }

    /// Reweighs accumulated evidence by where the listener is with it now.
    ///
    /// Decay alone keeps a favourite that is now skipped every time riding on
    /// months of old completions, and keeps a once-skipped song that is now on
    /// repeat dragged down by its old skips. The trajectory corrects both.
    fn settle(&mut self, now: f64) {
        self.outcomes.sort_by(|a, b| a.0.total_cmp(&b.0));
        let verdicts: Vec<f64> = self.outcomes.iter().map(|(_, value)| *value).collect();
        let path = trajectory(&verdicts);
        let latest = self.outcomes.last().map(|(stamp, _)| *stamp).unwrap_or(now);
        let freshness = decay_factor(((now - latest) / 86400.0).max(0.0), 45.0);
        self.momentum = path.momentum * freshness;
        if path.samples >= 3 && path.recent < -0.25 {
            let keep = (1.0 + 0.7 * path.recent * freshness).clamp(0.3, 1.0);
            self.pos_long *= keep;
            self.pos_trend *= keep;
        }
        if path.samples >= 2 && path.recent > 0.5 {
            let keep = 1.0 - 0.6 * freshness;
            self.neg_long *= keep;
            self.neg_trend *= keep;
            self.total_w -= self.skip_w * (1.0 - keep);
            self.skip_w *= keep;
        }
        self.outcomes = Vec::new();
    }

    /// Lift per daypart against the listener's overall hours, or `None` when
    /// there is too little to tell.
    fn daypart_lift(&self, global: &[f64; DAYPARTS]) -> Option<[f64; DAYPARTS]> {
        let total: f64 = self.daypart.iter().sum();
        if total < DAYPART_MIN_MASS {
            return None;
        }
        let mut lift = [1.0; DAYPARTS];
        for part in 0..DAYPARTS {
            let share = global[part].max(0.02);
            let local = (self.daypart[part] + DAYPART_PRIOR * share) / (total + DAYPART_PRIOR);
            lift[part] = (local / share).clamp(0.5, 2.0);
        }
        Some(lift)
    }

    fn add(&mut self, weight: f64, timestamp: f64, decay: &Decay, count_play: bool) {
        let magnitude = weight.abs();
        if weight > 0.0 {
            self.pos_long += weight * decay.long;
            self.pos_trend += weight * decay.trend;
            self.saturation += decay.sat;
        } else {
            self.neg_long += magnitude * decay.neg;
            self.neg_trend += magnitude * decay.neg_trend;
        }
        if weight < 0.0 {
            self.skip_w += magnitude * decay.long;
        }
        self.total_w += magnitude * decay.long;
        if count_play {
            self.play_count += 1;
            self.last_played = self.last_played.max(timestamp);
        }
    }
}

fn daypart_json(lift: Option<[f64; DAYPARTS]>) -> Value {
    lift.map_or(Value::Null, |values| json!(values))
}

fn top_normalized(
    raw: HashMap<usize, HashMap<usize, f64>>,
    names: &[String],
    top: usize,
) -> Map<String, Value> {
    let mut out = Map::new();
    for (source, row) in raw {
        let mut entries: Vec<(usize, f64)> =
            row.into_iter().filter(|(_, value)| *value > 0.0).collect();
        if entries.is_empty() {
            continue;
        }
        entries.sort_by(|a, b| b.1.total_cmp(&a.1));
        entries.truncate(top);
        let peak = entries[0].1;
        let mut normalized = Map::new();
        for (target, value) in entries {
            normalized.insert(names[target].clone(), json!(value / peak));
        }
        out.insert(names[source].clone(), Value::Object(normalized));
    }
    out
}

pub(crate) fn freshness_from_age(age_seconds: f64) -> f64 {
    (1.0 - age_seconds / (86400.0 * FRESHNESS_WINDOW_DAYS)).clamp(0.0, 1.0)
}

/// 0..1 newness per filename, relative to the library's own age distribution.
fn freshness_of<'a>(files: &'a [String], added: &[f64], now: f64) -> (Vec<&'a String>, Vec<f64>) {
    let mut ages: Vec<f64> = added
        .iter()
        .filter(|value| value.is_finite() && **value > 0.0)
        .map(|value| ((now - value) / 86400.0).clamp(0.0, 36500.0))
        .collect();
    if files.len() < 2 || ages.len() < 2 {
        return (Vec::new(), Vec::new());
    }
    ages.sort_by(f64::total_cmp);

    let median = ages[ages.len() / 2];
    if median < FRESHNESS_MIN_LIBRARY_AGE_DAYS {
        return (Vec::new(), Vec::new());
    }
    let window = if median < FRESHNESS_WINDOW_DAYS {
        median
    } else {
        FRESHNESS_WINDOW_DAYS
    };

    let mut names: Vec<&String> = Vec::new();
    let mut scores: Vec<f64> = Vec::new();
    for (index, added) in added.iter().enumerate() {
        if !added.is_finite() || *added <= 0.0 {
            continue;
        }
        let age = (now - added) / 86400.0;
        let fresh = (1.0 - age / window).clamp(0.0, 1.0);
        if fresh > 0.0 {
            names.push(&files[index]);
            scores.push(fresh);
        }
    }
    (names, scores)
}
