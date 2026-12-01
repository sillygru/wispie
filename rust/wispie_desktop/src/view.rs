use std::{ops::Range, time::Duration};

use gpui::{
    Context, Focusable, FontWeight, IntoElement, ObjectFit, Window, div, img, prelude::*, px, rgb,
    uniform_list,
};
use gpui_component::{
    Disableable, Selectable,
    button::{Button, ButtonVariants},
    input::Input,
    scroll::ScrollableElement,
    slider::Slider,
};
use wispie_core::LibraryTrack;

use super::{Desktop, FocusSearch, OpenFolder, Page, Refresh, TogglePlayback, labels};
use crate::library::{local_path, title};

pub(crate) mod color {
    pub const CANVAS: u32 = 0x16181c;
    pub const SIDEBAR: u32 = 0x20232a;
    pub const SURFACE: u32 = 0x252831;
    pub const HOVER: u32 = 0x30353f;
    pub const SELECTED: u32 = 0x3b3540;
    pub const TEXT: u32 = 0xf6f3ee;
    pub const MUTED: u32 = 0xb7bac6;
    pub const APRICOT: u32 = 0xffb092;
    pub const INK: u32 = 0x331e29;
    pub const VINYL: u32 = 0x482f3a;
}

const ROW_HEIGHT: f32 = 46.0;
const SIDEBAR_WIDTH: f32 = 192.0;
const PLAYER_WIDTH: f32 = 248.0;
const TIME_WIDTH: f32 = 52.0;
const FAVORITE_WIDTH: f32 = 108.0;

pub fn render(app: &Desktop, window: &Window, cx: &Context<Desktop>) -> impl IntoElement {
    div()
        .key_context("WispiePlayer")
        .track_focus(&app.focus)
        .on_action(cx.listener(|app, _: &TogglePlayback, window, cx| app.toggle(window, cx)))
        .on_action(cx.listener(|app, _: &FocusSearch, window, cx| {
            app.search.focus_handle(cx).focus(window);
        }))
        .on_action(cx.listener(|app, _: &OpenFolder, _, cx| app.open_folder(cx)))
        .on_action(cx.listener(|app, _: &Refresh, _, cx| app.refresh(cx)))
        .size_full()
        .bg(rgb(color::CANVAS))
        .text_color(rgb(color::TEXT))
        .text_size(px(14.0))
        .flex()
        .flex_col()
        .child(
            div()
                .flex()
                .flex_1()
                .min_h_0()
                .child(sidebar(app, cx))
                .child(catalog(app, cx))
                .when(window.viewport_size().width >= px(990.0), |layout| {
                    layout.child(now_playing(app, cx))
                }),
        )
        .when_some(
            app.playback
                .error
                .clone()
                .or_else(|| app.settings_error.clone()),
            |layout, error| {
                layout.child(
                    div()
                        .px_5()
                        .py_2()
                        .bg(rgb(color::SELECTED))
                        .text_color(rgb(color::APRICOT))
                        .truncate()
                        .child(error),
                )
            },
        )
        .child(transport(app, cx))
}

fn sidebar(app: &Desktop, cx: &Context<Desktop>) -> impl IntoElement {
    div()
        .w(px(SIDEBAR_WIDTH))
        .flex_none()
        .flex()
        .flex_col()
        .bg(rgb(color::SIDEBAR))
        .p_4()
        .gap_4()
        .child(
            div()
                .px_2()
                .py_2()
                .text_size(px(27.0))
                .font_weight(FontWeight::BOLD)
                .text_color(rgb(color::APRICOT))
                .child(labels::APP_NAME),
        )
        .child(
            div()
                .id("navigation")
                .flex()
                .flex_col()
                .flex_1()
                .min_h_0()
                .gap_1()
                .child(nav(app, Page::Library, labels::ALL_TRACKS, cx))
                .child(nav(app, Page::Favorites, labels::FAVORITES, cx))
                .when(app.folder.is_some() || app.page == Page::Folder, |list| {
                    list.child(nav(app, Page::Folder, labels::FOLDER, cx))
                })
                .when(!app.saved.folders.is_empty(), |list| {
                    list.child(section_label(labels::MUSIC_FOLDERS).px_2().pt_5().pb_1())
                })
                .children(app.saved.folders.iter().map(|folder| {
                    let name = folder.path.file_name().unwrap_or(folder.path.as_os_str());
                    nav(
                        app,
                        Page::MusicFolder(folder.path.clone()),
                        &name.to_string_lossy(),
                        cx,
                    )
                }))
                .when(!app.saved.playlists.is_empty(), |list| {
                    list.child(section_label(labels::PLAYLISTS).px_2().pt_5().pb_1())
                })
                .children(app.saved.playlists.iter().map(|playlist| {
                    nav(app, Page::Playlist(playlist.id.clone()), &playlist.name, cx)
                }))
                .overflow_y_scrollbar(),
        )
        .child(
            div()
                .flex()
                .flex_col()
                .gap_2()
                .child(
                    Button::new("open-folder")
                        .ghost()
                        .label(labels::OPEN_FOLDER)
                        .disabled(app.loading_folder || app.loading_library)
                        .on_click(cx.listener(|app, _, _, cx| app.open_folder(cx))),
                )
                .child(
                    Button::new("refresh")
                        .ghost()
                        .label(labels::RELOAD)
                        .disabled(app.loading_library || app.loading_folder)
                        .on_click(cx.listener(|app, _, _, cx| app.refresh(cx))),
                ),
        )
}

fn nav(app: &Desktop, page: Page, name: &str, cx: &Context<Desktop>) -> impl IntoElement + use<> {
    let id = match &page {
        Page::Library => "all-tracks".into(),
        Page::Favorites => "favorites".into(),
        Page::Folder => "folder".into(),
        Page::MusicFolder(path) => format!("music-folder-{}", path.display()),
        Page::Playlist(id) => format!("playlist-{id}"),
    };
    let selected = app.page == page;
    Button::new(gpui::SharedString::from(id))
        .ghost()
        .selected(selected)
        .w_full()
        .justify_start()
        .text_size(px(14.0))
        .child(div().w_full().truncate().child(name.to_owned()))
        .on_click(cx.listener(move |app, _, window, cx| app.navigate(page.clone(), window, cx)))
}

fn catalog(app: &Desktop, cx: &Context<Desktop>) -> impl IntoElement {
    let title = match &app.page {
        Page::Library => labels::LIBRARY,
        Page::Favorites => labels::FAVORITES,
        Page::Playlist(id) => app
            .saved
            .playlists
            .iter()
            .find(|playlist| &playlist.id == id)
            .map_or(labels::PLAYLISTS, |playlist| playlist.name.as_str()),
        Page::Folder => app
            .folder
            .as_ref()
            .and_then(|(path, _)| path.file_name()?.to_str())
            .unwrap_or(labels::FOLDER),
        Page::MusicFolder(path) => path
            .file_name()
            .and_then(|name| name.to_str())
            .unwrap_or(labels::FOLDER),
    };
    let error = match &app.page {
        Page::Folder => app.folder_error.clone(),
        _ => app
            .music_folder()
            .and_then(|folder| folder.error.as_ref())
            .map(|error| format!("{} {error}", labels::FOLDER_ERROR))
            .or_else(|| app.library_error.clone()),
    };
    let empty = if (app.page == Page::Folder && app.loading_folder)
        || (app.page != Page::Folder && app.loading_library)
    {
        labels::LOADING
    } else if app.page == Page::Library && app.saved.tracks.is_empty() {
        labels::NO_LIBRARY
    } else if !app.search.read(cx).value().trim().is_empty() {
        labels::NO_RESULTS
    } else {
        labels::NO_TRACKS
    };

    div()
        .flex()
        .flex_col()
        .flex_1()
        .min_w_0()
        .min_h_0()
        .px_6()
        .pt_5()
        .child(
            div()
                .flex()
                .items_center()
                .justify_between()
                .gap_4()
                .pb_5()
                .child(
                    div()
                        .flex_1()
                        .min_w_0()
                        .text_size(px(34.0))
                        .font_weight(FontWeight::BOLD)
                        .truncate()
                        .child(title.to_owned()),
                )
                .child(
                    div()
                        .w(px(230.0))
                        .flex_none()
                        .rounded_md()
                        .bg(rgb(color::SURFACE))
                        .child(Input::new(&app.search).appearance(false)),
                ),
        )
        .when_some(error, |layout, error| {
            layout.child(div().pb_3().text_color(rgb(color::APRICOT)).child(error))
        })
        .when(app.visible.is_empty(), |layout| {
            layout.child(
                div()
                    .flex_1()
                    .flex()
                    .items_center()
                    .justify_center()
                    .p_6()
                    .text_center()
                    .text_color(rgb(color::MUTED))
                    .child(empty),
            )
        })
        .when(!app.visible.is_empty(), |layout| {
            layout
                .child(
                    track_columns(labels::TRACK, labels::ARTIST, labels::ALBUM, labels::TIME)
                        .when(app.page != Page::Folder, |row| {
                            row.child(div().w(px(FAVORITE_WIDTH)).flex_none())
                        })
                        .h(px(34.0))
                        .text_size(px(12.0))
                        .font_weight(FontWeight::SEMIBOLD)
                        .bg(rgb(color::SURFACE))
                        .rounded_md(),
                )
                .child(
                    div()
                        .relative()
                        .flex_1()
                        .min_h_0()
                        .child(
                            uniform_list(
                                "tracks",
                                app.visible.len(),
                                cx.processor(|app, range: Range<usize>, _, cx| {
                                    range.map(|index| track_row(app, index, cx)).collect()
                                }),
                            )
                            .size_full()
                            .track_scroll(app.scroll.clone()),
                        )
                        .vertical_scrollbar(&app.scroll),
                )
                .child(
                    div()
                        .py_2()
                        .text_xs()
                        .text_color(rgb(color::MUTED))
                        .child(track_count(app.visible.len())),
                )
        })
}

fn track_count(count: usize) -> String {
    if count == 1 {
        labels::TRACK_COUNT_ONE.to_owned()
    } else {
        labels::TRACKS_COUNT.replace("{count}", &count.to_string())
    }
}

fn track_columns(title: &str, artist: &str, album: &str, time: &str) -> gpui::Div {
    div()
        .w_full()
        .flex()
        .items_center()
        .gap_3()
        .px_3()
        .child(div().min_w_0().flex_1().truncate().child(title.to_owned()))
        .child(
            div()
                .w(gpui::relative(0.23))
                .min_w_0()
                .truncate()
                .text_color(rgb(color::MUTED))
                .child(artist.to_owned()),
        )
        .child(
            div()
                .w(gpui::relative(0.21))
                .min_w_0()
                .truncate()
                .text_color(rgb(color::MUTED))
                .child(album.to_owned()),
        )
        .child(
            div()
                .w(px(TIME_WIDTH))
                .flex_none()
                .text_right()
                .text_color(rgb(color::MUTED))
                .child(time.to_owned()),
        )
}

fn track_row(app: &Desktop, index: usize, cx: &Context<Desktop>) -> impl IntoElement + use<> {
    let track_index = app.visible[index];
    let track = &app.catalog().tracks[track_index];
    let favorite = app.saved.favorites.binary_search(&track_index).is_ok();
    let playing = app
        .playback
        .current()
        .is_some_and(|current| current.path == track.path);
    let time = track
        .duration_ms
        .and_then(|ms| u64::try_from(ms).ok())
        .map(|ms| time_label(Duration::from_millis(ms)))
        .unwrap_or_default();
    track_columns(title(track), &track.artist, &track.album, &time)
        .when(app.page != Page::Folder, |row| {
            row.child(
                div()
                    .w(px(FAVORITE_WIDTH))
                    .flex_none()
                    .flex()
                    .justify_end()
                    .child(
                        Button::new("favorite")
                            .ghost()
                            .selected(favorite)
                            .label(if favorite {
                                labels::UNFAVORITE
                            } else {
                                labels::FAVORITE
                            })
                            .disabled(app.loading_library)
                            .on_click(cx.listener(move |app, _, _, cx| {
                                cx.stop_propagation();
                                app.set_favorite(track_index, !favorite, cx);
                            })),
                    ),
            )
        })
        .h(px(ROW_HEIGHT))
        .rounded_md()
        .id(index)
        .when(playing, |row| {
            row.bg(rgb(color::SELECTED)).text_color(rgb(color::APRICOT))
        })
        .cursor_pointer()
        .hover(|row| row.bg(rgb(color::HOVER)))
        .on_click(cx.listener(move |app, _, window, cx| app.play_visible(index, window, cx)))
}

fn now_playing(app: &Desktop, cx: &Context<Desktop>) -> impl IntoElement {
    let track = app.playback.current();
    let queue_start = app.playback.current.map_or(0, |index| index + 1);
    div()
        .w(px(PLAYER_WIDTH))
        .flex_none()
        .flex()
        .flex_col()
        .bg(rgb(color::SIDEBAR))
        .p_4()
        .gap_4()
        .child(
            div()
                .rounded_lg()
                .bg(rgb(color::APRICOT))
                .text_color(rgb(color::INK))
                .p_4()
                .flex()
                .flex_col()
                .gap_3()
                .child(section_label(labels::NOW_PLAYING))
                .child(artwork(track))
                .child(
                    div()
                        .w_full()
                        .text_size(px(18.0))
                        .font_weight(FontWeight::BOLD)
                        .truncate()
                        .child(track.map_or(labels::NOTHING_PLAYING, title).to_owned()),
                )
                .child(
                    div()
                        .text_sm()
                        .when_some(track, |label, track| {
                            label.truncate().child(track.artist.clone())
                        })
                        .when(track.is_none(), |label| label.child(labels::PICK_TRACK)),
                ),
        )
        .child(section_label(labels::QUEUE))
        .when(queue_start >= app.playback.queue.len(), |panel| {
            panel.child(
                div()
                    .text_sm()
                    .text_color(rgb(color::MUTED))
                    .child(labels::QUEUE_EMPTY),
            )
        })
        .when(queue_start < app.playback.queue.len(), |panel| {
            panel.child(
                uniform_list(
                    "queue",
                    app.playback.queue.len() - queue_start,
                    cx.processor(move |app, range: Range<usize>, _, cx| {
                        range
                            .filter_map(|row| {
                                let index = queue_start + row;
                                let track = app.playback.queue.get(index)?;
                                Some(
                                    div()
                                        .id(row)
                                        .h(px(ROW_HEIGHT))
                                        .rounded_md()
                                        .flex()
                                        .flex_col()
                                        .justify_center()
                                        .px_2()
                                        .cursor_pointer()
                                        .hover(|row| row.bg(rgb(color::HOVER)))
                                        .child(div().truncate().child(title(track).to_owned()))
                                        .child(
                                            div()
                                                .truncate()
                                                .text_xs()
                                                .text_color(rgb(color::MUTED))
                                                .child(track.artist.clone()),
                                        )
                                        .on_click(cx.listener(move |app, _, window, cx| {
                                            app.playback.start(index);
                                            app.tick(window, cx);
                                            cx.notify();
                                        })),
                                )
                            })
                            .collect()
                    }),
                )
                .flex_1()
                .min_h_0(),
            )
        })
}

fn artwork(track: Option<&LibraryTrack>) -> gpui::Div {
    let path = track
        .and_then(|track| track.cover.as_deref())
        .and_then(local_path)
        .filter(|path| path.is_file());
    div()
        .size(px(184.0))
        .rounded_md()
        .overflow_hidden()
        .bg(rgb(color::INK))
        .flex()
        .items_center()
        .justify_center()
        .map(|art| {
            if let Some(path) = path {
                art.child(img(path).size_full().object_fit(ObjectFit::Cover))
            } else {
                art.child(
                    div()
                        .size(px(136.0))
                        .rounded_full()
                        .bg(rgb(color::VINYL))
                        .flex()
                        .items_center()
                        .justify_center()
                        .child(div().size(px(46.0)).rounded_full().bg(rgb(color::APRICOT))),
                )
            }
        })
}

fn section_label(text: &'static str) -> gpui::Div {
    div()
        .text_xs()
        .font_weight(FontWeight::SEMIBOLD)
        .child(text)
}

fn transport(app: &Desktop, cx: &Context<Desktop>) -> impl IntoElement {
    let playback = &app.playback;
    let audio = &playback.audio;
    let current = playback.current();
    let playing = playback.playing();
    div()
        .flex_none()
        .flex()
        .items_center()
        .gap_5()
        .px_5()
        .py_3()
        .bg(rgb(color::SURFACE))
        .child(
            div()
                .w(px(170.0))
                .flex_none()
                .child(
                    div()
                        .truncate()
                        .font_weight(FontWeight::SEMIBOLD)
                        .child(current.map_or(labels::NOTHING_PLAYING, title).to_owned()),
                )
                .when_some(current, |label, track| {
                    label.child(
                        div()
                            .truncate()
                            .text_xs()
                            .text_color(rgb(color::MUTED))
                            .child(track.artist.clone()),
                    )
                }),
        )
        .child(
            div()
                .flex()
                .items_center()
                .gap_1()
                .flex_none()
                .child(
                    Button::new("previous")
                        .ghost()
                        .label(labels::PREVIOUS)
                        .disabled(!playback.current.is_some_and(|index| index > 0))
                        .on_click(cx.listener(|app, _, window, cx| app.previous(window, cx))),
                )
                .child(
                    Button::new("play-pause")
                        .primary()
                        .w(px(72.0))
                        .label(if playing { labels::PAUSE } else { labels::PLAY })
                        .disabled(audio.player.is_none() && app.visible.is_empty())
                        .on_click(cx.listener(|app, _, window, cx| app.toggle(window, cx))),
                )
                .child(
                    Button::new("next")
                        .ghost()
                        .label(labels::NEXT)
                        .disabled(
                            !playback
                                .current
                                .is_some_and(|index| index + 1 < playback.queue.len()),
                        )
                        .on_click(cx.listener(|app, _, window, cx| app.next(window, cx))),
                ),
        )
        .child(
            div()
                .min_w_0()
                .flex_1()
                .items_center()
                .flex()
                .gap_2()
                .text_xs()
                .text_color(rgb(color::MUTED))
                .child(time_label(audio.position()))
                .child(
                    div().flex_1().min_w_0().child(
                        Slider::new(&app.seek)
                            .disabled(audio.player.is_none() || audio.duration.is_none()),
                    ),
                )
                .child(audio.duration.map(time_label).unwrap_or_default()),
        )
        .child(
            div()
                .w(px(112.0))
                .flex_none()
                .text_xs()
                .text_color(rgb(color::MUTED))
                .child(labels::VOLUME)
                .child(Slider::new(&app.volume)),
        )
}

fn time_label(duration: Duration) -> String {
    let secs = duration.as_secs();
    if secs >= 3600 {
        format!("{}:{:02}:{:02}", secs / 3600, secs / 60 % 60, secs % 60)
    } else {
        format!("{}:{:02}", secs / 60, secs % 60)
    }
}
