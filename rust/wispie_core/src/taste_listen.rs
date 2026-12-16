//! Reads raw play events as listening episodes.
//!
//! A `playevent` row is one stretch of one song. What it says about taste
//! depends on its neighbours: a two second play between two halves of the
//! same song was a mis-tap, a song closed with the app was not skipped, and a
//! song finished in tomorrow's session after being paused today was heard in
//! full. This pass turns rows into signed evidence before any decay or
//! aggregation happens in `taste.rs`.

use std::collections::HashMap;

use serde_json::Value;

pub(crate) const FULL_LISTEN_RATIO: f64 = 0.85;
const SHORT_LISTEN_SECONDS: f64 = 3.0;
const LONG_LISTEN_SECONDS: f64 = 240.0;
const BURST_WINDOW_SECONDS: f64 = 90.0;
const FORGIVENESS_FACTOR: f64 = 0.3;
pub(crate) const REPLAY_BONUS: f64 = 0.5;
const REWIND_BONUS: f64 = 0.25;
/// Longest stretch that can still be a mis-tap or a pass-through.
const ACCIDENT_SECONDS: f64 = 12.0;
/// A tap that was replaced this fast was the wrong row, not a verdict.
const MISTAP_SECONDS: f64 = 4.0;
/// Most idle time between neighbours that still reads as one gesture.
const BOUNCE_GAP_SECONDS: f64 = 25.0;
/// A song picked back up within this long is the same listen.
const RESUME_WINDOW_SECONDS: f64 = 12.0 * 3600.0;
/// Playhead slack when matching where a fragment stopped and the next began.
const POSITION_SLACK_SECONDS: f64 = 25.0;
const RESTORED_SKIP_SECONDS: f64 = 15.0;

pub mod origin {
    pub const UNKNOWN: u8 = 0;
    pub const LIBRARY: u8 = 1;
    pub const SEARCH: u8 = 2;
    pub const ALBUM: u8 = 3;
    pub const ARTIST: u8 = 4;
    pub const PLAYLIST: u8 = 5;
    pub const FOLDER: u8 = 6;
    pub const HOME: u8 = 7;
    pub const HISTORY: u8 = 8;
    pub const QUEUE: u8 = 9;
    pub const PLAY_NEXT: u8 = 10;
    pub const ADD_TO_QUEUE: u8 = 11;
    pub const ONLINE: u8 = 12;
    pub const OPEN_WITH: u8 = 13;
    pub const GENRE: u8 = 14;
    pub const MIX: u8 = 15;

    pub fn code(value: &str) -> u8 {
        match value {
            "library" => LIBRARY,
            "search" => SEARCH,
            "album" => ALBUM,
            "artist" => ARTIST,
            "playlist" => PLAYLIST,
            "folder" => FOLDER,
            "home" => HOME,
            "history" => HISTORY,
            "queue" => QUEUE,
            "play_next" => PLAY_NEXT,
            "add_to_queue" => ADD_TO_QUEUE,
            "online" => ONLINE,
            "open_with" => OPEN_WITH,
            "genre" => GENRE,
            "mix" => MIX,
            _ => UNKNOWN,
        }
    }
}

pub mod entry {
    pub const UNKNOWN: u8 = 0;
    /// Picked from a list.
    pub const TAP: u8 = 1;
    /// The previous song ended and this one followed.
    pub const AUTO: u8 = 2;
    /// Reached by pressing next.
    pub const NEXT: u8 = 3;
    /// Reached by pressing previous.
    pub const PREVIOUS: u8 = 4;
    /// Tapped inside the queue.
    pub const JUMP: u8 = 5;
    /// Picked back up from the last app session.
    pub const RESTORE: u8 = 6;
    /// Looped onto itself.
    pub const REPEAT: u8 = 7;

    pub fn code(value: &str) -> u8 {
        match value {
            "tap" => TAP,
            "auto" => AUTO,
            "next" => NEXT,
            "previous" => PREVIOUS,
            "jump" => JUMP,
            "restore" => RESTORE,
            "repeat" => REPEAT,
            _ => UNKNOWN,
        }
    }
}

pub mod exit {
    /// Still open, or the app went away before the listen ended.
    pub const UNKNOWN: u8 = 0;
    pub const COMPLETE: u8 = 1;
    pub const NEXT: u8 = 2;
    pub const PREVIOUS: u8 = 3;
    pub const JUMP: u8 = 4;
    /// Another song was started from outside the queue.
    pub const REPLACE: u8 = 5;
    /// Playback stopped: queue cleared, or the listener paused and left.
    pub const STOP: u8 = 6;

    pub fn code(value: &str) -> u8 {
        match value {
            "complete" => COMPLETE,
            "next" => NEXT,
            "previous" => PREVIOUS,
            "jump" => JUMP,
            "replace" => REPLACE,
            "stop" => STOP,
            _ => UNKNOWN,
        }
    }
}

/// Listen context recorded since stats v9. All zero/NaN on older rows.
#[derive(Clone, Copy)]
pub(crate) struct Context {
    pub origin: u8,
    pub entry: u8,
    pub exit: u8,
    pub start: f64,
    pub end: f64,
    pub length: f64,
    pub seek_forward: f64,
    pub seek_back: f64,
    pub seek_count: u32,
    /// Minutes east of UTC, when known.
    pub tz_offset: Option<i32>,
}

impl Default for Context {
    fn default() -> Self {
        Self {
            origin: 0,
            entry: 0,
            exit: 0,
            start: f64::NAN,
            end: f64::NAN,
            length: f64::NAN,
            seek_forward: 0.0,
            seek_back: 0.0,
            seek_count: 0,
            tz_offset: None,
        }
    }
}

impl Context {
    pub fn from_row(row: &Value) -> Self {
        let text = |key: &str| row[key].as_str().unwrap_or("");
        let real = |key: &str| row[key].as_f64().unwrap_or(f64::NAN);
        Self {
            origin: origin::code(text("origin")),
            entry: entry::code(text("entry")),
            exit: exit::code(text("exit")),
            start: real("start_position"),
            end: real("end_position"),
            length: real("track_length"),
            seek_forward: row["seek_forward"].as_f64().unwrap_or(0.0),
            seek_back: row["seek_back"].as_f64().unwrap_or(0.0),
            seek_count: row["seek_count"].as_u64().unwrap_or(0) as u32,
            tz_offset: row["tz_offset"].as_i64().map(|value| value as i32),
        }
    }

    /// Whether the row was written by a build that records listen context.
    pub fn known(&self) -> bool {
        self.entry != entry::UNKNOWN
    }

    fn explicit(&self) -> bool {
        matches!(
            self.entry,
            entry::TAP | entry::JUMP | entry::PREVIOUS | entry::REPEAT
        ) || queued(self.origin)
    }
}

fn queued(origin: u8) -> bool {
    matches!(origin, origin::PLAY_NEXT | origin::ADD_TO_QUEUE)
}

pub(crate) struct Event {
    pub file: usize,
    pub timestamp: f64,
    pub ratio: f64,
    pub seconds: f64,
    pub session: Option<usize>,
    pub source: u8,
    pub context: Context,
}

/// What one event contributes once its neighbours have been read.
#[derive(Clone, Copy, Default)]
pub(crate) struct Reading {
    /// Signed evidence before decay.
    pub weight: f64,
    /// Counts toward play count and last played.
    pub counted: bool,
    /// Was a second full listen in one session, or a rewind.
    pub bonus: f64,
    /// Strength of an explicit, kept choice.
    pub intent: f64,
    /// -1..1 verdict for the trajectory model, `None` when it says nothing.
    pub outcome: Option<f64>,
    /// Quality used to gate co-play pairs.
    pub quality: f64,
    /// Local hour of day the listen happened in, when the offset is known.
    pub local_hour: Option<f64>,
}

impl Reading {
    pub fn live(&self) -> bool {
        self.counted
    }
}

/// Reads every event. `events` must be sorted by session, then timestamp.
/// `fallback_offset` stands in for rows recorded before the time zone was.
pub(crate) fn interpret(events: &[Event], fallback_offset: Option<i32>) -> Vec<Reading> {
    let count = events.len();
    let mut chron: Vec<usize> = (0..count).collect();
    chron.sort_by(|&a, &b| {
        events[a]
            .timestamp
            .total_cmp(&events[b].timestamp)
            .then(a.cmp(&b))
    });

    let mut coverage: Vec<f64> = events.iter().map(own_coverage).collect();
    let mut heard: Vec<f64> = events.iter().map(|event| event.seconds.max(0.0)).collect();
    let mut absorbed = vec![false; count];
    let mut stitched = vec![false; count];
    let mut accidental = vec![false; count];
    let mut forgiven_exit = vec![false; count];
    let mut inherited_intent = vec![0.0f64; count];

    // Mis-taps and pass-throughs: A, a short B, then A again.
    for window in chron.windows(3) {
        let (a, b, c) = (window[0], window[1], window[2]);
        let (ea, eb, ec) = (&events[a], &events[b], &events[c]);
        if ea.file != ec.file || eb.file == ea.file || eb.seconds >= ACCIDENT_SECONDS {
            continue;
        }
        if gap(ea, eb) > BOUNCE_GAP_SECONDS || gap(eb, ec) > BOUNCE_GAP_SECONDS {
            continue;
        }
        accidental[b] = true;
        forgiven_exit[a] = true;
    }

    // A tap replaced by another tap within seconds picked the wrong row.
    for pair in chron.windows(2) {
        let (b, c) = (pair[0], pair[1]);
        let eb = &events[b];
        if eb.context.known()
            && eb.seconds < MISTAP_SECONDS
            && matches!(eb.context.exit, exit::REPLACE | exit::JUMP)
            && gap(eb, &events[c]) <= BOUNCE_GAP_SECONDS
        {
            accidental[b] = true;
        }
    }

    // Fragments of one listen: paused today and finished tomorrow, or left by
    // a mis-tap and returned to.
    let mut open: HashMap<usize, usize> = HashMap::new();
    for &j in &chron {
        if accidental[j] {
            continue;
        }
        let ej = &events[j];
        if let Some(&i) = open.get(&ej.file) {
            let ei = &events[i];
            let elapsed = start_of(ej) - ei.timestamp;
            if !absorbed[i] && (-5.0..=RESUME_WINDOW_SECONDS).contains(&elapsed) {
                if let Some(continued) = continuation(ei, ej, forgiven_exit[i]) {
                    let length = length_of(ej).max(length_of(ei));
                    if continued {
                        stitched[j] = true;
                        heard[j] += heard[i];
                        coverage[j] = if length > 0.0 {
                            (heard[j] / length).min(1.0)
                        } else {
                            (coverage[i] + coverage[j]).min(1.0)
                        };
                    } else {
                        heard[j] = heard[j].max(heard[i]);
                        coverage[j] = coverage[i].max(coverage[j]);
                    }
                    absorbed[i] = true;
                    inherited_intent[j] = inherited_intent[j]
                        .max(inherited_intent[i])
                        .max(explicit_strength(&ei.context));
                }
            }
        }
        if coverage[j] < FULL_LISTEN_RATIO {
            open.insert(ej.file, j);
        } else {
            open.remove(&ej.file);
        }
    }

    let mut quality = vec![0.0; count];
    for index in 0..count {
        quality[index] = base_quality(coverage[index]);
        if heard[index] >= LONG_LISTEN_SECONDS {
            quality[index] = quality[index].max(0.6);
        }
    }
    let burst = burst_flags(events, &quality, &accidental);
    let forgiven = forgiveness_flags(events, &chron, &quality, &coverage);
    let replay = replay_flags(events, &coverage, &absorbed, &accidental);

    let mut readings = vec![Reading::default(); count];
    for index in 0..count {
        let event = &events[index];
        let reading = &mut readings[index];
        reading.local_hour = event
            .context
            .tz_offset
            .or(fallback_offset)
            .map(|offset| local_hour(start_of(event) + event.seconds / 2.0, offset));
        if accidental[index] || absorbed[index] {
            continue;
        }
        reading.counted = true;
        let q = quality[index];
        reading.quality = q;
        if replay[index] {
            reading.bonus += REPLAY_BONUS;
        }

        if !event.context.known() {
            reading.weight = legacy_weight(event, q, burst[index], forgiven[index]);
            reading.outcome = outcome_of(reading.weight, q);
            continue;
        }

        let context = &event.context;
        let mut q = q;
        let length = length_of(event);
        // Jumping ahead through most of it, or scrubbing around, is sampling.
        // Seeking back to where a stitched listen left off is not skimming.
        let skimmed = !stitched[index]
            && length > 0.0
            && (context.seek_forward > 0.3 * length
                || (context.seek_count >= 4 && context.seek_forward > 0.15 * length));
        if q > 0.0 && skimmed {
            q = q.min(0.5);
        }
        if q > 0.0 {
            reading.weight = q * positive_intent(event);
            if context.seek_back >= 5.0 && q >= 0.5 {
                reading.bonus += REWIND_BONUS;
            }
            let intent = explicit_strength(context).max(inherited_intent[index]);
            if intent > 0.0 {
                reading.intent = intent * q;
            }
        } else if q < 0.0 {
            let mut magnitude = if forgiven_exit[index] {
                0.0
            } else {
                exit_magnitude(context.exit, coverage[index])
            };
            magnitude *= negative_intent(event);
            if event.seconds < SHORT_LISTEN_SECONDS {
                magnitude *= 0.3;
            }
            if burst[index] {
                magnitude *= 0.15;
            }
            if forgiven[index] {
                magnitude *= FORGIVENESS_FACTOR;
            }
            reading.weight = q * magnitude;
        }
        reading.outcome = outcome_of(reading.weight, q);
    }
    readings
}

/// Whether `j` picks up `i` (true: continues it, false: starts it over), or
/// `None` when it is a separate listen.
fn continuation(i: &Event, j: &Event, bounced: bool) -> Option<bool> {
    let (ci, cj) = (&i.context, &j.context);
    if ci.exit == exit::COMPLETE {
        return None;
    }
    let resumed_mid = cj.start.is_finite() && cj.start > 3.0;
    let lined_up = !ci.end.is_finite()
        || !cj.start.is_finite()
        || (cj.start - ci.end).abs() <= POSITION_SLACK_SECONDS;
    let sought_back_in = cj.seek_forward >= 10.0;
    if resumed_mid && lined_up {
        return Some(true);
    }
    let returning = bounced || matches!(cj.entry, entry::PREVIOUS | entry::RESTORE);
    if !returning {
        return None;
    }
    if sought_back_in {
        return Some(true);
    }
    Some(false)
}

/// Fraction of the song this one row covers. A row that began mid-song with no
/// earlier fragment is measured against what was left.
fn own_coverage(event: &Event) -> f64 {
    let ratio = event.ratio.clamp(0.0, 1.0);
    let context = &event.context;
    if !context.known() {
        return ratio;
    }
    let length = length_of(event);
    if length <= 0.0 {
        return ratio;
    }
    let start = if context.start.is_finite() {
        context.start
    } else {
        0.0
    };
    let left = length - start;
    if start > 3.0 && left > 20.0 {
        (event.seconds / left).clamp(0.0, 1.0)
    } else {
        (event.seconds / length).clamp(0.0, 1.0)
    }
}

fn length_of(event: &Event) -> f64 {
    let length = event.context.length;
    if length.is_finite() && length > 0.0 {
        length
    } else if event.ratio > 0.0 {
        event.seconds / event.ratio
    } else {
        0.0
    }
}

/// Events carry their end time; this estimates when listening began.
fn start_of(event: &Event) -> f64 {
    event.timestamp - event.seconds.max(0.0)
}

fn gap(earlier: &Event, later: &Event) -> f64 {
    start_of(later) - earlier.timestamp
}

fn local_hour(timestamp: f64, offset_minutes: i32) -> f64 {
    let local = timestamp + offset_minutes as f64 * 60.0;
    local.rem_euclid(86_400.0) / 3600.0
}

/// Base evidence of one play from how much of it was heard.
pub(crate) fn base_quality(ratio: f64) -> f64 {
    if ratio >= FULL_LISTEN_RATIO {
        return 1.0;
    }
    if ratio >= 0.5 {
        return 0.5 + 0.5 * (ratio - 0.5) / 0.35;
    }
    if ratio >= 0.25 {
        return 0.5 * (ratio - 0.25) / 0.25;
    }
    -1.0
}

fn outcome_of(weight: f64, quality: f64) -> Option<f64> {
    if weight > 0.0 {
        Some(quality.clamp(0.0, 1.0))
    } else if weight < 0.0 {
        Some((weight).clamp(-1.0, -0.2))
    } else {
        None
    }
}

/// Weight of a row recorded before listen context existed.
fn legacy_weight(event: &Event, q: f64, burst: bool, forgiven: bool) -> f64 {
    if q > 0.0 {
        return q * match event.source {
            3 => 1.4,
            1 => 1.3,
            2 => 0.8,
            _ => 1.0,
        };
    }
    if q < 0.0 {
        let mut multiplier = match event.source {
            2 => 1.0,
            3 => 0.5,
            1 => 0.3,
            _ => 0.6,
        };
        if event.seconds < SHORT_LISTEN_SECONDS {
            multiplier *= 0.1;
        }
        if burst {
            multiplier *= 0.15;
        }
        if forgiven {
            multiplier *= FORGIVENESS_FACTOR;
        }
        return q * multiplier;
    }
    0.0
}

/// How much choosing this song on purpose says, before how it went.
fn explicit_strength(context: &Context) -> f64 {
    if !context.explicit() {
        return 0.0;
    }
    if context.origin == origin::SEARCH {
        1.5
    } else if queued(context.origin) {
        1.3
    } else if context.entry == entry::PREVIOUS || context.entry == entry::REPEAT {
        1.2
    } else {
        1.0
    }
}

fn positive_intent(event: &Event) -> f64 {
    let context = &event.context;
    if context.origin == origin::SEARCH && context.entry == entry::TAP {
        return 1.6;
    }
    if queued(context.origin) {
        return 1.45;
    }
    match context.entry {
        entry::TAP => 1.35,
        entry::PREVIOUS => 1.3,
        entry::JUMP => 1.25,
        entry::REPEAT => 1.2,
        entry::RESTORE => 1.0,
        _ => match event.source {
            2 => 0.8,
            4 => 0.9,
            _ => 1.0,
        },
    }
}

/// How much an early exit says against the song.
fn exit_magnitude(exit_code: u8, coverage: f64) -> f64 {
    match exit_code {
        exit::NEXT => {
            if coverage < 0.15 {
                1.0
            } else {
                0.7
            }
        }
        exit::JUMP => 0.5,
        exit::REPLACE => 0.35,
        // Going back is about the previous song, and stopping is about the
        // listener's day: neither is a verdict on this one.
        _ => 0.0,
    }
}

fn negative_intent(event: &Event) -> f64 {
    let context = &event.context;
    if context.entry == entry::RESTORE && event.seconds < RESTORED_SKIP_SECONDS {
        return 0.2;
    }
    if queued(context.origin) {
        return 0.5;
    }
    match context.entry {
        entry::TAP => {
            if context.origin == origin::SEARCH {
                0.4
            } else {
                0.3
            }
        }
        entry::JUMP => 0.4,
        entry::PREVIOUS => 0.3,
        entry::REPEAT => 0.5,
        entry::RESTORE => 0.4,
        entry::NEXT => 0.8,
        _ => match event.source {
            2 => 1.0,
            4 => 0.7,
            _ => 0.85,
        },
    }
}

/// Skips that are one of at least three within 90 s in the same session.
/// Events are sorted by session then time, so a two-pointer window suffices.
fn burst_flags(events: &[Event], quality: &[f64], accidental: &[bool]) -> Vec<bool> {
    let mut burst = vec![false; events.len()];
    let mut group_start = 0;
    while group_start < events.len() {
        let mut group_end = group_start + 1;
        while group_end < events.len() && events[group_end].session == events[group_start].session {
            group_end += 1;
        }
        if events[group_start].session.is_some() {
            let skips: Vec<usize> = (group_start..group_end)
                .filter(|index| quality[*index] < 0.0 && !accidental[*index])
                .collect();
            let mut low = 0usize;
            let mut high: isize = -1;
            for index in 0..skips.len() {
                let stamp = events[skips[index]].timestamp;
                while high + 1 < skips.len() as isize
                    && events[skips[(high + 1) as usize]].timestamp <= stamp + BURST_WINDOW_SECONDS
                {
                    high += 1;
                }
                while low < skips.len()
                    && events[skips[low]].timestamp < stamp - BURST_WINDOW_SECONDS
                {
                    low += 1;
                }
                if high - low as isize >= 2 {
                    burst[skips[index]] = true;
                }
            }
        }
        group_start = group_end;
    }
    burst
}

/// A skip is forgiven if the same song was fully heard at some later time.
fn forgiveness_flags(
    events: &[Event],
    chron: &[usize],
    quality: &[f64],
    coverage: &[f64],
) -> Vec<bool> {
    let mut forgiven = vec![false; events.len()];
    let mut completed_later: std::collections::HashSet<usize> = Default::default();
    for &index in chron.iter().rev() {
        let file = events[index].file;
        if quality[index] < 0.0 && completed_later.contains(&file) {
            forgiven[index] = true;
        }
        if coverage[index] >= FULL_LISTEN_RATIO {
            completed_later.insert(file);
        }
    }
    forgiven
}

/// Marks the second full listen of a song within one session.
fn replay_flags(
    events: &[Event],
    coverage: &[f64],
    absorbed: &[bool],
    accidental: &[bool],
) -> Vec<bool> {
    let mut replay = vec![false; events.len()];
    let mut completions: HashMap<(usize, usize), i32> = HashMap::new();
    for (index, event) in events.iter().enumerate() {
        let Some(session) = event.session else {
            continue;
        };
        if coverage[index] < FULL_LISTEN_RATIO || absorbed[index] || accidental[index] {
            continue;
        }
        let count = completions.entry((session, event.file)).or_insert(0);
        *count += 1;
        if *count == 2 {
            replay[index] = true;
        }
    }
    replay
}

/// Fast and slow running verdicts over one song's outcomes, oldest first.
///
/// `recent` is where the listener is now with the song; `momentum` is how far
/// that has moved from their long-run view, so a song they used to skip and
/// now finish reads positive and a worn-out favourite reads negative.
pub(crate) struct Trajectory {
    pub recent: f64,
    pub momentum: f64,
    pub samples: usize,
}

pub(crate) fn trajectory(outcomes: &[f64]) -> Trajectory {
    let Some(&first) = outcomes.first() else {
        return Trajectory {
            recent: 0.0,
            momentum: 0.0,
            samples: 0,
        };
    };
    let (mut fast, mut slow) = (first, first);
    for &outcome in &outcomes[1..] {
        fast += 0.5 * (outcome - fast);
        slow += 0.15 * (outcome - slow);
    }
    let confidence = ((outcomes.len() as f64 - 1.0) / 3.0).clamp(0.0, 1.0);
    Trajectory {
        recent: fast,
        momentum: ((fast - slow) * confidence).clamp(-1.0, 1.0),
        samples: outcomes.len(),
    }
}
