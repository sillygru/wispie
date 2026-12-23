use std::{
    ops::Range,
    path::PathBuf,
    sync::Arc,
    time::{Duration, Instant},
};

use gpui::{
    Context, EventEmitter, FontWeight, HighlightStyle, ListAlignment, ListOffset, ListState,
    Render, Rgba, SharedString, StyledText, Task, Window, div, list, prelude::*, px, rgb,
};
use gpui_component::{
    button::{Button, ButtonVariants},
    tooltip::Tooltip,
};
use wispie_core::{
    Library, LibraryTrack, apply_offset,
    lyrics_online::{choice_path, read_choice},
    lyrics_track::{LyricLine, TrackLyrics, from_choice, read_track},
    nudge_offset, sync_offset_us, undo_offset,
};

use crate::{icons::Glyph, labels, library::local_path, settings::support_directory, view};

const FOLLOW_PAUSE: Duration = Duration::from_secs(4);
const SCROLL_EPSILON: f32 = 0.5;
const LINE_FADE: Duration = Duration::from_millis(420);
// A word sweep reads smoothly at ~60 fps; the display's 120 Hz would redraw the window twice as often.
const SWEEP_FRAME: Duration = Duration::from_millis(12);
const MAX_CLOCK_DRIFT_US: i64 = 32_000;
const CLOCK_SETTLE_US: f32 = 150_000.0;
const CLOCK_JUMP_US: i64 = 180_000;
const SWEEP_SOFTNESS: f32 = 0.32;
const TRAIL_US: i64 = 320_000;
const DEFAULT_WORD_US: i64 = 420_000;
const UNSUNG_ALPHA: f32 = 0.38;
const UPCOMING_ALPHA: f32 = 0.42;
const SUNG_ALPHA: f32 = 0.26;
const DISTANCE_FALLOFF: f32 = 0.07;
const FAR_ALPHA: f32 = 0.12;
const PLAIN_ALPHA: f32 = 0.88;
const OVERDRAW: f32 = 480.0;
const BREAK_DOTS: usize = 3;
const BREAK_DOT: &str = "\u{25CF}";
const BREAK_PULSE_HZ: f32 = 0.9;
const BREAK_PULSE_DEPTH: f32 = 0.18;
const BREAK_IDLE_ALPHA: f32 = 0.22;
const BREAK_EXIT: f32 = 0.88;
// Lines follow the scroll in a cascade, each a little after the one above it.
const STAGGER: f32 = 0.05;
const STAGGER_LINES: isize = 7;
const SPRING_OMEGA: f32 = 12.0;
const SPRING_DAMPING: f32 = 0.74;
const SPRING_SETTLE: f32 = 0.9;
/// How far one press in the timing bar shifts the lyrics, in seconds.
const NUDGE: f64 = 0.1;
/// Half the grid that offsets are kept on.
const OFFSET_ROUNDING_US: i64 = 5_000;
const TIMING_BAR_WIDTH: f32 = 300.0;
const NUDGE_BUTTON: f32 = 36.0;
/// How far the follow button moves up to clear the timing bar.
const TIMING_BAR_CLEARANCE: f32 = 72.0;

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum LyricsLayout {
    Panel,
    Stage,
}

struct Metrics {
    size: f32,
    plain_size: f32,
    break_size: f32,
    gap: f32,
    plain_gap: f32,
    edge_fade: f32,
    tail: f32,
    anchor: f32,
}

impl LyricsLayout {
    fn metrics(self) -> Metrics {
        match self {
            Self::Panel => Metrics {
                size: 21.0,
                plain_size: 15.0,
                break_size: 13.0,
                gap: 7.0,
                plain_gap: 4.0,
                edge_fade: 36.0,
                tail: 240.0,
                anchor: 0.24,
            },
            Self::Stage => Metrics {
                size: 38.0,
                plain_size: 24.0,
                break_size: 20.0,
                gap: 14.0,
                plain_gap: 6.0,
                edge_fade: 96.0,
                tail: 420.0,
                anchor: 0.30,
            },
        }
    }

    fn backdrop(self) -> u32 {
        match self {
            Self::Panel => view::color::sidebar(),
            Self::Stage => view::color::stage(),
        }
    }
}

struct LyricFrame {
    at: Instant,
    audio_us: i64,
    position_us: i64,
    playing: bool,
}

impl LyricFrame {
    /// `audio_us` is on the lyric clock, so it is behind zero before late lyrics begin.
    fn new(audio_us: i64, playing: bool, at: Instant) -> Self {
        Self {
            at,
            audio_us,
            position_us: audio_us,
            playing,
        }
    }

    fn interpolate(&mut self, previous: &Self, elapsed: Duration) {
        let elapsed_us = elapsed.as_micros() as i64;
        let predicted = previous.position_us.saturating_add(elapsed_us);
        let correction = (self.audio_us - predicted) as f32 * elapsed_us as f32 / CLOCK_SETTLE_US;

        // Audio positions can arrive in bursts from the output buffer.
        self.position_us = predicted.saturating_add(correction as i64).clamp(
            previous
                .position_us
                .max(self.audio_us.saturating_sub(MAX_CLOCK_DRIFT_US)),
            self.audio_us
                .saturating_add(MAX_CLOCK_DRIFT_US)
                .max(previous.position_us),
        );
    }
}

struct LineFade {
    outgoing: Option<usize>,
    started_at: Instant,
}

/// One scroll step, drawn as lines catching up with their new place one after another.
struct Wave {
    shift: f32,
    anchor: usize,
    started_at: Instant,
}

impl Wave {
    fn offset(&self, index: usize, now: Instant) -> f32 {
        let lag = (index as isize - self.anchor as isize + 1).clamp(0, STAGGER_LINES) as f32;
        let t = now.saturating_duration_since(self.started_at).as_secs_f32() - lag * STAGGER;
        self.shift * (1.0 - spring(t))
    }

    fn settled(&self, now: Instant) -> bool {
        now.saturating_duration_since(self.started_at).as_secs_f32()
            > STAGGER * STAGGER_LINES as f32 + SPRING_SETTLE
    }
}

// Underdamped, so a line overshoots its place by a hair before settling.
fn spring(t: f32) -> f32 {
    if t <= 0.0 {
        return 0.0;
    }
    let damped = SPRING_OMEGA * (1.0 - SPRING_DAMPING * SPRING_DAMPING).sqrt();
    let decay = (-SPRING_DAMPING * SPRING_OMEGA * t).exp();
    1.0 - decay * ((damped * t).cos() + SPRING_DAMPING * SPRING_OMEGA / damped * (damped * t).sin())
}

#[derive(Clone, Copy)]
pub struct SeekLyric(pub Duration);

pub struct LyricsPane {
    source: Option<String>,
    filename: String,
    lyrics: Option<Arc<TrackLyrics>>,
    line_text: Arc<[SharedString]>,
    active: Option<usize>,
    fade: Option<LineFade>,
    waves: Vec<Wave>,
    list: ListState,
    _load: Option<Task<()>>,
    frame: Option<LyricFrame>,
    snap_follow: bool,
    glide_next: bool,
    manual_scroll_until: Option<Instant>,
    layout: LyricsLayout,
    simulate_words: bool,
    /// Seconds the lyrics are shifted by; positive shows them later.
    offset: f64,
    /// The timing bar is open, so clicking a line times it instead of seeking.
    timing: bool,
}

impl EventEmitter<SeekLyric> for LyricsPane {}

/// A track's lyrics finished loading, so the stage can pick its layout.
pub struct LyricsLoaded;

impl EventEmitter<LyricsLoaded> for LyricsPane {}

/// The listener asked for lyrics where there are none.
pub struct FindLyrics;

impl EventEmitter<FindLyrics> for LyricsPane {}

/// The timing of the current track's lyrics was changed by hand.
pub struct LyricsTimed {
    pub filename: String,
    pub seconds: f64,
}

impl EventEmitter<LyricsTimed> for LyricsPane {}

impl LyricsPane {
    pub fn new(simulate_words: bool) -> Self {
        Self {
            source: None,
            filename: String::new(),
            lyrics: None,
            line_text: Arc::default(),
            active: None,
            fade: None,
            waves: Vec::new(),
            list: Self::list_state(0),
            _load: None,
            frame: None,
            snap_follow: true,
            glide_next: false,
            manual_scroll_until: None,
            layout: LyricsLayout::Panel,
            simulate_words,
            offset: 0.0,
            timing: false,
        }
    }

    fn list_state(count: usize) -> ListState {
        ListState::new(count, ListAlignment::Top, px(OVERDRAW)).measure_all()
    }

    pub fn invalidate(&mut self, cx: &mut Context<Self>) {
        self.source = None;
        self.lyrics = None;
        self.line_text = Arc::default();
        self.active = None;
        self.fade = None;
        self.waves.clear();
        self.frame = None;
        self.snap_follow = true;
        self.glide_next = false;
        self._load = None;
        self.manual_scroll_until = None;
        self.offset = 0.0;
        self.timing = false;
        self.list.reset(0);
        cx.notify();
    }

    /// The same pane is drawn in the sidebar or the full-screen view, one at a time.
    pub fn set_layout(&mut self, layout: LyricsLayout, cx: &mut Context<Self>) {
        if self.layout == layout {
            return;
        }
        self.layout = layout;
        // Line heights change with the type size, so every row is measured again.
        let count = self.lyrics.as_ref().map_or(0, |lyrics| lyrics.lines.len());
        self.list = Self::list_state(count);
        self.waves.clear();
        self.fade = None;
        self.snap_follow = true;
        self.manual_scroll_until = None;
        cx.notify();
    }

    /// The track has loaded and has nothing to show.
    pub fn missing(&self) -> bool {
        self.source.is_some()
            && self
                .lyrics
                .as_ref()
                .is_some_and(|lyrics| lyrics.lines.is_empty())
    }

    /// Whether the lyrics on screen follow the music.
    pub fn timed(&self) -> bool {
        self.lyrics
            .as_ref()
            .and_then(|lyrics| lyrics.lines.first())
            .is_some_and(|line| line.start_us.is_some())
    }

    pub fn timing(&self) -> bool {
        self.timing
    }

    pub fn toggle_timing(&mut self, cx: &mut Context<Self>) {
        self.timing = !self.timing && self.timed();
        cx.notify();
    }

    fn set_offset(&mut self, seconds: f64, cx: &mut Context<Self>) {
        if self.offset == seconds {
            return;
        }
        self.offset = seconds;
        self.manual_scroll_until = None;
        cx.emit(LyricsTimed {
            filename: self.filename.clone(),
            seconds,
        });
        cx.notify();
    }

    /// Shifts the lyrics so a line starting at `start_us` is the one being sung right now.
    fn time_line(&mut self, start_us: i64, cx: &mut Context<Self>) {
        let Some(frame) = &self.frame else {
            return;
        };
        let since = if frame.playing {
            frame.at.elapsed().as_micros() as i64
        } else {
            0
        };
        let playhead = undo_offset(frame.position_us, self.offset) + since;
        // Offsets are kept in hundredths. Rounding down means the line has begun, not is about to.
        let playhead = playhead - OFFSET_ROUNDING_US;
        if let Some(seconds) = sync_offset_us(playhead, Some(start_us)) {
            self.set_offset(seconds, cx);
        }
    }

    pub fn set_simulate_words(&mut self, enabled: bool, cx: &mut Context<Self>) {
        if self.simulate_words != enabled {
            self.simulate_words = enabled;
            self.invalidate(cx);
        }
    }

    pub fn sync(
        &mut self,
        track: Option<&LibraryTrack>,
        library: Option<PathBuf>,
        position: Duration,
        playing: bool,
        mut jump: bool,
        cx: &mut Context<Self>,
    ) -> Option<Duration> {
        let source = track.map(|track| track.path.as_str());
        if self.source.as_deref() != source {
            self.invalidate(cx);
            self.source = source.map(str::to_owned);
            if let Some(track) = track.cloned() {
                self.filename = track.filename.clone();
                let simulate = self.simulate_words;
                let read = cx.background_spawn(async move {
                    let lyrics = load(&track);
                    let offset = library
                        .and_then(|directory| Library::open_local(&directory).ok())
                        .and_then(|library| library.lyrics_offset(&track.filename).ok())
                        .unwrap_or_default();
                    let lyrics = if simulate {
                        lyrics.with_fallback_words()
                    } else {
                        lyrics
                    };
                    (lyrics, offset)
                });
                self._load = Some(cx.spawn(async move |entity, cx| {
                    let (lyrics, offset) = read.await;
                    let _ = entity.update(cx, |pane, cx| {
                        pane.list.reset(lyrics.lines.len());
                        pane.line_text = lyrics
                            .lines
                            .iter()
                            .map(|line| line.text.clone().into())
                            .collect();
                        pane.lyrics = Some(Arc::new(lyrics));
                        pane.offset = offset;
                        cx.emit(LyricsLoaded);
                        cx.notify();
                    });
                }));
            }
        }
        let now = Instant::now();
        let mut frame = LyricFrame::new(
            apply_offset(position.as_micros() as i64, self.offset),
            playing,
            now,
        );
        let elapsed = self
            .frame
            .as_ref()
            .map_or(Duration::ZERO, |previous| now - previous.at);
        if let Some(previous) = &self.frame {
            let audio_delta = frame.audio_us - previous.audio_us;
            jump |= !(-MAX_CLOCK_DRIFT_US..=CLOCK_JUMP_US).contains(&audio_delta);
            if playing && previous.playing && !jump && elapsed <= Duration::from_millis(100) {
                frame.interpolate(previous, elapsed);
            }
        }
        let active = self
            .lyrics
            .as_ref()
            .and_then(|lyrics| lyrics.cursor(frame.position_us))
            .map(|cursor| cursor.line);
        let line_changed = active != self.active;
        let fading = self.fade.is_some();
        let glide = std::mem::take(&mut self.glide_next);
        if jump && !glide {
            self.fade = None;
            self.waves.clear();
            self.snap_follow = true;
        } else if line_changed && !self.snap_follow {
            self.fade = Some(LineFade {
                outgoing: self.active,
                started_at: now,
            });
        } else if self
            .fade
            .as_ref()
            .is_some_and(|fade| now - fade.started_at >= LINE_FADE)
        {
            self.fade = None;
        }
        self.waves.retain(|wave| !wave.settled(now));
        let position_changed = self
            .frame
            .as_ref()
            .is_none_or(|previous| previous.position_us != frame.position_us);
        self.frame = Some(frame);
        self.active = active;

        let resumed = !self.is_manual_paused() && self.manual_scroll_until.take().is_some();
        let scrolled = self.follow_active(now);
        let waving = !self.waves.is_empty();
        // Between line changes a plain line looks the same at every playhead position.
        let sweeping = self.active_sweeps();
        if scrolled || resumed || line_changed || fading || waving || (sweeping && position_changed)
        {
            cx.notify();
        }
        if scrolled || waving || self.fade.is_some() {
            return Some(Duration::ZERO);
        }
        let lyrics = self.lyrics.as_ref()?;
        let timed = lyrics
            .lines
            .first()
            .is_some_and(|line| line.start_us.is_some());
        if !playing || !timed {
            return None;
        }
        if sweeping {
            return Some(SWEEP_FRAME);
        }
        let position_us = self.frame.as_ref().map_or(0, |frame| frame.position_us);
        let next = lyrics.lines[active.map_or(0, |line| line + 1)..]
            .iter()
            .filter_map(|line| line.start_us)
            .find(|&start| start > position_us)?;
        // A millisecond past the boundary so the cursor has already moved on.
        Some(Duration::from_micros((next - position_us) as u64 + 1_000))
    }

    /// Whether the active line changes from frame to frame: a word sweep or a break's dots.
    fn active_sweeps(&self) -> bool {
        let (Some(lyrics), Some(active)) = (&self.lyrics, self.active) else {
            return false;
        };
        lyrics.lines.get(active).is_some_and(|line| {
            !line.words.is_empty() || (line.text.trim().is_empty() && line.start_us.is_some())
        })
    }

    fn is_manual_paused(&self) -> bool {
        self.manual_scroll_until
            .is_some_and(|until| Instant::now() < until)
    }

    fn follow_active(&mut self, now: Instant) -> bool {
        if self.is_manual_paused() {
            return false;
        }
        let Some(line) = self.active else {
            return false;
        };
        let viewport = self.list.viewport_bounds();
        let max_offset = self.list.max_offset_for_scrollbar().height;
        if viewport.size.height <= px(0.0) {
            return false;
        }
        let line_bounds = self.list.bounds_for_item(line);
        if max_offset <= px(0.0) {
            if line_bounds.is_some() {
                self.snap_follow = false;
            }
            return false;
        }
        let offset = -self.list.scroll_px_offset_for_scrollbar().y;
        let line_top = if let Some(bounds) = line_bounds {
            offset + bounds.origin.y - viewport.origin.y
        } else {
            // GPUI omits bounds for rows above the viewport.
            let saved = self.list.logical_scroll_top();
            self.list.scroll_to(ListOffset {
                item_ix: line,
                offset_in_item: px(0.0),
            });
            let top = -self.list.scroll_px_offset_for_scrollbar().y;
            self.list.scroll_to(saved);
            top
        };
        let anchor = self.layout.metrics().anchor;
        let target = (line_top - viewport.size.height * anchor).clamp(px(0.0), max_offset);
        let delta = target - offset;
        let snap = std::mem::take(&mut self.snap_follow);
        if delta.abs() <= px(SCROLL_EPSILON) {
            return false;
        }
        self.list.scroll_by(delta);
        // A jump further than a screen reads better as a cut than as lines flying past.
        if !snap && delta.abs() < viewport.size.height {
            self.waves.push(Wave {
                shift: f32::from(delta),
                anchor: line,
                started_at: now,
            });
        } else {
            self.waves.clear();
        }
        true
    }
}

/// What to show for a track. A streamed track has no file, only lyrics picked for it.
fn load(track: &LibraryTrack) -> TrackLyrics {
    let choice = support_directory()
        .map(|support| choice_path(&support, &track.filename))
        .unwrap_or_default();
    match local_path(&track.path) {
        Some(path) => read_track(&path, &choice),
        None => read_choice(&choice)
            .ok()
            .flatten()
            .map(|choice| from_choice(&choice))
            .unwrap_or_default(),
    }
}

/// An offset with its sign, trimmed to hundredths.
fn offset_label(seconds: f64) -> String {
    let value = if seconds == 0.0 {
        "0".to_owned()
    } else {
        format!("{seconds:+}").replace('-', "\u{2212}")
    };
    labels::LYRICS_TIMING_SECONDS.replace("{value}", &value)
}

impl LyricsPane {
    fn nudge_button(
        &self,
        id: &'static str,
        icon: Glyph,
        tooltip: &'static str,
        step: f64,
        cx: &Context<Self>,
    ) -> impl IntoElement {
        div()
            .id(id)
            .size(px(NUDGE_BUTTON))
            .flex_none()
            .rounded_full()
            .flex()
            .items_center()
            .justify_center()
            .bg(rgb(view::color::surface()))
            .cursor_pointer()
            .hover(|button| button.bg(rgb(view::color::hover())))
            .active(|button| button.opacity(0.75))
            .child(view::glyph(icon).text_color(rgb(view::color::TEXT)))
            .tooltip(move |window, cx| Tooltip::new(tooltip).build(window, cx))
            .on_click(cx.listener(move |pane, _, _, cx| {
                pane.set_offset(nudge_offset(pane.offset, step), cx);
            }))
    }

    /// One pill: sooner, the current shift, later, then reset and done.
    fn timing_bar(&self, cx: &Context<Self>) -> impl IntoElement {
        let shifted = self.offset != 0.0;
        let caption = if !shifted {
            labels::LYRICS_TIMING_HINT
        } else if self.offset < 0.0 {
            labels::LYRICS_TIMING_SOONER
        } else {
            labels::LYRICS_TIMING_LATER
        };
        div()
            .absolute()
            .bottom_2()
            .w_full()
            .flex()
            .justify_center()
            .child(
                div()
                    .occlude()
                    .w_full()
                    .max_w(px(TIMING_BAR_WIDTH))
                    .p_1p5()
                    .rounded_full()
                    .shadow_lg()
                    .bg(rgb(view::color::raised()))
                    .flex()
                    .items_center()
                    .gap_1()
                    .child(self.nudge_button(
                        "timing-sooner",
                        Glyph::Minus,
                        labels::LYRICS_TIMING_SHOW_SOONER,
                        -NUDGE,
                        cx,
                    ))
                    .child(
                        div()
                            .flex_1()
                            .min_w_0()
                            .flex()
                            .flex_col()
                            .items_center()
                            .child(
                                div()
                                    .text_sm()
                                    .line_height(px(18.0))
                                    .font_weight(FontWeight::BOLD)
                                    .text_color(rgb(if shifted {
                                        view::color::accent_text()
                                    } else {
                                        view::color::TEXT
                                    }))
                                    .child(offset_label(self.offset)),
                            )
                            .child(
                                div()
                                    .text_size(px(view::CAPTION_SIZE))
                                    .line_height(px(14.0))
                                    .whitespace_nowrap()
                                    .text_color(rgb(view::color::MUTED))
                                    .child(caption),
                            ),
                    )
                    .child(self.nudge_button(
                        "timing-later",
                        Glyph::Add,
                        labels::LYRICS_TIMING_SHOW_LATER,
                        NUDGE,
                        cx,
                    ))
                    .when(shifted, |bar| {
                        bar.child(
                            view::icon_button(
                                "timing-reset",
                                Glyph::Refresh,
                                labels::LYRICS_TIMING_RESET,
                            )
                            .on_click(cx.listener(|pane, _, _, cx| pane.set_offset(0.0, cx))),
                        )
                    })
                    .child(
                        view::icon_button(
                            "timing-close",
                            Glyph::Check,
                            labels::LYRICS_TIMING_CLOSE,
                        )
                        .on_click(cx.listener(|pane, _, _, cx| pane.toggle_timing(cx))),
                    ),
            )
    }
}

fn lerp(from: f32, to: f32, t: f32) -> f32 {
    from + (to - from) * t.clamp(0.0, 1.0)
}

fn lerp_rgba(from: Rgba, to: Rgba, t: f32) -> Rgba {
    Rgba {
        r: lerp(from.r, to.r, t),
        g: lerp(from.g, to.g, t),
        b: lerp(from.b, to.b, t),
        a: lerp(from.a, to.a, t),
    }
}

fn text_alpha(alpha: f32) -> Rgba {
    Rgba {
        a: alpha,
        ..rgb(view::color::TEXT)
    }
}

// Lines fade with distance from the sung one; lines already sung sit lower than those ahead.
fn resting_alpha(index: usize, active: Option<usize>) -> f32 {
    let Some(active) = active else {
        return UPCOMING_ALPHA;
    };
    let distance = index.abs_diff(active).saturating_sub(1) as f32;
    let base = if index < active {
        SUNG_ALPHA
    } else {
        UPCOMING_ALPHA
    };
    (base - distance * DISTANCE_FALLOFF).max(FAR_ALPHA)
}

fn smoothstep(t: f32) -> f32 {
    let t = t.clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

fn ease_out_cubic(t: f32) -> f32 {
    1.0 - (1.0 - t.clamp(0.0, 1.0)).powi(3)
}

fn push_highlight(
    ranges: &mut Vec<(Range<usize>, HighlightStyle)>,
    range: Range<usize>,
    color: Rgba,
) {
    ranges.push((
        range,
        HighlightStyle {
            color: Some(color.into()),
            ..Default::default()
        },
    ));
}

fn build_word_highlights(
    line: &LyricLine,
    position_us: i64,
    inactive: Rgba,
    emphasis: f32,
) -> Vec<(Range<usize>, HighlightStyle)> {
    let mut ranges: Vec<(Range<usize>, HighlightStyle)> = Vec::new();
    let len = line.text.len();
    let c_text = lerp_rgba(inactive, rgb(view::color::TEXT), emphasis);
    let c_apricot = lerp_rgba(inactive, rgb(view::color::accent()), emphasis);
    let c_muted = lerp_rgba(inactive, text_alpha(UNSUNG_ALPHA), emphasis);

    for (idx, word) in line.words.iter().enumerate() {
        let start = word
            .text_range
            .start
            .min(len)
            .max(ranges.last().map_or(0, |(range, _)| range.end));
        let end = word.text_range.end.min(len);
        if start >= end || !line.text.is_char_boundary(start) || !line.text.is_char_boundary(end) {
            continue;
        }
        let next_word_start = line.words.get(idx + 1).map(|next| next.start_us);
        let word_end = word
            .end_us
            .or(next_word_start)
            .unwrap_or_else(|| word.start_us.saturating_add(DEFAULT_WORD_US))
            .max(word.start_us.saturating_add(1));

        if position_us <= word.start_us {
            push_highlight(&mut ranges, start..end, c_muted);
        } else if position_us >= word_end.saturating_add(TRAIL_US) {
            push_highlight(&mut ranges, start..end, c_text);
        } else {
            let progress = position_us.min(word_end).saturating_sub(word.start_us) as f32
                / word_end.saturating_sub(word.start_us) as f32;
            let trail = position_us.saturating_sub(word_end).max(0) as f32 / TRAIL_US as f32;
            // The front of the wipe runs ahead in accent, then cools to the sung colour.
            let sweep = progress * (1.0 + SWEEP_SOFTNESS) + trail * (1.0 + SWEEP_SOFTNESS);
            let slice = &line.text[start..end];
            let char_count = slice.chars().count() as f32;
            for (index, (offset, ch)) in slice.char_indices().enumerate() {
                let center = (index as f32 + 0.5) / char_count;
                let distance = (sweep - center) / SWEEP_SOFTNESS;
                let color = if distance < 1.0 {
                    lerp_rgba(c_muted, c_apricot, smoothstep(distance))
                } else {
                    lerp_rgba(c_apricot, c_text, smoothstep((distance - 1.0) * 0.5))
                };
                let start = start + offset;
                push_highlight(&mut ranges, start..start + ch.len_utf8(), color);
            }
        }
    }

    ranges
}

fn break_text() -> SharedString {
    [BREAK_DOT; BREAK_DOTS].join("  ").into()
}

// Dots fill one after another across the instrumental gap and breathe while waiting.
fn break_highlights(
    progress: f32,
    seconds: f32,
    inactive: Rgba,
) -> Vec<(Range<usize>, HighlightStyle)> {
    let pulse = 1.0
        - BREAK_PULSE_DEPTH
            * (0.5 + 0.5 * (seconds * BREAK_PULSE_HZ * std::f32::consts::TAU).sin());
    let exit = 1.0 - smoothstep((progress - BREAK_EXIT) / (1.0 - BREAK_EXIT));
    let lit = rgb(view::color::TEXT);
    let mut ranges = Vec::with_capacity(BREAK_DOTS);
    let mut start = 0;
    for dot in 0..BREAK_DOTS {
        let fill = smoothstep(progress * BREAK_DOTS as f32 - dot as f32);
        let color = lerp_rgba(text_alpha(BREAK_IDLE_ALPHA), lit, fill);
        let color = Rgba {
            a: color.a * pulse,
            ..color
        };
        let end = start + BREAK_DOT.len();
        push_highlight(
            &mut ranges,
            start..end,
            lerp_rgba(color, inactive, 1.0 - exit),
        );
        start = end + 2;
    }
    ranges
}

// Lines dissolve into the panel at both edges instead of being cut by them.
fn edge_fade(top: bool, layout: LyricsLayout) -> gpui::Div {
    let solid = rgb(layout.backdrop());
    let clear = Rgba { a: 0.0, ..solid };
    div()
        .absolute()
        .left_0()
        .right_0()
        .h(px(layout.metrics().edge_fade))
        .map(|fade| if top { fade.top_0() } else { fade.bottom_0() })
        .bg(gpui::linear_gradient(
            if top { 180.0 } else { 0.0 },
            gpui::linear_color_stop(solid, 0.0),
            gpui::linear_color_stop(clear, 1.0),
        ))
}

impl Render for LyricsPane {
    fn render(&mut self, _: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let lyrics = match &self.lyrics {
            Some(lyrics) if !lyrics.lines.is_empty() => lyrics.clone(),
            _ => {
                let label = match (&self.source, &self.lyrics) {
                    (None, _) => labels::PICK_TRACK,
                    (_, None) => labels::LYRICS_LOADING,
                    _ => labels::LYRICS_UNAVAILABLE,
                };
                return div()
                    .size_full()
                    .relative()
                    .child(view::panel_empty(Glyph::Lyrics, label))
                    .when(self.missing(), |pane| {
                        pane.child(
                            div()
                                .absolute()
                                .bottom_6()
                                .w_full()
                                .flex()
                                .justify_center()
                                .child(
                                    view::pill_button(
                                        "find-lyrics",
                                        Glyph::Search,
                                        labels::FIND_LYRICS_ONLINE,
                                        false,
                                    )
                                    .on_click(cx.listener(|_, _, _, cx| cx.emit(FindLyrics))),
                                ),
                        )
                    })
                    .into_any_element();
            }
        };
        let layout = self.layout;
        let metrics = layout.metrics();
        let active = self.active;
        let position_us = self.frame.as_ref().map_or(0, |frame| frame.position_us);
        let outgoing = self.fade.as_ref().and_then(|fade| fade.outgoing);
        let mix = self.fade.as_ref().map_or(1.0, |fade| {
            ease_out_cubic(fade.started_at.elapsed().as_secs_f32() / LINE_FADE.as_secs_f32())
        });
        let previous = if self.fade.is_some() {
            outgoing
        } else {
            active
        };
        let now = Instant::now();
        let waves: Arc<[(f32, usize, Instant)]> = self
            .waves
            .iter()
            .map(|wave| (wave.shift, wave.anchor, wave.started_at))
            .collect();
        let line_text = self.line_text.clone();
        let timed = lyrics
            .lines
            .first()
            .is_some_and(|line| line.start_us.is_some());
        let timing = self.timing;
        let manual_paused = timed && self.is_manual_paused();
        let entity = cx.entity().clone();
        let dots = break_text();

        div()
            .id("lyrics-pane")
            .size_full()
            .relative()
            .when(timed, |pane| {
                pane.on_scroll_wheel(cx.listener(|this, _, _, cx| {
                    this.manual_scroll_until = Some(Instant::now() + FOLLOW_PAUSE);
                    this.waves.clear();
                    cx.notify();
                }))
            })
            .child(
                list(self.list.clone(), move |index, _, _| {
                    let line = &lyrics.lines[index];
                    let inactive = if timed {
                        // The neighbours re-grade with the same ease as the lines trading focus.
                        text_alpha(lerp(
                            resting_alpha(index, previous),
                            resting_alpha(index, active),
                            mix,
                        ))
                    } else {
                        text_alpha(PLAIN_ALPHA)
                    };
                    let emphasis = if active == Some(index) {
                        mix
                    } else if outgoing == Some(index) {
                        1.0 - mix
                    } else {
                        0.0
                    };
                    let instrumental = line.text.trim().is_empty();
                    let text = if instrumental {
                        let text = StyledText::new(dots.clone());
                        match (active == Some(index), line.start_us) {
                            (true, Some(start)) => {
                                let end = lyrics.lines[index + 1..]
                                    .iter()
                                    .find_map(|line| line.start_us)
                                    .filter(|&end| end > start)
                                    .unwrap_or(start + 4_000_000);
                                let progress = (position_us - start) as f32 / (end - start) as f32;
                                let seconds = (position_us - start) as f32 / 1_000_000.0;
                                text.with_highlights(break_highlights(progress, seconds, inactive))
                            }
                            _ => text,
                        }
                    } else {
                        let text = StyledText::new(line_text[index].clone());
                        if emphasis > 0.0 && !line.words.is_empty() {
                            text.with_highlights(build_word_highlights(
                                line,
                                position_us,
                                inactive,
                                emphasis,
                            ))
                        } else {
                            text
                        }
                    };
                    let shift: f32 = waves
                        .iter()
                        .map(|&(shift, anchor, started_at)| {
                            Wave {
                                shift,
                                anchor,
                                started_at,
                            }
                            .offset(index, now)
                        })
                        .sum();

                    let start_us = line.start_us;
                    let entity = entity.clone();
                    let last = index + 1 == lyrics.lines.len();

                    div()
                        .id(index)
                        .w_full()
                        .min_w_0()
                        .py(px(if timed {
                            metrics.gap
                        } else {
                            metrics.plain_gap
                        }))
                        .when(index == 0, |row| row.pt(px(metrics.edge_fade)))
                        .when(last, |row| row.pb(px(metrics.tail)))
                        .text_size(px(if timed {
                            metrics.size
                        } else {
                            metrics.plain_size
                        }))
                        .line_height(gpui::relative(1.18))
                        .font_weight(if timed {
                            FontWeight::BOLD
                        } else {
                            FontWeight::MEDIUM
                        })
                        .when(instrumental, |row| {
                            row.text_size(px(metrics.break_size))
                                .line_height(gpui::relative(1.6))
                        })
                        .text_color(lerp_rgba(inactive, rgb(view::color::TEXT), emphasis))
                        .when_some(start_us, |row, start| {
                            row.cursor_pointer()
                                .hover(|row| row.text_color(text_alpha(0.9)))
                                .on_click(move |_, _, cx| {
                                    entity.update(cx, |pane, cx| {
                                        if pane.timing {
                                            pane.time_line(start, cx);
                                            return;
                                        }
                                        pane.manual_scroll_until = None;
                                        pane.glide_next = true;
                                        let target = undo_offset(start, pane.offset).max(0);
                                        cx.emit(SeekLyric(Duration::from_micros(target as u64)));
                                    });
                                })
                        })
                        // The offset sits on an inner box so the list still measures the row in place.
                        .child(div().relative().top(px(shift)).child(text))
                        .into_any_element()
                })
                .size_full(),
            )
            .child(edge_fade(true, layout))
            .child(edge_fade(false, layout))
            .when(manual_paused, |pane| {
                pane.child(
                    div()
                        .absolute()
                        .bottom(px(if timing { TIMING_BAR_CLEARANCE } else { 16.0 }))
                        .w_full()
                        .flex()
                        .justify_center()
                        .child(
                            // Occluding keeps the click from also landing on the line underneath.
                            div().occlude().child(
                                Button::new("follow-lyrics")
                                    .primary()
                                    .rounded_full()
                                    .px_5()
                                    .shadow_lg()
                                    .bg(rgb(view::color::accent()))
                                    .text_color(rgb(view::color::ink()))
                                    .label(labels::FOLLOW_LYRICS)
                                    .on_click(cx.listener(|pane, _, _, cx| {
                                        cx.stop_propagation();
                                        pane.manual_scroll_until = None;
                                        pane.follow_active(Instant::now());
                                        cx.notify();
                                    })),
                            ),
                        ),
                )
            })
            .when(timing, |pane| pane.child(self.timing_bar(cx)))
            .into_any_element()
    }
}
