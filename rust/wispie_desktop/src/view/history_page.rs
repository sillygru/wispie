//! Every recent listen, newest first, under a heading per day.

use std::ops::Range;

use gpui::{
    AnyElement, Context, FontWeight, IntoElement, MouseButton, MouseDownEvent, Window, div,
    prelude::*, px, rgb, uniform_list,
};
use gpui_component::scroll::ScrollableElement;

use super::{
    DISPLAY_SIZE, Desktop, Glyph, PAGE_PAD, artwork, banner, color, day_label, labels,
    menu::{self, Host},
    page_title, panel_empty, song_menu,
};
use crate::{history::HistoryRow, library::title};

const ROW_HEIGHT: f32 = 52.0;
const THUMB_SIZE: f32 = 36.0;
const OUTCOME_WIDTH: f32 = 72.0;
const TIME_WIDTH: f32 = 52.0;

pub fn render(app: &Desktop, cx: &Context<Desktop>) -> AnyElement {
    let rows = app.history_log.listens.as_ref();
    div()
        .flex_1()
        .min_w_0()
        .min_h_0()
        .flex()
        .flex_col()
        .child(
            div()
                .flex_none()
                .px(px(PAGE_PAD))
                .pt_2()
                .pb_4()
                .child(page_title(labels::HISTORY, DISPLAY_SIZE)),
        )
        .when_some(app.library_error.clone(), |page, error| {
            page.child(banner(error).mx(px(PAGE_PAD)).mb_2())
        })
        .child(div().flex_1().min_h_0().relative().map(|body| {
            match rows {
                // Reading takes a moment at most, so nothing flashes up in the meantime.
                None => body,
                Some(rows) if rows.is_empty() => {
                    body.child(panel_empty(Glyph::History, labels::HISTORY_EMPTY))
                }
                Some(rows) => body
                    .child(
                        uniform_list(
                            "listens",
                            rows.len(),
                            cx.processor(|app, range: Range<usize>, window, cx| {
                                range
                                    .filter_map(|index| row(app, index, window, cx))
                                    .collect()
                            }),
                        )
                        .size_full()
                        .px(px(PAGE_PAD - 12.0))
                        .pb_6()
                        .track_scroll(app.listens_scroll.clone()),
                    )
                    .vertical_scrollbar(&app.listens_scroll),
            }
        }))
        .into_any_element()
}

fn row(
    app: &mut Desktop,
    index: usize,
    window: &mut Window,
    cx: &mut Context<Desktop>,
) -> Option<AnyElement> {
    let row = div().w_full().h(px(ROW_HEIGHT)).px_3().flex();
    let (listen, track) = match app.history_log.listens.as_ref()?.get(index)? {
        HistoryRow::Day(day) => {
            return Some(
                row.items_end()
                    .pb_2()
                    .font_weight(FontWeight::BOLD)
                    .child(day_label(day).to_owned())
                    .into_any_element(),
            );
        }
        HistoryRow::Listen { listen, track } => (listen, track.as_deref()),
    };
    let cover = track.and_then(|track| app.artwork.get(track, false, window, cx));
    let name = track.map_or(listen.filename.as_str(), title).to_owned();
    let row = row
        .id(index)
        .items_center()
        .gap_3()
        .rounded_lg()
        .text_sm()
        .text_color(rgb(color::MUTED))
        .child(artwork(cover, THUMB_SIZE, Glyph::Music))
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
                        .font_weight(FontWeight::MEDIUM)
                        .text_color(rgb(if track.is_some() {
                            color::TEXT
                        } else {
                            color::DIM
                        }))
                        .child(name),
                )
                .children(track.map(|track| {
                    div()
                        .line_clamp(1)
                        .text_ellipsis()
                        .text_xs()
                        .child(track.artist.clone())
                })),
        )
        .child(
            div()
                .w(px(OUTCOME_WIDTH))
                .flex_none()
                .text_right()
                .text_xs()
                .text_color(rgb(if listen.skipped {
                    color::DIM
                } else {
                    color::accent_text()
                }))
                .child(if listen.skipped {
                    labels::HISTORY_SKIPPED
                } else {
                    labels::HISTORY_LISTENED
                }),
        )
        .child(
            div()
                .w(px(TIME_WIDTH))
                .flex_none()
                .text_right()
                .child(listen.at.time.clone()),
        );
    let Some(track) = track.cloned() else {
        return Some(row.into_any_element());
    };
    let menu_track = track.clone();
    Some(
        row.cursor_pointer()
            .hover(|row| row.bg(rgb(color::surface())))
            .active(|row| row.bg(rgb(color::raised())))
            .on_click(cx.listener(move |app, _, window, cx| {
                app.play_library_track(track.clone(), window, cx)
            }))
            .on_mouse_down(
                MouseButton::Right,
                cx.listener(move |app, event: &MouseDownEvent, _, cx| {
                    let entries = song_menu::entries(app, &menu_track, false);
                    app.open_menu(Host::Pointer(event.position), menu::WIDTH, entries, cx);
                }),
            )
            .into_any_element(),
    )
}
