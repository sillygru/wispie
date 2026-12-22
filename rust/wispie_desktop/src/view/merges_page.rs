//! Songs merged as versions of one another, then songs that look like they could be.

use std::ops::Range;

use gpui::{
    AnyElement, Context, FontWeight, IntoElement, MouseButton, MouseDownEvent, SharedString,
    Window, div, prelude::*, px, rgb, uniform_list,
};
use gpui_component::scroll::ScrollableElement;
use wispie_core::LibraryTrack;

use super::{
    DISPLAY_SIZE, Desktop, Glyph, PAGE_PAD, SECTION_SIZE, artwork, banner, color, icon_button,
    labels,
    menu::{self, Host},
    page_title, panel_empty, song_menu,
};
use crate::{library::title, merges::MergeRow};

const ROW_HEIGHT: f32 = 52.0;
const THUMB_SIZE: f32 = 36.0;

pub fn render(app: &Desktop, cx: &Context<Desktop>) -> AnyElement {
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
                .flex()
                .flex_col()
                .gap_2()
                .child(page_title(labels::MERGED_TRACKS, DISPLAY_SIZE))
                .child(
                    div()
                        .text_sm()
                        .text_color(rgb(color::MUTED))
                        .child(labels::MERGED_TRACKS_DESCRIPTION),
                ),
        )
        .when_some(app.library_error.clone(), |page, error| {
            page.child(banner(error).mx(px(PAGE_PAD)).mb_2())
        })
        .child(div().flex_1().min_h_0().relative().map(|body| {
            match app.merges.rows.as_ref() {
                None => body.child(panel_empty(Glyph::Merge, labels::MERGES_LOADING)),
                Some(rows) if rows.is_empty() => {
                    body.child(panel_empty(Glyph::Merge, labels::MERGES_EMPTY))
                }
                Some(rows) => body
                    .child(
                        uniform_list(
                            "merges",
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
                        .track_scroll(app.merges_scroll.clone()),
                    )
                    .vertical_scrollbar(&app.merges_scroll),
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
    let editable = app.can_edit_library();
    Some(match app.merges.rows.as_ref()?.get(index)? {
        MergeRow::Merged => section(labels::MERGED_GROUPS).into_any_element(),
        MergeRow::Suggestions { count } => {
            let message: SharedString = labels::MERGE_ALL_WARNING
                .replace("{count}", &count.to_string())
                .into();
            section(labels::MERGE_SUGGESTIONS)
                .child(
                    action(index, labels::MERGE_ALL, editable).when(editable, |button| {
                        button.on_click(cx.listener(move |_, _, window, cx| {
                            song_menu::Confirm {
                                action: labels::MERGE_ALL,
                                danger: false,
                                message: message.clone(),
                                detail: None,
                            }
                            .open(
                                |app, cx| app.merge_tracks(app.merges.suggested(), cx),
                                window,
                                cx,
                            );
                        }))
                    }),
                )
                .into_any_element()
        }
        MergeRow::Group { title, filenames } => {
            let filenames = filenames.clone();
            heading(title.clone())
                .child(
                    action(index, labels::UNMERGE_ALL, editable).when(editable, |button| {
                        button.on_click(cx.listener(move |app, _, _, cx| {
                            app.unmerge_tracks(filenames.clone(), cx);
                        }))
                    }),
                )
                .into_any_element()
        }
        MergeRow::Suggestion { title, filenames } => {
            let filenames = filenames.clone();
            heading(title.clone())
                .child(
                    action(index, labels::MERGE, editable).when(editable, |button| {
                        button.on_click(cx.listener(move |app, _, _, cx| {
                            app.merge_tracks(vec![filenames.clone()], cx);
                        }))
                    }),
                )
                .into_any_element()
        }
        MergeRow::Candidate(track) => {
            let track = (**track).clone();
            song(app, index, &track.filename, Some(&track), window, cx).into_any_element()
        }
        MergeRow::Version {
            group,
            filename,
            preferred,
            track,
        } => {
            let (group, filename, preferred) = (group.clone(), filename.clone(), *preferred);
            let track = track.as_deref().cloned();
            let choice = (!preferred).then(|| filename.clone());
            let removed = filename.clone();
            let (star, tooltip) = if preferred {
                (Glyph::StarFilled, labels::STOP_PREFERRING_VERSION)
            } else {
                (Glyph::Star, labels::PREFER_VERSION)
            };
            song(app, index, &filename, track.as_ref(), window, cx)
                .child(
                    icon_button("prefer-version", star, tooltip)
                        .when(preferred, |button| {
                            button.text_color(rgb(color::accent_text()))
                        })
                        .on_click(cx.listener(move |app, _, _, cx| {
                            cx.stop_propagation();
                            app.prefer_version(group.clone(), choice.clone(), cx)
                        })),
                )
                .child(
                    icon_button("unmerge-version", Glyph::Close, labels::UNMERGE).on_click(
                        cx.listener(move |app, _, _, cx| {
                            cx.stop_propagation();
                            app.unmerge_tracks(vec![removed.clone()], cx);
                        }),
                    ),
                )
                .into_any_element()
        }
    })
}

fn line() -> gpui::Div {
    div()
        .w_full()
        .h(px(ROW_HEIGHT))
        .px_3()
        .flex()
        .items_center()
        .gap_3()
}

fn section(text: &'static str) -> gpui::Div {
    line().child(
        div()
            .flex_1()
            .text_size(px(SECTION_SIZE))
            .font_weight(FontWeight::BOLD)
            .child(text),
    )
}

fn heading(text: String) -> gpui::Div {
    line().child(
        div()
            .flex_1()
            .min_w_0()
            .line_clamp(1)
            .text_ellipsis()
            .font_weight(FontWeight::SEMIBOLD)
            .child(text),
    )
}

fn action(index: usize, label: &'static str, enabled: bool) -> gpui::Stateful<gpui::Div> {
    div()
        .id(("merge-action", index))
        .flex_none()
        .px_3()
        .py_1()
        .rounded_full()
        .text_sm()
        .font_weight(FontWeight::MEDIUM)
        .bg(rgb(color::surface()))
        .child(label)
        .map(|button| {
            if enabled {
                button
                    .cursor_pointer()
                    .hover(|button| button.bg(rgb(color::raised())))
            } else {
                button.opacity(0.5)
            }
        })
}

fn song(
    app: &mut Desktop,
    index: usize,
    filename: &str,
    track: Option<&LibraryTrack>,
    window: &mut Window,
    cx: &mut Context<Desktop>,
) -> gpui::Stateful<gpui::Div> {
    let cover = track.and_then(|track| app.artwork.get(track, false, window, cx));
    let detail = track.map_or(labels::MISSING_TRACK.to_owned(), |track| {
        super::meta_line(&[&track.artist, &track.album])
    });
    let row = line()
        .id(index)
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
                        .child(track.map_or(filename, title).to_owned()),
                )
                .child(div().line_clamp(1).text_ellipsis().text_xs().child(detail)),
        );
    let Some(track) = track.cloned() else {
        return row;
    };
    let menu_track = track.clone();
    row.cursor_pointer()
        .hover(|row| row.bg(rgb(color::surface())))
        .active(|row| row.bg(rgb(color::raised())))
        .on_click(
            cx.listener(move |app, _, window, cx| {
                app.play_library_track(track.clone(), window, cx)
            }),
        )
        .on_mouse_down(
            MouseButton::Right,
            cx.listener(move |app, event: &MouseDownEvent, _, cx| {
                let entries = song_menu::entries(app, &menu_track, false);
                app.open_menu(Host::Pointer(event.position), menu::WIDTH, entries, cx);
            }),
        )
}
