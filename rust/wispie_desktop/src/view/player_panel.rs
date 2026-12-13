use std::{ops::Range, sync::Arc, time::Duration};

use gpui::{
    Context, FontWeight, IntoElement, RenderImage, Window, div, prelude::*, px, rgb, uniform_list,
};
use gpui_component::scroll::ScrollableElement;

use super::{Desktop, Glyph, PLAYER_WIDTH, TITLEBAR_HEIGHT, artwork, color, labels, panel_empty};
use crate::library::title;

const CONTENT_WIDTH: f32 = PLAYER_WIDTH - 40.0;
const QUEUE_THUMB: f32 = 40.0;
const QUEUE_ROW_HEIGHT: f32 = 56.0;

pub fn render(
    app: &Desktop,
    cover: Option<Arc<RenderImage>>,
    cx: &Context<Desktop>,
) -> impl IntoElement {
    div()
        .w(px(PLAYER_WIDTH))
        .flex_none()
        .flex()
        .flex_col()
        .min_h_0()
        .px_5()
        .pt(px(TITLEBAR_HEIGHT.max(16.0)))
        .pb_3()
        .gap_4()
        .bg(rgb(color::sidebar()))
        .child(heading(labels::NOW_PLAYING))
        .child(track_card(app, cover))
        .child(heading(labels::QUEUE).pt_2())
        .child(
            div()
                .flex_1()
                .min_h_0()
                .relative()
                .child(queue_list(app, cx)),
        )
}

fn heading(label: &'static str) -> gpui::Div {
    div()
        .mb_neg_1()
        .text_size(px(11.0))
        .font_weight(FontWeight::SEMIBOLD)
        .text_color(rgb(color::DIM))
        .child(label.to_uppercase())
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
        .child(artwork(cover, CONTENT_WIDTH, Glyph::Album))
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
                        .text_lg()
                        .line_height(gpui::relative(1.25))
                        .font_weight(FontWeight::BOLD)
                        .child(track.map_or(labels::NOTHING_PLAYING, title).to_owned()),
                )
                .when_some(track, |text, track| {
                    text.child(
                        div()
                            .w(px(CONTENT_WIDTH))
                            .truncate()
                            .text_sm()
                            .text_color(rgb(color::MUTED))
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
            .w_full()
            .h(px(QUEUE_ROW_HEIGHT))
            .rounded_lg()
            .flex()
            .items_center()
            .gap_3()
            .px_2()
            .cursor_pointer()
            .hover(|row| row.bg(rgb(color::surface())))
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
            .on_click(cx.listener(move |app, _, window, cx| {
                app.play_at(index, Duration::ZERO, window, cx)
            })),
    )
}
