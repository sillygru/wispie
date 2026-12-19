use std::{ops::Range, sync::Arc};

use gpui::{
    Animation, AnimationExt, AppContext, Context, FontWeight, IntoElement, Render, RenderImage,
    SharedString, Window, div, ease_out_quint, prelude::*, px, rgb, uniform_list,
};
use gpui_component::{
    menu::{ContextMenuExt, PopupMenuItem},
    scroll::ScrollableElement,
};

use super::{
    Desktop, Glyph, PLAYER_WIDTH, artwork, backdrop, color, eyebrow, icon_button, labels,
    panel_empty, track_count,
};
use crate::{PanelTab, library::title, theme::motion};

// Fully faded by the tabs, so the lyrics edge fade (drawn in the panel colour) never shows as a band.
const BACKDROP_HEIGHT: f32 = 220.0;
const CONTENT_WIDTH: f32 = PLAYER_WIDTH - 40.0;
const TAB_HEIGHT: f32 = 32.0;
const QUEUE_THUMB: f32 = 40.0;
const QUEUE_ROW_HEIGHT: f32 = 56.0;
const QUEUE_ROW: &str = "queue-row";
const COMPACT_COVER: f32 = 72.0;
const COMPACT_TEXT_WIDTH: f32 = CONTENT_WIDTH - COMPACT_COVER - 12.0;

pub fn render(
    app: &Desktop,
    cover: Option<Arc<RenderImage>>,
    ambient: Option<Arc<RenderImage>>,
    cx: &Context<Desktop>,
) -> impl IntoElement {
    // Keyed on the track and whether its cover has arrived, so a late cover still fades in.
    let cover_key = SharedString::from(format!(
        "cover-{}-{}-{}",
        app.playback
            .current()
            .map_or("", |track| track.path.as_str()),
        cover.is_some(),
        app.panel_tab as usize,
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
                        .map(|slot| match app.panel_tab {
                            // Lyrics need the height, so the cover shrinks to a row while they show.
                            PanelTab::Lyrics => slot.child(compact_card(app, cover)),
                            PanelTab::Queue => slot.child(track_card(app, cover)),
                        })
                        .with_animation(
                            cover_key,
                            Animation::new(motion::COVER).with_easing(ease_out_quint()),
                            |slot, delta| slot.opacity(0.35 + 0.65 * delta),
                        ),
                )
                .child(tabs(app, cx)),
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

/// Two equal halves, so the control reads as one switch rather than two chips.
fn tabs(app: &Desktop, cx: &Context<Desktop>) -> gpui::Div {
    let half = (CONTENT_WIDTH - 8.0) / 2.0;
    div()
        .w(px(CONTENT_WIDTH))
        .flex_none()
        .flex()
        .p_1()
        .rounded_full()
        .bg(gpui::Rgba {
            a: 0.7,
            ..rgb(color::frame())
        })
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
                            chip.bg(rgb(color::surface())).text_color(rgb(color::TEXT))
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

fn compact_card(app: &Desktop, cover: Option<Arc<RenderImage>>) -> gpui::Div {
    let track = app.playback.current();
    div()
        .w(px(CONTENT_WIDTH))
        .flex_none()
        .flex()
        .items_center()
        .gap_3()
        .child(artwork(cover, COMPACT_COVER, Glyph::Album))
        .child(
            div()
                .w(px(COMPACT_TEXT_WIDTH))
                .flex()
                .flex_col()
                .gap_0p5()
                .child(
                    div()
                        .w(px(COMPACT_TEXT_WIDTH))
                        .truncate()
                        .text_lg()
                        .font_weight(FontWeight::BOLD)
                        .child(track.map_or(labels::NOTHING_PLAYING, title).to_owned()),
                )
                .when_some(track, |text, track| {
                    text.child(
                        div()
                            .w(px(COMPACT_TEXT_WIDTH))
                            .truncate()
                            .text_sm()
                            .font_weight(FontWeight::MEDIUM)
                            .text_color(rgb(color::TEXT))
                            .opacity(0.72)
                            .child(track.artist.clone()),
                    )
                }),
        )
}

// Text gets fixed widths: in this column it would otherwise be measured at almost none.
fn track_card(app: &Desktop, cover: Option<Arc<RenderImage>>) -> gpui::Div {
    let track = app.playback.current();
    div()
        .w(px(CONTENT_WIDTH))
        .flex_none()
        .flex()
        .flex_col()
        .gap_4()
        .child(artwork(cover, CONTENT_WIDTH, Glyph::Album).shadow_xl())
        .child(
            div()
                .w(px(CONTENT_WIDTH))
                .flex()
                .flex_col()
                .gap_1()
                .child(
                    div()
                        .w(px(CONTENT_WIDTH))
                        .line_clamp(2)
                        .text_ellipsis()
                        .text_xl()
                        .line_height(gpui::relative(1.2))
                        .font_weight(FontWeight::BOLD)
                        .child(track.map_or(labels::NOTHING_PLAYING, title).to_owned()),
                )
                .when_some(track, |text, track| {
                    text.child(
                        div()
                            .w(px(CONTENT_WIDTH))
                            .truncate()
                            .text_sm()
                            .font_weight(FontWeight::MEDIUM)
                            .text_color(rgb(color::TEXT))
                            .opacity(0.72)
                            .child(track.artist.clone()),
                    )
                }),
        )
}

fn queue_list(app: &Desktop, cx: &Context<Desktop>) -> gpui::Div {
    let start = app.playback.current.map_or(0, |index| index + 1);
    let count = app.playback.queue.len().saturating_sub(start);
    if count == 0 {
        return panel_empty(Glyph::Queue, labels::QUEUE_EMPTY);
    }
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
                        .child(track_count(count)),
                )
                .child(
                    icon_button("queue-clear", Glyph::Remove, labels::CLEAR_QUEUE)
                        .on_click(cx.listener(|app, _, _, cx| app.clear_upcoming(cx))),
                ),
        )
        .child(
            div()
                .flex_1()
                .min_h_0()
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
                .vertical_scrollbar(&app.queue_scroll),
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
    let menu_app = cx.entity().downgrade();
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
            .context_menu(move |menu, _, _| {
                let top = menu_app.clone();
                let remove = menu_app.clone();
                menu.item(
                    PopupMenuItem::new(labels::MOVE_TO_TOP).on_click(move |_, _, cx| {
                        let _ = top.update(cx, |app, cx| app.move_queue_track_to_top(index, cx));
                    }),
                )
                .item(
                    PopupMenuItem::new(labels::REMOVE_FROM_QUEUE).on_click(move |_, _, cx| {
                        let _ = remove.update(cx, |app, cx| app.remove_queue_track(index, cx));
                    }),
                )
            }),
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
