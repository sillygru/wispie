use std::{
    ops::Range,
    sync::Arc,
    time::{Duration, Instant},
};

use gpui::{
    Context, EventEmitter, FontWeight, HighlightStyle, ListAlignment, ListOffset, ListState,
    Render, Rgba, SharedString, StyledText, Task, Window, div, list, prelude::*, px, rgb,
};
use gpui_component::button::{Button, ButtonVariants};
use wispie_core::lyrics_track::{LyricLine, TrackLyrics, read_sidecar};

use crate::{icons::Glyph, labels, library::local_path, view};

const FOLLOW_PAUSE: Duration = Duration::from_secs(4);
const ACTIVE_LINE_ANCHOR: f32 = 0.30;
const SCROLL_RATE: f32 = 12.0;
const SCROLL_EPSILON: f32 = 0.5;
const LINE_FADE: Duration = Duration::from_millis(260);
const MAX_CLOCK_DRIFT_US: i64 = 32_000;
const CLOCK_SETTLE_US: f32 = 150_000.0;
const CLOCK_JUMP_US: i64 = 180_000;
const SWEEP_SOFTNESS: f32 = 0.28;
const TRAIL_US: i64 = 240_000;
const DEFAULT_WORD_US: i64 = 420_000;
const LYRIC_SIZE: f32 = 36.0;
const PLAIN_LYRIC_SIZE: f32 = 24.0;
const BREAK_SIZE: f32 = 22.0;
const LINE_GAP: f32 = 14.0;
const PLAIN_LINE_GAP: f32 = 6.0;
const UNSUNG_ALPHA: f32 = 0.38;
const UPCOMING_ALPHA: f32 = 0.42;
const SUNG_ALPHA: f32 = 0.26;
const DISTANCE_FALLOFF: f32 = 0.07;
const FAR_ALPHA: f32 = 0.12;
const PLAIN_ALPHA: f32 = 0.88;
const EDGE_FADE: f32 = 96.0;
const LIST_TAIL: f32 = 420.0;
const BREAK_MARK: &str = "\u{2022} \u{2022} \u{2022}";

struct LyricFrame {
    at: Instant,
    audio_us: i64,
    position_us: i64,
    playing: bool,
}

impl LyricFrame {
    fn new(position: Duration, playing: bool, at: Instant) -> Self {
        let audio_us = position.as_micros().min(i64::MAX as u128) as i64;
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

#[derive(Clone, Copy)]
pub struct SeekLyric(pub Duration);

pub struct LyricsPane {
    source: Option<String>,
    lyrics: Option<Arc<TrackLyrics>>,
    line_text: Arc<[SharedString]>,
    active: Option<usize>,
    fade: Option<LineFade>,
    list: ListState,
    _load: Option<Task<()>>,
    frame: Option<LyricFrame>,
    snap_follow: bool,
    manual_scroll_until: Option<Instant>,
}

impl EventEmitter<SeekLyric> for LyricsPane {}

impl LyricsPane {
    pub fn new() -> Self {
        Self {
            source: None,
            lyrics: None,
            line_text: Arc::default(),
            active: None,
            fade: None,
            list: ListState::new(0, ListAlignment::Top, px(120.0)).measure_all(),
            _load: None,
            frame: None,
            snap_follow: true,
            manual_scroll_until: None,
        }
    }

    pub fn invalidate(&mut self, cx: &mut Context<Self>) {
        self.source = None;
        self.lyrics = None;
        self.line_text = Arc::default();
        self.active = None;
        self.fade = None;
        self.frame = None;
        self.snap_follow = true;
        self._load = None;
        self.manual_scroll_until = None;
        self.list.reset(0);
        cx.notify();
    }

    pub fn sync(
        &mut self,
        source: Option<&str>,
        position: Duration,
        playing: bool,
        mut jump: bool,
        cx: &mut Context<Self>,
    ) -> bool {
        if self.source.as_deref() != source {
            self.invalidate(cx);
            self.source = source.map(str::to_owned);
            if let Some(source) = source.map(str::to_owned) {
                let read = cx.background_spawn(async move {
                    local_path(&source)
                        .map_or_else(TrackLyrics::default, |path| read_sidecar(&path))
                        .with_fallback_words()
                });
                self._load = Some(cx.spawn(async move |entity, cx| {
                    let lyrics = read.await;
                    let _ = entity.update(cx, |pane, cx| {
                        pane.list.reset(lyrics.lines.len());
                        pane.line_text = lyrics
                            .lines
                            .iter()
                            .map(|line| line.text.clone().into())
                            .collect();
                        pane.lyrics = Some(Arc::new(lyrics));
                        cx.notify();
                    });
                }));
            }
        }
        let now = Instant::now();
        let mut frame = LyricFrame::new(position, playing, now);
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
        if jump {
            self.fade = None;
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
        let position_changed = self
            .frame
            .as_ref()
            .is_none_or(|previous| previous.position_us != frame.position_us);
        self.frame = Some(frame);
        self.active = active;

        let resumed = !self.is_manual_paused() && self.manual_scroll_until.take().is_some();
        let scrolled = self.follow_active(elapsed);
        if scrolled || resumed || line_changed || fading || (active.is_some() && position_changed) {
            cx.notify();
        }
        let timed = self.lyrics.as_ref().is_some_and(|lyrics| {
            lyrics
                .lines
                .first()
                .is_some_and(|line| line.start_us.is_some())
        });
        (playing && timed)
            || scrolled
            || self.fade.is_some()
            || (self.source.is_some() && self.lyrics.is_none())
    }

    fn is_manual_paused(&self) -> bool {
        self.manual_scroll_until
            .is_some_and(|until| Instant::now() < until)
    }

    fn follow_active(&mut self, elapsed: Duration) -> bool {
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
        let target =
            (line_top - viewport.size.height * ACTIVE_LINE_ANCHOR).clamp(px(0.0), max_offset);
        let delta = target - offset;
        let snap = std::mem::take(&mut self.snap_follow);
        if delta.abs() <= px(SCROLL_EPSILON) {
            return false;
        }
        let seconds = elapsed.as_secs_f32().min(0.05);
        let step = if snap || delta.abs() <= px(1.0) {
            delta
        } else {
            delta * (1.0 - (-seconds * SCROLL_RATE).exp())
        };
        if step == px(0.0) {
            return false;
        }
        self.list.scroll_by(step);
        true
    }
}

fn lerp_rgba(from: Rgba, to: Rgba, t: f32) -> Rgba {
    let t = t.clamp(0.0, 1.0);
    Rgba {
        r: from.r + (to.r - from.r) * t,
        g: from.g + (to.g - from.g) * t,
        b: from.b + (to.b - from.b) * t,
        a: from.a + (to.a - from.a) * t,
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
            let sweep = progress * (1.0 + SWEEP_SOFTNESS) + trail * SWEEP_SOFTNESS;
            let slice = &line.text[start..end];
            let char_count = slice.chars().count() as f32;
            for (index, (offset, ch)) in slice.char_indices().enumerate() {
                let center = (index as f32 + 0.5) / char_count;
                let distance = (sweep - center) / SWEEP_SOFTNESS;
                let color = if distance < 1.0 {
                    lerp_rgba(c_muted, c_apricot, smoothstep(distance))
                } else {
                    lerp_rgba(c_apricot, c_text, smoothstep(distance - 1.0))
                };
                let start = start + offset;
                push_highlight(&mut ranges, start..start + ch.len_utf8(), color);
            }
        }
    }

    ranges
}

// Lines dissolve into the panel at both edges instead of being cut by them.
fn edge_fade(top: bool) -> gpui::Div {
    let solid = rgb(view::color::stage());
    let clear = Rgba { a: 0.0, ..solid };
    div()
        .absolute()
        .left_0()
        .right_0()
        .h(px(EDGE_FADE))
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
                    .child(view::panel_empty(Glyph::Lyrics, label))
                    .into_any_element();
            }
        };
        let active = self.active;
        let position_us = self.frame.as_ref().map_or(0, |frame| frame.position_us);
        let outgoing = self.fade.as_ref().and_then(|fade| fade.outgoing);
        let mix = self.fade.as_ref().map_or(1.0, |fade| {
            smoothstep(fade.started_at.elapsed().as_secs_f32() / LINE_FADE.as_secs_f32())
        });
        let line_text = self.line_text.clone();
        let timed = lyrics
            .lines
            .first()
            .is_some_and(|line| line.start_us.is_some());
        let manual_paused = timed && self.is_manual_paused();
        let entity = cx.entity().clone();

        div()
            .id("lyrics-pane")
            .size_full()
            .relative()
            .when(timed, |pane| {
                pane.on_scroll_wheel(cx.listener(|this, _, _, cx| {
                    this.manual_scroll_until = Some(Instant::now() + FOLLOW_PAUSE);
                    cx.notify();
                }))
            })
            .child(
                list(self.list.clone(), move |index, _, _| {
                    let line = &lyrics.lines[index];
                    let inactive = if timed {
                        text_alpha(resting_alpha(index, active))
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
                        StyledText::new(BREAK_MARK)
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

                    let start_us = line.start_us;
                    let entity = entity.clone();
                    let last = index + 1 == lyrics.lines.len();

                    div()
                        .id(index)
                        .w_full()
                        .min_w_0()
                        .py(px(if timed { LINE_GAP } else { PLAIN_LINE_GAP }))
                        .when(index == 0, |row| row.pt(px(EDGE_FADE)))
                        .when(last, |row| row.pb(px(LIST_TAIL)))
                        .text_size(px(if timed { LYRIC_SIZE } else { PLAIN_LYRIC_SIZE }))
                        .line_height(gpui::relative(1.18))
                        .font_weight(if timed {
                            FontWeight::BOLD
                        } else {
                            FontWeight::MEDIUM
                        })
                        .when(instrumental, |row| row.text_size(px(BREAK_SIZE)))
                        .text_color(lerp_rgba(inactive, rgb(view::color::TEXT), emphasis))
                        .when_some(start_us, |row, start| {
                            row.cursor_pointer()
                                .hover(|row| row.text_color(text_alpha(0.9)))
                                .on_click(move |_, _, cx| {
                                    entity.update(cx, |pane, cx| {
                                        pane.manual_scroll_until = None;
                                        cx.emit(SeekLyric(Duration::from_micros(
                                            start.max(0) as u64
                                        )));
                                    });
                                })
                        })
                        .child(text)
                        .into_any_element()
                })
                .size_full(),
            )
            .child(edge_fade(true))
            .child(edge_fade(false))
            .when(manual_paused, |pane| {
                pane.child(
                    div()
                        .absolute()
                        .bottom_4()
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
                                        pane.snap_follow = true;
                                        pane.follow_active(Duration::ZERO);
                                        cx.notify();
                                    })),
                            ),
                        ),
                )
            })
            .into_any_element()
    }
}
