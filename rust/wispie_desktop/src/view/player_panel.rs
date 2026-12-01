use std::{ops::Range, sync::Arc, time::Duration};

use gpui::{
    Context, FontWeight, IntoElement, RenderImage, Window, div, prelude::*, px, rgb, uniform_list,
};
use gpui_component::{
    Selectable,
    button::{Button, ButtonVariants},
    scroll::ScrollableElement,
};

use super::{Desktop, Glyph, PLAYER_WIDTH, PanelTab, artwork, color, glyph, labels, panel_empty};
use crate::library::title;

const COVER_SIZE: f32 = 172.0;
const QUEUE_THUMB: f32 = 36.0;
const QUEUE_ROW_HEIGHT: f32 = 52.0;

pub fn render(
    app: &Desktop,
    cover: Option<Arc<RenderImage>>,
    thumb: Option<Arc<RenderImage>>,
    cx: &Context<Desktop>,
) -> impl IntoElement {
    let queue = app.panel_tab == PanelTab::Queue;
    div()
        .w(px(PLAYER_WIDTH))
        .flex_none()
        .flex()
        .flex_col()
        .min_h_0()
        .p_4()
        .gap_3()
        .bg(rgb(color::SIDEBAR))
        .child(
            div()
                .flex()
                .gap_1()
                .p_1()
                .rounded_xl()
                .bg(rgb(color::CANVAS))
                .child(tab(app, PanelTab::Queue, Glyph::Queue, labels::QUEUE, cx))
                .child(tab(
                    app,
                    PanelTab::Lyrics,
                    Glyph::Lyrics,
                    labels::LYRICS,
                    cx,
                )),
        )
        .child(track_card(app, queue, cover, thumb))
        .child(
            div()
                .flex_1()
                .min_h_0()
                .relative()
                .when(queue, |panel| panel.child(queue_list(app, cx)))
                .when(!queue, |panel| panel.child(app.lyrics.clone())),
        )
}

fn tab(
    app: &Desktop,
    tab: PanelTab,
    icon: Glyph,
    label: &'static str,
    cx: &Context<Desktop>,
) -> Button {
    let selected = app.panel_tab == tab;
    Button::new(label)
        .ghost()
        .flex_1()
        .compact()
        .selected(selected)
        .icon(glyph(icon))
        .label(label)
        .when(selected, |button| {
            button.bg(rgb(color::APRICOT)).text_color(rgb(color::INK))
        })
        .on_click(cx.listener(move |app, _, _, cx| app.select_panel(tab, cx)))
}

fn track_card(
    app: &Desktop,
    expanded: bool,
    cover: Option<Arc<RenderImage>>,
    thumb: Option<Arc<RenderImage>>,
) -> gpui::Div {
    let track = app.playback.current();
    let metadata = div()
        .w_full()
        .min_w_0()
        .flex()
        .flex_col()
        .gap_1()
        .when(expanded, |metadata| metadata.text_center())
        .child(
            div()
                .w_full()
                .line_clamp(if expanded { 2 } else { 1 })
                .text_ellipsis()
                .font_weight(FontWeight::BOLD)
                .when(expanded, |title| title.text_lg())
                .when(!expanded, |title| title.text_sm())
                .child(track.map_or(labels::NOTHING_PLAYING, title).to_owned()),
        )
        .when_some(track, |metadata, track| {
            metadata.child(
                div()
                    .w_full()
                    .line_clamp(1)
                    .text_ellipsis()
                    .text_xs()
                    .text_color(rgb(color::MUTED))
                    .child(track.artist.clone()),
            )
        });

    if !expanded {
        return div()
            .flex()
            .items_center()
            .gap_3()
            .px_3()
            .py_2()
            .rounded_xl()
            .bg(rgb(color::WARM_SURFACE))
            .child(artwork(thumb, QUEUE_THUMB, Glyph::Album))
            .child(metadata.flex_1());
    }
    div()
        .w_full()
        .flex_none()
        .flex()
        .flex_col()
        .items_center()
        .gap_3()
        .p_4()
        .rounded_2xl()
        .bg(rgb(color::WARM_SURFACE))
        .child(
            div()
                .text_xs()
                .font_weight(FontWeight::BOLD)
                .text_color(rgb(color::APRICOT))
                .child(labels::NOW_PLAYING),
        )
        .child(
            artwork(cover, COVER_SIZE, Glyph::Album)
                .rounded_2xl()
                .shadow_lg(),
        )
        .child(metadata)
}

fn queue_list(app: &Desktop, cx: &Context<Desktop>) -> gpui::Div {
    let start = app.playback.current.map_or(0, |index| index + 1);
    let count = app.playback.queue.len().saturating_sub(start);
    if count == 0 {
        return panel_empty(Glyph::Queue, labels::QUEUE_EMPTY);
    }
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
}

fn queue_row(
    app: &mut Desktop,
    index: usize,
    window: &mut Window,
    cx: &mut Context<Desktop>,
) -> Option<impl IntoElement + use<>> {
    let track = app.playback.queue.get(index)?;
    let cover = app.artwork.get(track, false, window, cx);
    Some(
        div()
            .id(index)
            .h(px(QUEUE_ROW_HEIGHT))
            .rounded_lg()
            .flex()
            .items_center()
            .gap_3()
            .pl_2()
            .pr_3()
            .cursor_pointer()
            .hover(|row| row.bg(rgb(color::HOVER)))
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
            .on_click(cx.listener(move |app, _, window, cx| {
                app.play_at(index, Duration::ZERO, window, cx)
            })),
    )
}
