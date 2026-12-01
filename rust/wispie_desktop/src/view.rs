mod settings_page;

use std::{ops::Range, path::Path, sync::Arc, time::Duration};

use super::{
    Desktop, FocusSearch, OpenFolder, OpenSettings, Page, Refresh, TogglePlayback, labels,
};
use crate::{icons::Glyph, library::title};
use gpui::{
    AnyElement, Context, Focusable, FontWeight, IntoElement, MouseButton, ObjectFit, RenderImage,
    SharedString, Window, div, img, prelude::*, px, rgb, uniform_list,
};
use gpui_component::{
    Disableable, Selectable, Sizable,
    button::{Button, ButtonVariants},
    input::Input,
    menu::{ContextMenuExt, PopupMenuItem},
    scroll::ScrollableElement,
    slider::Slider,
};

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
    pub const WARM_SURFACE: u32 = 0x3e2d38;
    pub const STRIPE: u32 = 0x1b1e24;
}

const ROW_HEIGHT: f32 = 56.0;
const QUEUE_ROW_HEIGHT: f32 = 48.0;
const TITLE_SIZE: f32 = 34.0;
const BRAND_SIZE: f32 = 24.0;
const CARD_TITLE_SIZE: f32 = 18.0;
const THUMB_SIZE: f32 = 40.0;
const QUEUE_THUMB: f32 = 32.0;
const PLAY_BUTTON: f32 = 44.0;
const COVER_SIZE: f32 = 216.0;
const PLAYER_BREAKPOINT: f32 = 990.0;
const ALBUM_BREAKPOINT: f32 = 870.0;
const TRANSPORT_TRACK_WIDTH: f32 = 208.0;
const VOLUME_WIDTH: f32 = 148.0;
const SEARCH_WIDTH: f32 = 260.0;
const SIDEBAR_WIDTH: f32 = 192.0;
const PLAYER_WIDTH: f32 = 248.0;
const TIME_WIDTH: f32 = 52.0;
const FAVORITE_WIDTH: f32 = 40.0;
const FOLDER_INDENT: f32 = 12.0;
const FOLDER_MAX_INDENT: f32 = 48.0;
const DISCLOSURE_WIDTH: f32 = 24.0;
const ICON_SIZE: f32 = 18.0;

pub fn render(
    app: &mut Desktop,
    window: &mut Window,
    cx: &mut Context<Desktop>,
) -> impl IntoElement {
    app.artwork.prepare(window, cx);
    let width = window.viewport_size().width;
    let player_visible = width >= px(PLAYER_BREAKPOINT);
    let show_album = width >= px(ALBUM_BREAKPOINT);
    let (cover, thumb) = match app.playback.current() {
        Some(track) => (
            player_visible
                .then(|| app.artwork.get(track, true, window, cx))
                .flatten(),
            app.artwork.get(track, false, window, cx),
        ),
        None => (None, None),
    };
    div()
        .key_context("WispiePlayer")
        .track_focus(&app.focus)
        .on_action(cx.listener(|app, _: &TogglePlayback, window, cx| app.toggle(window, cx)))
        .on_action(cx.listener(|app, _: &FocusSearch, window, cx| {
            if app.page == Page::Settings {
                app.navigate(Page::Library, window, cx);
            }
            app.search.focus_handle(cx).focus(window);
        }))
        .on_action(
            cx.listener(|app, _: &OpenSettings, window, cx| {
                app.navigate(Page::Settings, window, cx)
            }),
        )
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
                .when(app.page == Page::Settings, |layout| {
                    layout.child(settings_page::render(app, cx))
                })
                .when(app.page != Page::Settings, |layout| {
                    layout.child(catalog(app, show_album, cx))
                })
                .when(player_visible, |layout| {
                    layout.child(now_playing(app, cover, cx))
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
        .child(transport(app, thumb, cx))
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
                .flex()
                .items_center()
                .gap_2()
                .child(glyph(Glyph::Album))
                .text_size(px(BRAND_SIZE))
                .font_weight(FontWeight::BOLD)
                .text_color(rgb(color::APRICOT))
                .child(labels::APP_NAME),
        )
        .child(
            div()
                .flex_1()
                .min_h_0()
                .relative()
                .child(sidebar_navigation(app, cx))
                .vertical_scrollbar(&app.sidebar_scroll),
        )
        .child(
            div()
                .flex()
                .flex_col()
                .gap_2()
                .child(
                    Button::new("open-folder")
                        .ghost()
                        .justify_start()
                        .icon(glyph(Glyph::FolderAdd))
                        .label(labels::OPEN_FOLDER)
                        .disabled(app.loading_folder || app.loading_library)
                        .on_click(cx.listener(|app, _, _, cx| app.open_folder(cx))),
                )
                .child(
                    Button::new("refresh")
                        .ghost()
                        .justify_start()
                        .icon(glyph(Glyph::Refresh))
                        .label(labels::RELOAD)
                        .disabled(app.loading_library || app.loading_folder)
                        .on_click(cx.listener(|app, _, _, cx| app.refresh(cx))),
                )
                .child(nav(app, Page::Settings, labels::SETTINGS, cx)),
        )
}

fn sidebar_navigation(app: &Desktop, cx: &Context<Desktop>) -> impl IntoElement {
    div()
        .id("navigation")
        .size_full()
        .flex()
        .flex_col()
        .gap_1()
        .track_scroll(&app.sidebar_scroll)
        .overflow_y_scroll()
        .child(nav(app, Page::Library, labels::ALL_TRACKS, cx))
        .child(nav(app, Page::Favorites, labels::FAVORITES, cx))
        .when(app.folder.is_some() || app.page == Page::Folder, |list| {
            list.child(nav(app, Page::Folder, labels::FOLDER, cx))
        })
        .when(!app.saved.folder_roots.is_empty(), |list| {
            list.child(section_label(labels::MUSIC_FOLDERS).px_2().pt_5().pb_1())
        })
        .children(
            app.saved
                .folder_roots
                .iter()
                .map(|path| folder_branch(app, path, 0.0, cx)),
        )
        .when(!app.saved.playlists.is_empty(), |list| {
            list.child(section_label(labels::PLAYLISTS).px_2().pt_5().pb_1())
        })
        .children(
            app.saved
                .playlists
                .iter()
                .map(|playlist| nav(app, Page::Playlist(playlist.id.clone()), &playlist.name, cx)),
        )
}

fn folder_branch(app: &Desktop, path: &Path, indent: f32, cx: &Context<Desktop>) -> AnyElement {
    let folder = &app.saved.folders[path];
    let name = path
        .file_name()
        .unwrap_or(path.as_os_str())
        .to_string_lossy();
    let expanded = app.expanded_folders.contains(path);
    let mut row = div().flex().items_center().pl(px(indent)).flex_none();
    if folder.children.is_empty() {
        row = row.child(div().w(px(DISCLOSURE_WIDTH)).flex_none());
    } else {
        let path = path.to_path_buf();
        row = row.child(
            Button::new("disclosure")
                .ghost()
                .compact()
                .w(px(DISCLOSURE_WIDTH))
                .flex_none()
                .tooltip(if expanded {
                    labels::COLLAPSE_FOLDER
                } else {
                    labels::EXPAND_FOLDER
                })
                .icon(glyph(if expanded {
                    Glyph::ArrowDown
                } else {
                    Glyph::ArrowRight
                }))
                .on_click(cx.listener(move |app, _, _, cx| app.toggle_folder(&path, cx))),
        );
    }

    let remove_path = path.to_path_buf();
    let disabled = app.loading_library || app.loading_folder;
    let app_handle = cx.entity().downgrade();
    let sidebar_scroll = app.sidebar_scroll.clone();
    div()
        .id(SharedString::from(path.to_string_lossy().into_owned()))
        .flex()
        .flex_col()
        .flex_none()
        .child(
            row.child(div().flex_1().min_w_0().child(nav(
                app,
                Page::MusicFolder(path.to_path_buf()),
                &name,
                cx,
            )))
            .context_menu(move |menu, window, _| {
                if !sidebar_scroll.bounds().contains(&window.mouse_position()) {
                    return menu;
                }
                let app_handle = app_handle.clone();
                let remove_path = remove_path.clone();
                menu.item(
                    PopupMenuItem::new(labels::REMOVE_FROM_LIBRARY)
                        .disabled(disabled)
                        .on_click(move |_, _, cx| {
                            let _ = app_handle.update(cx, |app, cx| {
                                app.remove_folder(remove_path.clone(), cx);
                            });
                        }),
                )
            }),
        )
        .when(expanded, |branch| {
            let indent = (indent + FOLDER_INDENT).min(FOLDER_MAX_INDENT);
            branch.children(
                folder
                    .children
                    .iter()
                    .map(|child| folder_branch(app, child, indent, cx)),
            )
        })
        .into_any_element()
}

fn glyph(icon: Glyph) -> gpui_component::Icon {
    icon.icon().size(px(ICON_SIZE))
}

fn icon_button(id: &'static str, icon: Glyph, tooltip: &'static str) -> Button {
    Button::new(id)
        .ghost()
        .compact()
        .icon(glyph(icon))
        .tooltip(tooltip)
}

fn nav(app: &Desktop, page: Page, name: &str, cx: &Context<Desktop>) -> impl IntoElement + use<> {
    let (id, icon) = match &page {
        Page::Library => ("all-tracks".into(), Glyph::Library),
        Page::Favorites => ("favorites".into(), Glyph::Favorite),
        Page::Settings => ("settings".into(), Glyph::Settings),
        Page::Folder => ("folder".into(), Glyph::Folder),
        Page::MusicFolder(path) => (format!("music-folder-{}", path.display()), Glyph::Folder),
        Page::Playlist(id) => (format!("playlist-{id}"), Glyph::Playlist),
    };
    let selected = app.page == page;
    Button::new(gpui::SharedString::from(id))
        .ghost()
        .selected(selected)
        .flex_none()
        .w_full()
        .justify_start()
        .gap_2()
        .when(selected, |row| {
            row.bg(rgb(color::SELECTED)).text_color(rgb(color::APRICOT))
        })
        .child(glyph(icon))
        .child(div().flex_1().min_w_0().truncate().child(name.to_owned()))
        .on_click(cx.listener(move |app, _, window, cx| app.navigate(page.clone(), window, cx)))
}

fn catalog(app: &Desktop, show_album: bool, cx: &Context<Desktop>) -> impl IntoElement {
    let title = match &app.page {
        Page::Library => labels::LIBRARY,
        Page::Settings => labels::SETTINGS,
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
        .py_5()
        .child(
            div()
                .flex()
                .items_center()
                .justify_between()
                .gap_4()
                .pb_5()
                .child(div().flex_1().min_w_0().child(page_title(title)).when(
                    !app.visible.is_empty(),
                    |header| {
                        header.child(
                            div()
                                .text_sm()
                                .text_color(rgb(color::MUTED))
                                .child(track_count(app.visible.len())),
                        )
                    },
                ))
                .child(
                    div()
                        .w(px(SEARCH_WIDTH))
                        .max_w(gpui::relative(0.52))
                        .flex_none()
                        .flex()
                        .items_center()
                        .pl_3()
                        .rounded_lg()
                        .bg(rgb(color::SURFACE))
                        .child(glyph(Glyph::Search).text_color(rgb(color::MUTED)))
                        .child(
                            div()
                                .min_w_0()
                                .flex_1()
                                .child(Input::new(&app.search).appearance(false)),
                        ),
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
                    track_columns(
                        div().truncate().child(labels::TRACK),
                        labels::ARTIST,
                        show_album.then_some(labels::ALBUM),
                        labels::TIME,
                    )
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
                                cx.processor(move |app, range: Range<usize>, window, cx| {
                                    range
                                        .map(|index| track_row(app, index, show_album, window, cx))
                                        .collect()
                                }),
                            )
                            .size_full()
                            .track_scroll(app.scroll.clone()),
                        )
                        .vertical_scrollbar(&app.scroll),
                )
        })
}

fn page_title(title: &str) -> gpui::Div {
    div()
        .text_size(px(TITLE_SIZE))
        .font_weight(FontWeight::BOLD)
        .truncate()
        .child(title.to_owned())
}

fn track_count(count: usize) -> String {
    if count == 1 {
        labels::TRACK_COUNT_ONE.to_owned()
    } else {
        labels::TRACKS_COUNT.replace("{count}", &count.to_string())
    }
}

fn track_columns(
    title: impl IntoElement,
    artist: &str,
    album: Option<&str>,
    time: &str,
) -> gpui::Div {
    div()
        .w_full()
        .flex()
        .items_center()
        .gap_3()
        .px_3()
        .child(div().min_w_0().flex_1().child(title))
        .child(
            div()
                .w(gpui::relative(0.23))
                .min_w_0()
                .truncate()
                .text_color(rgb(color::MUTED))
                .child(artist.to_owned()),
        )
        .when_some(album, |row, album| {
            row.child(
                div()
                    .w(gpui::relative(0.21))
                    .min_w_0()
                    .truncate()
                    .text_color(rgb(color::MUTED))
                    .child(album.to_owned()),
            )
        })
        .child(
            div()
                .w(px(TIME_WIDTH))
                .flex_none()
                .text_right()
                .text_color(rgb(color::MUTED))
                .child(time.to_owned()),
        )
}

fn track_row(
    app: &mut Desktop,
    index: usize,
    show_album: bool,
    window: &mut Window,
    cx: &mut Context<Desktop>,
) -> impl IntoElement + use<> {
    let track_index = app.visible[index];
    let track = if app.page == Page::Folder {
        app.folder
            .as_ref()
            .map_or(&app.saved, |(_, catalog)| catalog)
    } else {
        &app.saved
    };
    let track = &track.tracks[track_index];
    let cover = app.artwork.get(track, false, window, cx);
    let favorite = app.page != Page::Folder && app.saved.is_favorite(track_index);
    let playing = app
        .playback
        .current()
        .is_some_and(|current| current.path == track.path);
    let time = track
        .duration_ms
        .and_then(|ms| u64::try_from(ms).ok())
        .map(|ms| time_label(Duration::from_millis(ms)))
        .unwrap_or_default();
    let track_title = div()
        .flex()
        .min_w_0()
        .items_center()
        .gap_3()
        .child(artwork(cover, THUMB_SIZE, Glyph::Music))
        .child(
            div()
                .min_w_0()
                .truncate()
                .font_weight(FontWeight::MEDIUM)
                .child(title(track).to_owned()),
        );
    track_columns(
        track_title,
        &track.artist,
        show_album.then_some(track.album.as_str()),
        &time,
    )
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
                        .compact()
                        .icon(if favorite {
                            glyph(Glyph::FavoriteFilled).text_color(rgb(color::APRICOT))
                        } else {
                            glyph(Glyph::Favorite).text_color(rgb(color::MUTED))
                        })
                        .tooltip(if favorite {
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
    .rounded_lg()
    .id(index)
    .when(index.is_multiple_of(2), |row| row.bg(rgb(color::STRIPE)))
    .when(playing, |row| {
        row.bg(rgb(color::SELECTED)).text_color(rgb(color::APRICOT))
    })
    .cursor_pointer()
    .hover(|row| row.bg(rgb(color::HOVER)))
    .on_click(cx.listener(move |app, _, window, cx| app.play_visible(index, window, cx)))
}

fn now_playing(
    app: &Desktop,
    cover: Option<Arc<RenderImage>>,
    cx: &Context<Desktop>,
) -> impl IntoElement {
    let track = app.playback.current();
    let queue_start = app.playback.current.map_or(0, |index| index + 1);
    div()
        .w(px(PLAYER_WIDTH))
        .flex_none()
        .flex()
        .flex_col()
        .min_h_0()
        .bg(rgb(color::SIDEBAR))
        .p_4()
        .gap_4()
        .child(
            div()
                .rounded_xl()
                .overflow_hidden()
                .bg(rgb(color::WARM_SURFACE))
                .flex()
                .flex_col()
                .child(
                    section_label(labels::NOW_PLAYING)
                        .p_3()
                        .text_color(rgb(color::APRICOT)),
                )
                .child(artwork(cover, COVER_SIZE, Glyph::Album))
                .child(
                    div()
                        .p_3()
                        .flex()
                        .flex_col()
                        .gap_1()
                        .child(
                            div()
                                .text_size(px(CARD_TITLE_SIZE))
                                .font_weight(FontWeight::BOLD)
                                .truncate()
                                .child(track.map_or(labels::NOTHING_PLAYING, title).to_owned()),
                        )
                        .child(
                            div()
                                .text_sm()
                                .text_color(rgb(color::MUTED))
                                .when_some(track, |label, track| {
                                    label.truncate().child(track.artist.clone())
                                })
                                .when(track.is_none(), |label| label.child(labels::PICK_TRACK)),
                        ),
                ),
        )
        .child(
            div()
                .flex()
                .items_center()
                .gap_2()
                .px_1()
                .child(glyph(Glyph::Queue).text_color(rgb(color::APRICOT)))
                .child(section_label(labels::QUEUE)),
        )
        .when(queue_start >= app.playback.queue.len(), |panel| {
            panel.child(
                div()
                    .px_1()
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
                    cx.processor(move |app, range: Range<usize>, window, cx| {
                        range
                            .filter_map(|row| queue_row(app, queue_start + row, window, cx))
                            .collect()
                    }),
                )
                .flex_1()
                .min_h_0(),
            )
        })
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
            .gap_2()
            .px_2()
            .cursor_pointer()
            .hover(|row| row.bg(rgb(color::HOVER)))
            .child(artwork(cover, QUEUE_THUMB, Glyph::Music))
            .child(
                div()
                    .flex_1()
                    .min_w_0()
                    .child(div().truncate().child(title(track).to_owned()))
                    .child(
                        div()
                            .truncate()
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

fn artwork(cover: Option<Arc<RenderImage>>, edge: f32, placeholder: Glyph) -> gpui::Div {
    div()
        .size(px(edge))
        .flex_none()
        .rounded_lg()
        .overflow_hidden()
        .bg(rgb(color::INK))
        .flex()
        .items_center()
        .justify_center()
        .map(|art| {
            if let Some(cover) = cover {
                art.child(img(cover).size_full().object_fit(ObjectFit::Cover))
            } else {
                art.child(
                    placeholder
                        .icon()
                        .size(px(edge * 0.42))
                        .text_color(rgb(color::APRICOT)),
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

fn transport(
    app: &Desktop,
    cover: Option<Arc<RenderImage>>,
    cx: &Context<Desktop>,
) -> impl IntoElement {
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
                .w(px(TRANSPORT_TRACK_WIDTH))
                .flex_none()
                .flex()
                .items_center()
                .gap_3()
                .child(artwork(cover, THUMB_SIZE, Glyph::Music))
                .child(
                    div()
                        .flex_1()
                        .min_w_0()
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
                ),
        )
        .child(
            div()
                .flex()
                .items_center()
                .gap_1()
                .flex_none()
                .child(
                    icon_button("previous", Glyph::Previous, labels::PREVIOUS)
                        .disabled(!playback.current.is_some_and(|index| index > 0))
                        .on_click(cx.listener(|app, _, window, cx| app.previous(window, cx))),
                )
                .child(
                    Button::new("play-pause")
                        .primary()
                        .with_size(px(PLAY_BUTTON))
                        .rounded_full()
                        .icon(glyph(if playing { Glyph::Pause } else { Glyph::Play }))
                        .tooltip(if playing { labels::PAUSE } else { labels::PLAY })
                        .disabled(current.is_none() && app.visible.is_empty())
                        .on_click(cx.listener(|app, _, window, cx| app.toggle(window, cx))),
                )
                .child(
                    icon_button("next", Glyph::Next, labels::NEXT)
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
                .child(
                    div()
                        .w(px(TIME_WIDTH))
                        .flex_none()
                        .text_right()
                        .child(time_label(
                            app.scrub_target(cx).unwrap_or_else(|| playback.position()),
                        )),
                )
                .child(
                    div()
                        .id("seek")
                        .flex_1()
                        .min_w_0()
                        .capture_any_mouse_down(cx.listener(
                            |app, event: &gpui::MouseDownEvent, _, _| {
                                if event.button == MouseButton::Left {
                                    app.begin_scrub();
                                }
                            },
                        ))
                        .capture_any_mouse_up(cx.listener(
                            |app, event: &gpui::MouseUpEvent, window, cx| {
                                if event.button == MouseButton::Left {
                                    app.finish_scrub(window, cx);
                                }
                            },
                        ))
                        .on_mouse_up_out(
                            MouseButton::Left,
                            cx.listener(|app, _, window, cx| {
                                app.finish_scrub(window, cx);
                            }),
                        )
                        .child(
                            Slider::new(&app.seek)
                                .bg(rgb(color::APRICOT))
                                .disabled(!app.can_seek()),
                        ),
                )
                .child(audio.duration.map(time_label).unwrap_or_default()),
        )
        .child(
            div()
                .w(px(VOLUME_WIDTH))
                .flex_none()
                .flex()
                .items_center()
                .gap_2()
                .child(mute_button(app, cx))
                .when(app.page != Page::Settings, |control| {
                    control.child(volume_slider(app))
                }),
        )
}

fn mute_button(app: &Desktop, cx: &Context<Desktop>) -> Button {
    let volume = app.playback.audio.volume;
    let (icon, label) = if volume == 0.0 {
        (Glyph::VolumeOff, labels::UNMUTE)
    } else if volume < 0.5 {
        (Glyph::VolumeLow, labels::MUTE)
    } else {
        (Glyph::VolumeHigh, labels::MUTE)
    };
    icon_button("mute", icon, label)
        .on_click(cx.listener(|app, _, window, cx| app.toggle_mute(window, cx)))
}

fn volume_slider(app: &Desktop) -> Slider {
    Slider::new(&app.volume).bg(rgb(color::APRICOT))
}

fn time_label(duration: Duration) -> String {
    let secs = duration.as_secs();
    if secs >= 3600 {
        format!("{}:{:02}:{:02}", secs / 3600, secs / 60 % 60, secs % 60)
    } else {
        format!("{}:{:02}", secs / 60, secs % 60)
    }
}
