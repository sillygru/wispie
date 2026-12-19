use gpui::{
    AnyElement, Context, FontWeight, IntoElement, SharedString, canvas, div, prelude::*, px, rgb,
};
use gpui_component::{Disableable, scroll::ScrollableElement, slider::Slider, switch::Switch};

use super::{
    DISPLAY_SIZE, Desktop, Glyph, PAGE_PAD, color, glyph, icon_button, labels, page_title,
    pill_button, section_title,
};
use crate::{settings::PlaylistPlace, shuffle::DISCOVERY_DIVISIONS};

const SETTINGS_MAX_WIDTH: f32 = 760.0;
const ROW_GAP: f32 = 2.0;
const FOLDER_TILE: f32 = 36.0;
/// One column per place a playlist can show, so the switches line up under their captions.
const PLACE_COLUMN: f32 = 72.0;

pub fn render(app: &Desktop, cx: &Context<Desktop>) -> impl IntoElement {
    div()
        .relative()
        .flex_1()
        .min_w_0()
        .min_h_0()
        .child(
            div()
                .id("settings-page")
                .size_full()
                .overflow_y_scroll()
                .track_scroll(&app.settings_scroll)
                .px(px(PAGE_PAD))
                .pt_4()
                .pb_10()
                .child(
                    div()
                        .w_full()
                        .max_w(px(SETTINGS_MAX_WIDTH))
                        .flex()
                        .flex_col()
                        .gap_10()
                        .child(page_title(labels::SETTINGS, DISPLAY_SIZE))
                        .when_some(app.library_error.clone(), |page, error| {
                            page.child(super::banner(error))
                        })
                        .child(section(labels::SMART_SHUFFLE, shuffle_rows(app, cx)))
                        .child(section(labels::LYRICS, vec![lyrics_row(app, cx)]))
                        .child(section(labels::SIDEBAR_AND_HOME, visibility_rows(app, cx)))
                        .child(section(labels::LIBRARY, library_rows(app, cx))),
                ),
        )
        .vertical_scrollbar(&app.settings_scroll)
}

/// A heading over rows that read as one block; the hairline gaps between rows are the
/// canvas showing through, not drawn lines.
fn section(title: &'static str, rows: Vec<AnyElement>) -> gpui::Div {
    div()
        .flex()
        .flex_col()
        .gap_4()
        .child(section_title(title))
        .child(
            div()
                .flex()
                .flex_col()
                .gap(px(ROW_GAP))
                .rounded_xl()
                .overflow_hidden()
                .children(rows),
        )
}

fn row() -> gpui::Div {
    div().px_5().py_4().bg(rgb(color::sidebar()))
}

/// A setting's name and explanation on the left, its control on the right.
fn setting(
    title: &'static str,
    description: &'static str,
    control: impl IntoElement,
) -> AnyElement {
    row()
        .flex()
        .items_center()
        .gap_8()
        .child(
            div()
                .flex_1()
                .min_w_0()
                .flex()
                .flex_col()
                .gap_1()
                .child(div().font_weight(FontWeight::SEMIBOLD).child(title))
                .child(
                    div()
                        .text_sm()
                        .text_color(rgb(color::MUTED))
                        .child(description),
                ),
        )
        .child(div().flex_none().child(control))
        .into_any_element()
}

fn shuffle_rows(app: &Desktop, cx: &Context<Desktop>) -> Vec<AnyElement> {
    let settings = app.shuffle.settings;
    vec![
        row()
            .flex()
            .flex_col()
            .gap_3()
            .child(
                div()
                    .font_weight(FontWeight::SEMIBOLD)
                    .child(labels::SHUFFLE_DISCOVERY),
            )
            .child(discovery_slider(app))
            .child(
                div()
                    .flex()
                    .justify_between()
                    .text_sm()
                    .text_color(rgb(color::MUTED))
                    .child(labels::SHUFFLE_FAMILIAR)
                    .child(labels::SHUFFLE_DISCOVER),
            )
            .into_any_element(),
        setting(
            labels::SHUFFLE_RECENT,
            labels::SHUFFLE_RECENT_DESCRIPTION,
            Switch::new("shuffle-recent")
                .checked(settings.anti_repeat_enabled)
                .on_click(cx.listener(|app, checked: &bool, _, cx| {
                    app.shuffle.settings.anti_repeat_enabled = *checked;
                    app.commit_shuffle_settings(cx);
                })),
        ),
        setting(
            labels::SHUFFLE_SPACING,
            labels::SHUFFLE_SPACING_DESCRIPTION,
            Switch::new("shuffle-spacing")
                .checked(settings.streak_breaker_enabled)
                .on_click(cx.listener(|app, checked: &bool, _, cx| {
                    app.shuffle.settings.streak_breaker_enabled = *checked;
                    app.commit_shuffle_settings(cx);
                })),
        ),
    ]
}

fn lyrics_row(app: &Desktop, cx: &Context<Desktop>) -> AnyElement {
    setting(
        labels::SIMULATE_WORD_LYRICS,
        labels::SIMULATE_WORD_LYRICS_DESCRIPTION,
        Switch::new("simulate-word-lyrics")
            .checked(app.simulate_word_lyrics)
            .on_click(cx.listener(|app, checked: &bool, window, cx| {
                app.set_simulate_word_lyrics(*checked, window, cx);
            })),
    )
}

fn visibility_rows(app: &Desktop, cx: &Context<Desktop>) -> Vec<AnyElement> {
    let mut rows = vec![setting(
        labels::SHOW_MUSIC_FOLDERS,
        labels::SHOW_MUSIC_FOLDERS_DESCRIPTION,
        Switch::new("sidebar-music-folders")
            .checked(app.sidebar_folders)
            .on_click(cx.listener(|app, checked: &bool, _, cx| {
                app.set_sidebar_folders(*checked, cx);
            })),
    )];
    let automatic: Vec<_> = app
        .saved
        .playlists
        .iter()
        .filter(|playlist| !playlist.editable)
        .collect();
    let column = || {
        div()
            .w(px(PLACE_COLUMN))
            .flex_none()
            .flex()
            .justify_center()
    };
    let caption = |text: &'static str| {
        column()
            .child(text)
            .text_xs()
            .font_weight(FontWeight::BOLD)
            .text_color(rgb(color::DIM))
    };
    rows.push(
        row()
            .flex()
            .items_center()
            .gap_4()
            .child(
                div()
                    .flex_1()
                    .min_w_0()
                    .flex()
                    .flex_col()
                    .gap_1()
                    .child(
                        div()
                            .font_weight(FontWeight::SEMIBOLD)
                            .child(labels::AUTO_PLAYLISTS),
                    )
                    .child(div().text_sm().text_color(rgb(color::MUTED)).child(
                        if automatic.is_empty() {
                            labels::NO_AUTO_PLAYLISTS
                        } else {
                            labels::AUTO_PLAYLISTS_DESCRIPTION
                        },
                    )),
            )
            .when(!automatic.is_empty(), |row| {
                row.child(caption(labels::SIDEBAR))
                    .child(caption(labels::HOME))
            })
            .into_any_element(),
    );
    for playlist in automatic {
        let switch = |place: PlaylistPlace, hidden: bool| {
            let id = playlist.id.clone();
            let element = match place {
                PlaylistPlace::Sidebar => format!("sidebar-playlist-{id}"),
                PlaylistPlace::Home => format!("home-playlist-{id}"),
            };
            column().child(
                Switch::new(SharedString::from(element))
                    .checked(!hidden)
                    .on_click(cx.listener(move |app, checked: &bool, _, cx| {
                        app.set_playlist_shown(place, &id, *checked, cx);
                    })),
            )
        };
        rows.push(
            row()
                .flex()
                .items_center()
                .gap_4()
                .child(
                    div()
                        .flex_1()
                        .min_w_0()
                        .truncate()
                        .font_weight(FontWeight::MEDIUM)
                        .child(playlist.name.clone()),
                )
                .child(switch(
                    PlaylistPlace::Sidebar,
                    app.sidebar_hidden.contains(&playlist.id),
                ))
                .child(switch(
                    PlaylistPlace::Home,
                    app.home_hidden.contains(&playlist.id),
                ))
                .into_any_element(),
        );
    }
    rows
}

fn library_rows(app: &Desktop, cx: &Context<Desktop>) -> Vec<AnyElement> {
    let busy = app.loading_library || app.loading_folder;
    let mut rows: Vec<AnyElement> = vec![setting(
        labels::SORT_SONGS,
        labels::SORT_SONGS_DESCRIPTION,
        super::tracks_page::sort_menu(app, "settings-sort", cx),
    )];
    if app.saved.folder_roots.is_empty() {
        rows.push(
            row()
                .text_sm()
                .text_color(rgb(color::MUTED))
                .child(labels::NO_MUSIC_FOLDERS)
                .into_any_element(),
        );
    }
    for path in &app.saved.folder_roots {
        let name = path
            .file_name()
            .unwrap_or(path.as_os_str())
            .to_string_lossy()
            .into_owned();
        let remove = path.clone();
        let display = path.display().to_string();
        let issue = app
            .saved
            .folders
            .get(path)
            .and_then(|folder| folder.error.clone());
        rows.push(
            row()
                .id(SharedString::from(display.clone()))
                .flex()
                .items_center()
                .gap_4()
                .child(
                    div()
                        .size(px(FOLDER_TILE))
                        .flex_none()
                        .rounded_lg()
                        .flex()
                        .items_center()
                        .justify_center()
                        .bg(rgb(color::selected()))
                        .child(glyph(Glyph::Folder).text_color(rgb(color::accent_text()))),
                )
                .child(
                    div()
                        .flex_1()
                        .min_w_0()
                        .flex()
                        .flex_col()
                        .gap_0p5()
                        .child(div().font_weight(FontWeight::SEMIBOLD).child(name))
                        .child(div().text_xs().text_color(rgb(color::MUTED)).child(display))
                        .when_some(issue, |text, issue| {
                            text.child(
                                div()
                                    .text_xs()
                                    .text_color(rgb(color::accent_text()))
                                    .child(issue),
                            )
                        }),
                )
                .child(
                    icon_button("remove-folder", Glyph::Remove, labels::REMOVE_FROM_LIBRARY)
                        .disabled(busy)
                        .on_click(
                            cx.listener(move |app, _, _, cx| app.remove_folder(remove.clone(), cx)),
                        ),
                )
                .into_any_element(),
        );
    }
    rows.push(
        row()
            .flex()
            .gap_3()
            .child(
                pill_button(
                    "settings-open-folder",
                    Glyph::FolderAdd,
                    labels::OPEN_FOLDER,
                    true,
                )
                .when(busy, |button| button.opacity(0.5))
                .when(!busy, |button| {
                    button.on_click(cx.listener(|app, _, _, cx| app.open_folder(cx)))
                }),
            )
            .child(
                pill_button("settings-refresh", Glyph::Refresh, labels::RELOAD, false)
                    .when(busy, |button| button.opacity(0.5))
                    .when(!busy, |button| {
                        button.on_click(cx.listener(|app, _, _, cx| app.refresh(cx)))
                    }),
            )
            .into_any_element(),
    );
    rows
}

fn discovery_slider(app: &Desktop) -> gpui::Div {
    let width = app.shuffle.discovery_width.clone();
    div()
        .flex()
        .flex_col()
        .px_2()
        .child(
            div()
                .relative()
                .h_6()
                .flex()
                .child(
                    Slider::new(&app.shuffle.discovery)
                        .bg(rgb(color::accent()))
                        .text_color(rgb(color::accent())),
                )
                .child(
                    canvas(
                        move |bounds, window, _| {
                            // GPUI positions the fill and thumb using the previous layout's width.
                            if width.replace(bounds.size.width) != bounds.size.width {
                                window.request_animation_frame();
                            }
                        },
                        |_, _, _, _| {},
                    )
                    .absolute()
                    .size_full(),
                ),
        )
        .child(
            div()
                .flex()
                .justify_between()
                .children((0..=DISCOVERY_DIVISIONS).map(|_| {
                    div().w_0().flex().justify_center().child(
                        div()
                            .flex_none()
                            .size_1()
                            .rounded_full()
                            .bg(rgb(color::DIM)),
                    )
                })),
        )
}
