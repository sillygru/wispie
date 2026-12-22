use std::{ops::Range, sync::Arc};

use gpui::{
    Animation, AnimationExt, AppContext, Context, FontWeight, IntoElement, MouseButton,
    MouseDownEvent, Render, RenderImage, SharedString, Window, div, ease_out_quint, prelude::*, px,
    rgb, uniform_list,
};
use gpui_component::scroll::ScrollableElement;

use super::menu::{self, Entry, Host, Mark};
use super::{
    Desktop, Glyph, PLAYER_WIDTH, artwork, backdrop, color, day_label, eyebrow, icon_button,
    labels, meta_line, panel_empty, track_count,
};
use crate::{PanelMorph, PanelTab, library::title, theme::motion};

// Fully faded by the tabs, so the lyrics edge fade (drawn in the panel colour) never shows as a band.
const BACKDROP_HEIGHT: f32 = 220.0;
const CONTENT_WIDTH: f32 = PLAYER_WIDTH - 40.0;
const TAB_HEIGHT: f32 = 32.0;
const QUEUE_THUMB: f32 = 40.0;
const QUEUE_ROW_HEIGHT: f32 = 56.0;
const QUEUE_ROW: &str = "queue-row";
const COMPACT_COVER: f32 = 72.0;
const COMPACT_TEXT_WIDTH: f32 = CONTENT_WIDTH - COMPACT_COVER - 12.0;
const CARD_GAP: f32 = 16.0;
/// Taller than any two-line title plus artist, so the cap only bites mid-morph.
const FULL_TEXT_MAX: f32 = 120.0;

/// `morph` places each part of the card between lyrics (cover as a row) and up next
/// (full cover); `morphing` is false once everything has settled.
pub fn render(
    app: &Desktop,
    cover: Option<Arc<RenderImage>>,
    ambient: Option<Arc<RenderImage>>,
    morph: PanelMorph,
    morphing: bool,
    cx: &Context<Desktop>,
) -> impl IntoElement {
    // Keyed on the track and whether its cover has arrived, so a late cover still fades in.
    let cover_key = SharedString::from(format!(
        "cover-{}-{}",
        app.playback
            .current()
            .map_or("", |track| track.path.as_str()),
        cover.is_some(),
    ));
    div()
        .relative()
        .w(px(PLAYER_WIDTH))
        .flex_none()
        .flex()
        .flex_col()
        .min_h_0()
        .overflow_hidden()
        .bg(rgb(color::sidebar()))
        .child(backdrop(ambient, BACKDROP_HEIGHT, color::sidebar()))
        .child(
            div()
                .flex_none()
                .px_5()
                .pt_4()
                .flex()
                .flex_col()
                .gap_4()
                .child(
                    div()
                        .h(px(super::TITLEBAR_HEIGHT.max(28.0) - 8.0))
                        .flex()
                        .items_center()
                        .child(eyebrow(labels::NOW_PLAYING).flex_1())
                        .when(app.panel_tab == PanelTab::Lyrics, |header| {
                            header.children(super::lyrics_search::controls(app, cx))
                        })
                        .child(
                            icon_button(
                                "panel-full-lyrics",
                                Glyph::Lyrics,
                                labels::FULL_SCREEN_LYRICS,
                            )
                            .on_click(
                                cx.listener(|app, _, window, cx| app.toggle_lyrics(window, cx)),
                            ),
                        ),
                )
                .child(
                    div()
                        .flex_none()
                        // Lyrics need the height, so the cover shrinks to a row while they show.
                        .child(card(app, cover, morph, morphing))
                        .with_animation(
                            cover_key,
                            Animation::new(motion::COVER).with_easing(ease_out_quint()),
                            |slot, delta| slot.opacity(0.35 + 0.65 * delta),
                        ),
                )
                .child(tabs(app, morph.pill, cx)),
        )
        .child(
            div()
                .flex_1()
                .min_h_0()
                .relative()
                .px_5()
                .pt_3()
                .pb_3()
                .map(|body| match app.panel_tab {
                    PanelTab::Lyrics => body.child(app.lyrics.clone()),
                    PanelTab::Queue => body.child(queue_list(app, cx)),
                })
                .with_animation(
                    ("panel-body", app.panel_tab as usize),
                    Animation::new(motion::SWAP).with_easing(ease_out_quint()),
                    |body, delta| body.opacity(delta).mt(px(motion::RISE * (1.0 - delta))),
                ),
        )
}

/// Two equal halves, so the control reads as one switch rather than two chips. The
/// selection slides between them in step with the card.
fn tabs(app: &Desktop, pill: f32, cx: &Context<Desktop>) -> gpui::Div {
    const INSET: f32 = 4.0;
    let half = (CONTENT_WIDTH - INSET * 2.0) / 2.0;
    div()
        .relative()
        .w(px(CONTENT_WIDTH))
        .flex_none()
        .flex()
        .p(px(INSET))
        .rounded_full()
        .bg(gpui::Rgba {
            a: 0.7,
            ..rgb(color::frame())
        })
        .child(
            div()
                .absolute()
                .top(px(INSET))
                .left(px(INSET + half * pill))
                .w(px(half))
                .h(px(TAB_HEIGHT))
                .rounded_full()
                .bg(rgb(color::surface())),
        )
        .children(
            [
                ("panel-lyrics", labels::LYRICS, PanelTab::Lyrics),
                ("panel-queue", labels::QUEUE, PanelTab::Queue),
            ]
            .into_iter()
            .map(|(id, label, tab)| {
                let selected = app.panel_tab == tab;
                div()
                    .id(id)
                    .w(px(half))
                    .h(px(TAB_HEIGHT))
                    .flex()
                    .items_center()
                    .justify_center()
                    .rounded_full()
                    .text_sm()
                    .font_weight(FontWeight::SEMIBOLD)
                    .cursor_pointer()
                    .child(label)
                    .map(|chip| {
                        if selected {
                            chip.text_color(rgb(color::TEXT))
                        } else {
                            chip.text_color(rgb(color::MUTED))
                                .hover(|chip| chip.text_color(rgb(color::TEXT)))
                        }
                    })
                    .on_click(
                        cx.listener(move |app, _, window, cx| app.set_panel_tab(tab, window, cx)),
                    )
            }),
        )
}

fn card(
    app: &Desktop,
    cover: Option<Arc<RenderImage>>,
    morph: PanelMorph,
    morphing: bool,
) -> gpui::Div {
    if !morphing && app.panel_tab == PanelTab::Lyrics {
        return div()
            .w(px(CONTENT_WIDTH))
            .flex_none()
            .flex()
            .items_center()
            .gap_3()
            .child(artwork(cover, COMPACT_COVER, Glyph::Album))
            .child(track_text(app, TextPose::compact()));
    }
    if !morphing {
        return div()
            .w(px(CONTENT_WIDTH))
            .flex_none()
            .flex()
            .flex_col()
            .gap(px(CARD_GAP))
            .child(artwork(cover, CONTENT_WIDTH, Glyph::Album).shadow_xl())
            .child(track_text(app, TextPose::full()));
    }
    // One title travels with the cover instead of two crossfading. It drops clear of the
    // growing cover first, then slides under it, so it never crosses the art; going back
    // it retraces the path. An invisible copy holds the final height so the panel below
    // moves exactly as it does at rest.
    let grow = morph.cover;
    let edge = COMPACT_COVER + (CONTENT_WIDTH - COMPACT_COVER) * grow;
    let drop = smoothstep(grow / 0.4);
    let slide = smoothstep((grow - 0.3) / 0.7);
    let height = compact_text_height(app);
    let beside = ((edge + 12.0), (edge - height) / 2.0);
    let below = (0.0, edge + CARD_GAP * grow);
    let y = beside.1 + (below.1 - beside.1) * drop;
    let x = beside.0 + (below.0 - beside.0) * slide;
    let pose = TextPose {
        width: CONTENT_WIDTH - x,
        title_size: COMPACT_TITLE + (FULL_TITLE - COMPACT_TITLE) * grow,
        gap: COMPACT_GAP + (FULL_GAP - COMPACT_GAP) * grow,
        // Wraps only once it has the column's width, so the ellipsis never jumps mid-row.
        lines: if slide > 0.5 { 2 } else { 1 },
    };
    div()
        .relative()
        .w(px(CONTENT_WIDTH))
        .flex_none()
        .flex()
        .flex_col()
        .child(artwork(cover, edge, Glyph::Album).when(grow > 0.5, |art| art.shadow_xl()))
        .child(
            div()
                .mt(px(CARD_GAP * grow))
                .max_h(px(FULL_TEXT_MAX * grow))
                .overflow_hidden()
                .invisible()
                .child(track_text(app, TextPose::full())),
        )
        .child(track_text(app, pose).absolute().left(px(x)).top(px(y)))
}

const COMPACT_TITLE: f32 = 18.0;
const FULL_TITLE: f32 = 20.0;
// Fixed line boxes, so the travelling title lands on the exact pixels of the rest layouts.
const TITLE_LINE: f32 = 24.0;
const ARTIST_LINE: f32 = 20.0;
const COMPACT_GAP: f32 = 2.0;
const FULL_GAP: f32 = 4.0;

#[derive(Clone, Copy)]
struct TextPose {
    width: f32,
    title_size: f32,
    gap: f32,
    lines: usize,
}

impl TextPose {
    fn compact() -> Self {
        Self {
            width: COMPACT_TEXT_WIDTH,
            title_size: COMPACT_TITLE,
            gap: COMPACT_GAP,
            lines: 1,
        }
    }

    fn full() -> Self {
        Self {
            width: CONTENT_WIDTH,
            title_size: FULL_TITLE,
            gap: FULL_GAP,
            lines: 2,
        }
    }
}

fn compact_text_height(app: &Desktop) -> f32 {
    match app.playback.current() {
        Some(_) => TITLE_LINE + COMPACT_GAP + ARTIST_LINE,
        None => TITLE_LINE,
    }
}

fn smoothstep(t: f32) -> f32 {
    let t = t.clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

// Text gets fixed widths: in this column it would otherwise be measured at almost none.
fn track_text(app: &Desktop, pose: TextPose) -> gpui::Div {
    let track = app.playback.current();
    let width = px(pose.width.max(0.0));
    div()
        .w(width)
        .flex_none()
        .flex()
        .flex_col()
        .gap(px(pose.gap))
        .child(
            div()
                .w(width)
                .map(|text| {
                    if pose.lines > 1 {
                        text.line_clamp(pose.lines).text_ellipsis()
                    } else {
                        text.truncate()
                    }
                })
                .text_size(px(pose.title_size))
                .line_height(px(TITLE_LINE))
                .font_weight(FontWeight::BOLD)
                .child(track.map_or(labels::NOTHING_PLAYING, title).to_owned()),
        )
        .when_some(track, |text, track| {
            text.child(
                div()
                    .w(width)
                    .truncate()
                    .text_sm()
                    .line_height(px(ARTIST_LINE))
                    .font_weight(FontWeight::MEDIUM)
                    .text_color(rgb(color::TEXT))
                    .opacity(0.72)
                    .child(track.artist.clone()),
            )
        })
}

fn queue_list(app: &Desktop, cx: &Context<Desktop>) -> gpui::Div {
    let past = app.history_log.shown;
    let start = app.playback.current.map_or(0, |index| index + 1);
    let upcoming = app.playback.queue.len().saturating_sub(start);
    let count = if past {
        app.history_log.queues.len()
    } else {
        upcoming
    };
    let summary = if past {
        labels::QUEUE_HISTORY.to_owned()
    } else {
        track_count(count)
    };
    let body = if count == 0 {
        panel_empty(
            if past { Glyph::History } else { Glyph::Queue },
            if past {
                labels::QUEUE_HISTORY_EMPTY
            } else {
                labels::QUEUE_EMPTY
            },
        )
    } else if past {
        div()
            .size_full()
            .relative()
            .child(
                uniform_list(
                    "past-queues",
                    count,
                    cx.processor(|app, range: Range<usize>, _, cx| {
                        range
                            .filter_map(|row| past_queue_row(app, row, cx))
                            .collect()
                    }),
                )
                .size_full()
                .track_scroll(app.past_queue_scroll.clone()),
            )
            .vertical_scrollbar(&app.past_queue_scroll)
    } else {
        div()
            .size_full()
            .relative()
            .child(
                uniform_list(
                    "queue",
                    count,
                    cx.processor(move |app, range: Range<usize>, window, cx| {
                        range
                            .filter_map(|row| queue_row(app, start + row, window, cx))
                            .collect()
                    }),
                )
                .size_full()
                .track_scroll(app.queue_scroll.clone()),
            )
            .vertical_scrollbar(&app.queue_scroll)
    };
    div()
        .size_full()
        .flex()
        .flex_col()
        .gap_1()
        .child(
            div()
                .flex_none()
                .flex()
                .items_center()
                .pl_2()
                .child(
                    div()
                        .flex_1()
                        .text_xs()
                        .text_color(rgb(color::DIM))
                        .child(summary),
                )
                .when(!past && upcoming > 1, |header| {
                    header.child(
                        icon_button("queue-shuffle", Glyph::Shuffle, labels::SHUFFLE_QUEUE)
                            .on_click(cx.listener(|app, _, _, cx| app.shuffle_upcoming(cx))),
                    )
                })
                .when(!past && upcoming > 0, |header| {
                    header.child(
                        icon_button("queue-clear", Glyph::Remove, labels::CLEAR_QUEUE)
                            .on_click(cx.listener(|app, _, _, cx| app.clear_upcoming(cx))),
                    )
                })
                .when(past && count > 0, |header| {
                    header.child(
                        icon_button("queues-clear", Glyph::Delete, labels::CLEAR_QUEUE_HISTORY)
                            .on_click(cx.listener(|app, _, _, cx| app.clear_past_queues(cx))),
                    )
                })
                .child(
                    icon_button("queue-history", Glyph::History, labels::QUEUE_HISTORY)
                        .when(past, |button| button.text_color(rgb(color::accent())))
                        .on_click(cx.listener(|app, _, _, cx| app.toggle_queue_history(cx))),
                ),
        )
        .child(div().flex_1().min_h_0().child(body))
}

fn past_queue_row(
    app: &Desktop,
    index: usize,
    cx: &Context<Desktop>,
) -> Option<impl IntoElement + use<>> {
    let queue = app.history_log.queues.get(index)?;
    let started = format!("{} {}", day_label(&queue.started), queue.started.time);
    let id = queue.id.clone();
    let menu_id = queue.id.clone();
    Some(
        div()
            .id(index)
            .w_full()
            .h(px(QUEUE_ROW_HEIGHT))
            .rounded_lg()
            .flex()
            .flex_col()
            .justify_center()
            .gap_0p5()
            .px_2()
            .cursor_pointer()
            .hover(|row| row.bg(rgb(color::hover())))
            .active(|row| row.bg(rgb(color::raised())))
            .child(
                div()
                    .w_full()
                    .truncate()
                    .text_sm()
                    .font_weight(FontWeight::MEDIUM)
                    .text_color(rgb(color::TEXT))
                    .child(queue.title.clone()),
            )
            .child(
                div()
                    .text_xs()
                    .text_color(rgb(color::MUTED))
                    .child(meta_line(&[&started, &track_count(queue.count)])),
            )
            .on_click(cx.listener(move |app, _, window, cx| app.play_past_queue(&id, window, cx)))
            .on_mouse_down(
                MouseButton::Right,
                cx.listener(move |app, event: &MouseDownEvent, _, cx| {
                    let (play, follow, delete) =
                        (menu_id.clone(), menu_id.clone(), menu_id.clone());
                    let entries = vec![
                        Entry::item(
                            labels::PLAY,
                            Some(Glyph::Play),
                            Mark::default(),
                            move |app, window, cx| app.play_past_queue(&play, window, cx),
                        ),
                        Entry::item(
                            labels::PLAY_AFTER_CURRENT,
                            Some(Glyph::Next),
                            Mark::default(),
                            move |app, window, cx| app.follow_with_past_queue(&follow, window, cx),
                        ),
                        Entry::Gap,
                        Entry::item(
                            labels::DELETE_QUEUE,
                            Some(Glyph::Delete),
                            Mark {
                                danger: true,
                                ..Mark::default()
                            },
                            move |app, _, cx| app.delete_past_queue(delete.clone(), cx),
                        ),
                    ];
                    app.open_menu(Host::Pointer(event.position), menu::WIDTH, entries, cx);
                }),
            ),
    )
}

fn queue_row(
    app: &mut Desktop,
    index: usize,
    window: &mut Window,
    cx: &mut Context<Desktop>,
) -> Option<impl IntoElement + use<>> {
    let track = app.playback.queue.get(index)?;
    let cover = app.artwork.get(track, false, window, cx);
    let drag = QueueDrag {
        index,
        title: title(track).to_owned().into(),
    };
    Some(
        div()
            .id(index)
            .group(QUEUE_ROW)
            .w_full()
            .h(px(QUEUE_ROW_HEIGHT))
            .rounded_lg()
            .flex()
            .items_center()
            .gap_3()
            .px_2()
            .cursor_pointer()
            .hover(|row| row.bg(rgb(color::hover())))
            .active(|row| row.bg(rgb(color::raised())))
            .drag_over::<QueueDrag>(|row, _, _, _| row.bg(rgb(color::raised())))
            .on_drag(drag, |drag, _, _, cx| cx.new(|_| drag.clone()))
            .on_drop(cx.listener(move |app, drag: &QueueDrag, _, cx| {
                app.move_queue_track(drag.index, index, cx)
            }))
            .child(artwork(cover, QUEUE_THUMB, Glyph::Music))
            .child(
                div()
                    .flex_1()
                    .min_w_0()
                    .flex()
                    .flex_col()
                    .gap_0p5()
                    .child(
                        div()
                            .line_clamp(1)
                            .text_ellipsis()
                            .text_sm()
                            .font_weight(FontWeight::MEDIUM)
                            .text_color(rgb(color::TEXT))
                            .child(title(track).to_owned()),
                    )
                    .child(
                        div()
                            .line_clamp(1)
                            .text_ellipsis()
                            .text_xs()
                            .text_color(rgb(color::MUTED))
                            .child(track.artist.clone()),
                    ),
            )
            .child(
                div()
                    .flex_none()
                    .flex()
                    .items_center()
                    .invisible()
                    .group_hover(QUEUE_ROW, |actions| actions.visible())
                    .child(
                        icon_button("queue-top", Glyph::ArrowUp, labels::MOVE_TO_TOP).on_click(
                            cx.listener(move |app, _, _, cx| {
                                // The row underneath plays on click, and would play whatever moved into this slot.
                                cx.stop_propagation();
                                app.move_queue_track_to_top(index, cx)
                            }),
                        ),
                    )
                    .child(
                        icon_button("queue-remove", Glyph::Remove, labels::REMOVE_FROM_QUEUE)
                            .on_click(cx.listener(move |app, _, _, cx| {
                                cx.stop_propagation();
                                app.remove_queue_track(index, cx)
                            })),
                    ),
            )
            .on_click(
                cx.listener(move |app, _, window, cx| app.jump_to_queue_track(index, window, cx)),
            )
            .on_mouse_down(
                MouseButton::Right,
                cx.listener(move |app, event: &MouseDownEvent, _, cx| {
                    let entries = vec![
                        Entry::item(
                            labels::MOVE_TO_TOP,
                            Some(Glyph::ArrowUp),
                            Mark::default(),
                            move |app, _, cx| app.move_queue_track_to_top(index, cx),
                        ),
                        Entry::item(
                            labels::REMOVE_FROM_QUEUE,
                            Some(Glyph::Remove),
                            Mark::default(),
                            move |app, _, cx| app.remove_queue_track(index, cx),
                        ),
                    ];
                    app.open_menu(Host::Pointer(event.position), menu::WIDTH, entries, cx);
                }),
            ),
    )
}

/// The row being dragged, drawn under the pointer while it moves.
#[derive(Clone)]
struct QueueDrag {
    index: usize,
    title: SharedString,
}

impl Render for QueueDrag {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        div()
            .max_w(px(CONTENT_WIDTH))
            .px_3()
            .py_2()
            .rounded_lg()
            .bg(rgb(color::raised()))
            .text_sm()
            .font_weight(FontWeight::MEDIUM)
            .text_color(rgb(color::TEXT))
            .truncate()
            .child(self.title.clone())
    }
}
