mod player_panel;
mod settings_page;
mod song_menu;
mod transport;

use std::{ops::Range, path::Path, sync::Arc, time::Duration};

use wispie_core::{LibraryList, SearchFilter};

use super::{
    Desktop, FocusSearch, OpenFolder, OpenSettings, Page, PanelTab, Refresh, TogglePlayback, labels,
};
use crate::{icons::Glyph, library::title};
use gpui::{
    AnyElement, Context, Focusable, FontWeight, IntoElement, ObjectFit, RenderImage, SharedString,
    Window, div, img, prelude::*, px, rgb, uniform_list,
};
use gpui_component::{
    Disableable, Root, Selectable, Sizable,
    button::{Button, ButtonVariants},
    input::Input,
    menu::{ContextMenuExt, PopupMenuItem},
    scroll::ScrollableElement,
    tooltip::Tooltip,
};

pub(crate) mod color {
    pub const CANVAS: u32 = 0x141519;
    pub const SIDEBAR: u32 = 0x1b1d22;
    pub const SURFACE: u32 = 0x252730;
    pub const HOVER: u32 = 0x2d303a;
    pub const SELECTED: u32 = 0x3c3036;
    pub const TEXT: u32 = 0xf6f3ee;
    pub const MUTED: u32 = 0xb5b7c3;
    pub const DIM: u32 = 0x6f7280;
    pub const APRICOT: u32 = 0xffb092;
    pub const INK: u32 = 0x2f1e28;
    pub const WARM_SURFACE: u32 = 0x382a34;
}

const ROW_HEIGHT: f32 = 52.0;
const HEADER_HEIGHT: f32 = 32.0;
const TITLE_SIZE: f32 = 32.0;
const BRAND_SIZE: f32 = 23.0;
const THUMB_SIZE: f32 = 36.0;
const PLAYER_BREAKPOINT: f32 = 1024.0;
const ALBUM_MIN_WIDTH: f32 = 640.0;
const ARTIST_MIN_WIDTH: f32 = 450.0;
const SEARCH_WIDTH: f32 = 272.0;
const SIDEBAR_WIDTH: f32 = 216.0;
const PLAYER_WIDTH: f32 = 316.0;
const TIME_WIDTH: f32 = 48.0;
const FAVORITE_WIDTH: f32 = 32.0;
const FOLDER_INDENT: f32 = 12.0;
const FOLDER_MAX_INDENT: f32 = 36.0;
const DISCLOSURE_WIDTH: f32 = 24.0;
const ICON_SIZE: f32 = 18.0;
const NAV_WIDTH: f32 = SIDEBAR_WIDTH - 32.0;

#[derive(Clone, Copy, PartialEq, Eq)]
enum Columns {
    Compact,
    Standard,
    Full,
}

pub fn panel_visible(app: &Desktop, window: &Window) -> bool {
    app.panel_override
        .unwrap_or_else(|| window.viewport_size().width >= px(PLAYER_BREAKPOINT))
}

pub fn render(
    app: &mut Desktop,
    window: &mut Window,
    cx: &mut Context<Desktop>,
) -> impl IntoElement {
    app.artwork.prepare(window, cx);
    let width = window.viewport_size().width;
    let player_visible = panel_visible(app, window);
    let center = width
        - px(SIDEBAR_WIDTH)
        - if player_visible {
            px(PLAYER_WIDTH)
        } else {
            px(0.0)
        };
    let columns = if center >= px(ALBUM_MIN_WIDTH) {
        Columns::Full
    } else if center >= px(ARTIST_MIN_WIDTH) {
        Columns::Standard
    } else {
        Columns::Compact
    };
    let (cover, thumb) = match app.playback.current() {
        Some(track) => (
            (player_visible && app.panel_tab == PanelTab::Queue)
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
                    layout.child(catalog(app, columns, cx))
                })
                .when(player_visible, |layout| {
                    layout.child(player_panel::render(app, cover, thumb.clone(), cx))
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
        .child(transport::render(app, thumb, player_visible, cx))
        .children(Root::render_dialog_layer(window, cx))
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
                .h_12()
                .px_2()
                .flex()
                .items_center()
                .gap_3()
                .child(
                    div()
                        .size_8()
                        .rounded_lg()
                        .flex()
                        .items_center()
                        .justify_center()
                        .bg(rgb(color::APRICOT))
                        .child(glyph(Glyph::Album).text_color(rgb(color::INK))),
                )
                .child(
                    div()
                        .text_size(px(BRAND_SIZE))
                        .font_weight(FontWeight::BOLD)
                        .child(labels::APP_NAME),
                ),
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
                .items_center()
                .gap_1()
                .child(
                    nav_row(
                        "settings",
                        Glyph::Settings,
                        labels::SETTINGS,
                        NAV_WIDTH - 72.0,
                        app.page == Page::Settings,
                    )
                    .on_click(
                        cx.listener(|app, _, window, cx| app.navigate(Page::Settings, window, cx)),
                    ),
                )
                .child(
                    icon_button("open-folder", Glyph::FolderAdd, labels::OPEN_FOLDER)
                        .disabled(app.loading_folder || app.loading_library)
                        .on_click(cx.listener(|app, _, _, cx| app.open_folder(cx))),
                )
                .child(
                    icon_button("refresh", Glyph::Refresh, labels::RELOAD)
                        .disabled(app.loading_library || app.loading_folder)
                        .on_click(cx.listener(|app, _, _, cx| app.refresh(cx))),
                ),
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
    let has_children = !folder.children.is_empty();
    let page = Page::MusicFolder(path.to_path_buf());
    let width = NAV_WIDTH - indent - DISCLOSURE_WIDTH;
    row = row.child(
        nav_row("folder-name", Glyph::Folder, &name, width, app.page == page).on_click(
            cx.listener(move |app, _, window, cx| app.navigate(page.clone(), window, cx)),
        ),
    );
    if has_children {
        let path = path.to_path_buf();
        let (icon, label) = if expanded {
            (Glyph::ArrowDown, labels::COLLAPSE_FOLDER)
        } else {
            (Glyph::ArrowRight, labels::EXPAND_FOLDER)
        };
        row = row.child(
            icon_button("disclosure", icon, label)
                .with_size(px(DISCLOSURE_WIDTH))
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
        .child(row.context_menu(move |menu, window, _| {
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
        }))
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

fn nav_row(
    id: impl Into<SharedString>,
    icon: Glyph,
    name: &str,
    width: f32,
    selected: bool,
) -> Button {
    Button::new(id.into())
        .ghost()
        .compact()
        .selected(selected)
        .w(px(width))
        .justify_start()
        .overflow_hidden()
        .tooltip(name.to_owned())
        .when(selected, |row| {
            row.bg(rgb(color::SELECTED))
                .text_color(rgb(color::APRICOT))
                .font_weight(FontWeight::SEMIBOLD)
        })
        .rounded_lg()
        .child(
            div()
                .flex()
                .items_center()
                .gap_2()
                .child(glyph(icon))
                .child(
                    div()
                        .w(px(width - 16.0 - ICON_SIZE - 8.0))
                        .line_clamp(1)
                        .text_ellipsis()
                        .text_sm()
                        .child(name.to_owned()),
                ),
        )
}

fn nav(app: &Desktop, page: Page, name: &str, cx: &Context<Desktop>) -> Button {
    let (id, icon) = match &page {
        Page::Library => ("all-tracks".into(), Glyph::Library),
        Page::Favorites => ("favorites".into(), Glyph::Favorite),
        Page::Folder => ("folder".into(), Glyph::Folder),
        Page::Playlist(id) => (format!("playlist-{id}"), Glyph::Playlist),
        Page::MusicFolder(path) => (format!("music-folder-{}", path.display()), Glyph::Folder),
        Page::Settings => ("settings".into(), Glyph::Settings),
    };
    nav_row(id, icon, name, NAV_WIDTH, app.page == page)
        .on_click(cx.listener(move |app, _, window, cx| app.navigate(page.clone(), window, cx)))
}

fn catalog(app: &Desktop, columns: Columns, cx: &Context<Desktop>) -> impl IntoElement {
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
        Page::Folder => app
            .folder_error
            .clone()
            .or_else(|| app.library_error.clone()),
        _ => app
            .music_folder()
            .and_then(|folder| folder.error.as_ref())
            .map(|error| format!("{} {error}", labels::FOLDER_ERROR))
            .or_else(|| app.library_error.clone()),
    };
    let empty = if (app.page == Page::Folder && app.loading_folder)
        || (app.page != Page::Folder && app.loading_library)
        || app.search_task.is_some()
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
                .when(columns == Columns::Compact, |header| {
                    header.flex_col().items_start().justify_start().gap_3()
                })
                .child(
                    div()
                        .flex_1()
                        .min_w_0()
                        .max_w_full()
                        .child(
                            div()
                                .flex()
                                .flex_wrap()
                                .items_center()
                                .gap_3()
                                .child(page_title(title))
                                .when(!app.visible.is_empty(), |row| {
                                    row.child(
                                        Button::new("shuffle-visible")
                                            .primary()
                                            .label(labels::SHUFFLE)
                                            .tooltip(labels::SMART_SHUFFLE)
                                            .disabled(app.shuffle.starting.is_some())
                                            .on_click(cx.listener(|app, _, window, cx| {
                                                app.shuffle_visible(window, cx);
                                            })),
                                    )
                                }),
                        )
                        .when(!app.visible.is_empty(), |header| {
                            header.child(
                                div()
                                    .text_sm()
                                    .text_color(rgb(color::MUTED))
                                    .child(track_count(app.visible.len())),
                            )
                        }),
                )
                .child(
                    div()
                        .w(px(SEARCH_WIDTH))
                        .max_w(if columns == Columns::Compact {
                            gpui::relative(1.0)
                        } else {
                            gpui::relative(0.52)
                        })
                        .flex_none()
                        .rounded_xl()
                        .px_1()
                        .py_0p5()
                        .bg(rgb(color::SURFACE))
                        .child(
                            Input::new(&app.search)
                                .appearance(false)
                                .prefix(glyph(Glyph::Search).text_color(rgb(color::MUTED))),
                        ),
                ),
        )
        .child(search_filters(app, cx))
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
                        div()
                            .ml(px(THUMB_SIZE))
                            .pl_3()
                            .truncate()
                            .child(labels::TRACK),
                        (columns != Columns::Compact).then_some(labels::ARTIST),
                        (columns == Columns::Full).then_some(labels::ALBUM),
                        labels::TIME,
                    )
                    .when(app.page != Page::Folder, |row| {
                        row.child(div().w(px(FAVORITE_WIDTH)).flex_none())
                    })
                    .h(px(HEADER_HEIGHT))
                    .text_size(px(12.0))
                    .font_weight(FontWeight::SEMIBOLD)
                    .text_color(rgb(color::MUTED)),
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
                                        .map(|index| track_row(app, index, columns, window, cx))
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

fn search_filters(app: &Desktop, cx: &Context<Desktop>) -> impl IntoElement {
    div().flex().flex_wrap().gap_2().pb_3().children(
        [
            ("search-all", labels::SEARCH_ALL, SearchFilter::All),
            ("search-songs", labels::SEARCH_SONGS, SearchFilter::Songs),
            (
                "search-artists",
                labels::SEARCH_ARTISTS,
                SearchFilter::Artists,
            ),
            ("search-albums", labels::SEARCH_ALBUMS, SearchFilter::Albums),
            ("search-lyrics", labels::LYRICS, SearchFilter::Lyrics),
        ]
        .into_iter()
        .map(|(id, label, filter)| {
            Button::new(id)
                .small()
                .ghost()
                .label(label)
                .selected(app.search_filter == filter)
                .on_click(cx.listener(move |app, _, _, cx| {
                    app.search_filter = filter;
                    app.search_visible(cx);
                }))
        }),
    )
}

fn page_title(title: &str) -> gpui::Div {
    div()
        .text_size(px(TITLE_SIZE))
        .font_weight(FontWeight::BOLD)
        .line_clamp(1)
        .text_ellipsis()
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
    artist: Option<&str>,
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
        .when_some(artist, |row, artist| {
            row.child(
                div()
                    .w(gpui::relative(0.24))
                    .flex_none()
                    .min_w_0()
                    .line_clamp(1)
                    .text_ellipsis()
                    .text_color(rgb(color::MUTED))
                    .child(artist.to_owned()),
            )
        })
        .when_some(album, |row, album| {
            row.child(
                div()
                    .w(gpui::relative(0.22))
                    .flex_none()
                    .min_w_0()
                    .line_clamp(1)
                    .text_ellipsis()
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
    columns: Columns,
    window: &mut Window,
    cx: &mut Context<Desktop>,
) -> impl IntoElement + use<> {
    let hit = app.visible[index];
    let track_index = hit.index;
    let track = if app.page == Page::Folder {
        app.folder
            .as_ref()
            .map_or(&app.saved, |(_, catalog)| catalog)
    } else {
        &app.saved
    };
    let lyric_tooltip = track
        .search
        .lyric_line(hit)
        .map(|line| SharedString::from(labels::SEARCH_LYRICS_INCLUDES.replace("{line}", line)));
    let track = &track.tracks[track_index];
    let cover = app.artwork.get(track, false, window, cx);
    let favorite = app.saved.favorites.contains(&track.filename);
    let favorite_filename = track.filename.clone();
    let menu_track = track.clone();
    let menu_app = cx.entity().downgrade();
    let external = app.page == Page::Folder;
    let scroll = app.scroll.clone();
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
                .flex_1()
                .flex()
                .flex_col()
                .child(
                    div()
                        .line_clamp(1)
                        .text_ellipsis()
                        .font_weight(if playing {
                            FontWeight::SEMIBOLD
                        } else {
                            FontWeight::MEDIUM
                        })
                        .when(playing, |title| title.text_color(rgb(color::APRICOT)))
                        .child(title(track).to_owned()),
                )
                .when(
                    columns == Columns::Compact && !track.artist.is_empty(),
                    |block| {
                        block.child(
                            div()
                                .line_clamp(1)
                                .text_ellipsis()
                                .text_xs()
                                .text_color(rgb(color::MUTED))
                                .child(track.artist.clone()),
                        )
                    },
                ),
        )
        .when(lyric_tooltip.is_some(), |title| {
            title.child(glyph(Glyph::Lyrics).text_color(rgb(color::APRICOT)))
        });
    let row = track_columns(
        track_title,
        (columns != Columns::Compact).then_some(track.artist.as_str()),
        (columns == Columns::Full).then_some(track.album.as_str()),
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
                        .disabled(!app.can_edit_library())
                        .on_click(cx.listener(move |app, _, _, cx| {
                            cx.stop_propagation();
                            app.update_song_list(
                                LibraryList::Favorites,
                                favorite_filename.clone(),
                                !favorite,
                                cx,
                            );
                        })),
                ),
        )
    })
    .h(px(ROW_HEIGHT))
    .rounded_lg()
    .id(index)
    .when_some(lyric_tooltip, |row, tooltip| {
        row.tooltip(move |window, cx| {
            Tooltip::new(tooltip.clone())
                .max_w(px(SEARCH_WIDTH))
                .build(window, cx)
        })
    })
    .when(playing, |row| row.bg(rgb(color::SELECTED)))
    .cursor_pointer()
    .hover(|row| row.bg(rgb(color::HOVER)))
    .on_click(cx.listener(move |app, _, window, cx| app.play_visible(index, window, cx)));
    div()
        .id(("song-menu", track_index))
        .child(row.context_menu(move |menu, window, cx| {
            if !scroll
                .0
                .borrow()
                .base_handle
                .bounds()
                .contains(&window.mouse_position())
            {
                return menu;
            }
            song_menu::render(menu, menu_app.clone(), &menu_track, external, window, cx)
        }))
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
        .text_color(rgb(color::MUTED))
        .child(text)
}

pub(crate) fn panel_empty(icon: Glyph, message: &'static str) -> gpui::Div {
    div()
        .size_full()
        .min_h_0()
        .flex()
        .flex_col()
        .items_center()
        .justify_center()
        .gap_3()
        .p_4()
        .text_sm()
        .text_center()
        .text_color(rgb(color::MUTED))
        .child(glyph(icon).text_color(rgb(color::APRICOT)))
        .child(message)
}

fn time_label(duration: Duration) -> String {
    let secs = duration.as_secs();
    if secs >= 3600 {
        format!("{}:{:02}:{:02}", secs / 3600, secs / 60 % 60, secs % 60)
    } else {
        format!("{}:{:02}", secs / 60, secs % 60)
    }
}
