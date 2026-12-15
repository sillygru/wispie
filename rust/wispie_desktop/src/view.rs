mod lyrics_stage;
mod player_panel;
mod settings_page;
mod song_menu;
mod transport;

use std::{ops::Range, path::Path, sync::Arc, time::Duration};

use wispie_core::{LibraryList, SearchFilter};

use super::{
    CloseLyrics, Desktop, FocusSearch, NextTrack, OpenFolder, OpenSettings, Page, PreviousTrack,
    Refresh, TogglePlayback, labels,
};
use crate::{
    app_icon,
    icons::Glyph,
    library::title,
    theme::{Palette, motion},
};
use gpui::{
    Animation, AnimationExt, AnyElement, Context, ElementId, Focusable, FontWeight, IntoElement,
    ObjectFit, RenderImage, SharedString, Window, div, ease_out_quint, img, linear_color_stop,
    linear_gradient, prelude::*, px, rgb, uniform_list,
};
use gpui_component::{
    Disableable, Root, Selectable, Sizable,
    button::{Button, ButtonVariants},
    input::Input,
    menu::{ContextMenuExt, PopupMenuItem},
    scroll::ScrollableElement,
    tooltip::Tooltip,
};

pub(crate) use crate::theme::color;

const ROW_HEIGHT: f32 = 58.0;
const HEADER_HEIGHT: f32 = 32.0;
const TITLE_SIZE: f32 = 40.0;
const BRAND_SIZE: f32 = 18.0;
const BRAND_MARK: f32 = 30.0;
const THUMB_SIZE: f32 = 42.0;
const INDEX_WIDTH: f32 = 28.0;
const BACKDROP_HEIGHT: f32 = 260.0;
const EQUALIZER_HEIGHT: f32 = 14.0;
/// Space between the window edge and the panels, and between panels.
pub(crate) const FRAME_GAP: f32 = 8.0;
const PLAYER_BREAKPOINT: f32 = 1024.0;
const ALBUM_MIN_WIDTH: f32 = 640.0;
const ARTIST_MIN_WIDTH: f32 = 450.0;
const SEARCH_WIDTH: f32 = 280.0;
const SIDEBAR_WIDTH: f32 = 244.0;
const PLAYER_WIDTH: f32 = 340.0;
const TIME_WIDTH: f32 = 48.0;
const FAVORITE_WIDTH: f32 = 32.0;
const FOLDER_INDENT: f32 = 12.0;
const FOLDER_MAX_INDENT: f32 = 36.0;
const DISCLOSURE_WIDTH: f32 = 24.0;
const ICON_SIZE: f32 = 18.0;
const NAV_ICON_SIZE: f32 = 18.0;
const NAV_HEIGHT: f32 = 36.0;
const NAV_WIDTH: f32 = SIDEBAR_WIDTH - 24.0;
const PILL_HEIGHT: f32 = 34.0;
const SHUFFLE_HEIGHT: f32 = 44.0;
// Clears the macOS traffic lights, which sit over the content in a transparent title bar.
pub(crate) const TITLEBAR_HEIGHT: f32 = if cfg!(target_os = "macos") { 44.0 } else { 0.0 };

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
    let accent = match app.playback.current() {
        Some(track) => app.artwork.accent(track, window, cx),
        None => Some(None),
    };
    if let Some(accent) = accent {
        app.theme
            .target(accent.map_or(Palette::BASE, |(rgb, _)| Palette::from_accent(rgb)));
    }
    if app.theme.apply(cx) {
        window.request_animation_frame();
    }
    let width = window.viewport_size().width;
    let panel_shown = panel_visible(app, window);
    let player_visible = panel_shown && !app.lyrics_open;
    let center = width
        - px(SIDEBAR_WIDTH + FRAME_GAP * 3.0 + 64.0)
        - if player_visible {
            px(PLAYER_WIDTH + FRAME_GAP)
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
            (player_visible || app.lyrics_open)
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
        .on_action(cx.listener(|app, _: &NextTrack, window, cx| app.next(window, cx)))
        .on_action(cx.listener(|app, _: &PreviousTrack, window, cx| app.previous(window, cx)))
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
        .on_action(cx.listener(|app, _: &CloseLyrics, window, cx| {
            if app.lyrics_open {
                app.toggle_lyrics(window, cx);
            }
        }))
        .size_full()
        .bg(rgb(color::frame()))
        .text_color(rgb(color::TEXT))
        .text_size(px(14.0))
        .flex()
        .flex_col()
        .child(
            div()
                .flex()
                .flex_1()
                .min_h_0()
                .gap(px(FRAME_GAP))
                .p(px(FRAME_GAP))
                .pb_0()
                .map(|layout| {
                    // Full-screen lyrics replace the whole window above the transport.
                    if app.lyrics_open {
                        let wide = width >= px(lyrics_stage::WIDE);
                        return layout.child(lyrics_stage::render(app, cover.clone(), wide, cx));
                    }
                    let page = div().flex().flex_1().min_w_0().min_h_0().map(|page| {
                        if app.page == Page::Settings {
                            page.child(settings_page::render(app, cx))
                        } else {
                            page.child(catalog(app, columns, cx))
                        }
                    });
                    layout
                        .child(sidebar(app, cx))
                        .child(
                            panel()
                                .flex_1()
                                .min_w_0()
                                .bg(rgb(color::canvas()))
                                .child(backdrop())
                                .child(enter(("page", app.page_epoch), page)),
                        )
                        .when(player_visible, |layout| {
                            layout.child(player_panel::render(app, cover.clone(), cx))
                        })
                }),
        )
        .when_some(
            app.playback
                .error
                .clone()
                .or_else(|| app.settings_error.clone()),
            |layout, error| {
                layout.child(
                    div().px(px(FRAME_GAP)).pt(px(FRAME_GAP)).child(
                        div()
                            .px_4()
                            .py_2()
                            .rounded_lg()
                            .bg(rgb(color::selected()))
                            .text_sm()
                            .text_color(rgb(color::accent_text()))
                            .truncate()
                            .child(error),
                    ),
                )
            },
        )
        .child(transport::render(app, thumb, panel_shown, cx))
        .children(Root::render_dialog_layer(window, cx))
}

/// One rounded block of the window; the frame colour between blocks separates them.
pub(crate) fn panel() -> gpui::Div {
    div()
        .relative()
        .flex()
        .flex_col()
        .min_h_0()
        .rounded_xl()
        .overflow_hidden()
}

/// Cover-derived wash behind the top of the main panel.
fn backdrop() -> gpui::Div {
    div()
        .absolute()
        .top_0()
        .left_0()
        .w_full()
        .h(px(BACKDROP_HEIGHT))
        .bg(linear_gradient(
            180.0,
            linear_color_stop(rgb(color::glow()), 0.0),
            linear_color_stop(rgb(color::canvas()), 1.0),
        ))
}

/// Fades a freshly shown block in while it settles into place.
pub(crate) fn enter(id: impl Into<ElementId>, block: gpui::Div) -> impl IntoElement {
    block.with_animation(
        id,
        Animation::new(motion::ENTER).with_easing(ease_out_quint()),
        |block, delta| block.opacity(delta).mt(px(motion::RISE * (1.0 - delta))),
    )
}

/// Three bars marking the row that is playing; they hold still while paused.
pub(crate) fn equalizer(animate: bool) -> impl IntoElement {
    const REST: [f32; 3] = [0.55, 1.0, 0.4];
    const PHASE: [f32; 3] = [0.0, 0.35, 0.7];
    div()
        .h(px(EQUALIZER_HEIGHT))
        .flex()
        .items_end()
        .gap(px(2.0))
        .children((0..3).map(move |bar| {
            let column = div().w(px(3.0)).rounded_sm().bg(rgb(color::accent()));
            if !animate {
                return column
                    .h(px(EQUALIZER_HEIGHT * REST[bar]))
                    .into_any_element();
            }
            column
                .with_animation(
                    ("equalizer", bar),
                    Animation::new(motion::EQUALIZER[bar]).repeat(),
                    move |column, delta| {
                        let wave = ((delta + PHASE[bar]) * std::f32::consts::TAU).sin() * 0.5 + 0.5;
                        column.h(px(3.0 + (EQUALIZER_HEIGHT - 3.0) * wave))
                    },
                )
                .into_any_element()
        }))
}

fn sidebar(app: &Desktop, cx: &Context<Desktop>) -> impl IntoElement {
    let busy = app.loading_folder || app.loading_library;
    panel()
        .w(px(SIDEBAR_WIDTH))
        .flex_none()
        .bg(rgb(color::sidebar()))
        .px_3()
        .pt(px((TITLEBAR_HEIGHT - FRAME_GAP).max(12.0)))
        .pb_3()
        .gap_4()
        .child(
            div()
                .h_10()
                .px_1()
                .flex()
                .items_center()
                .gap_2p5()
                .child(
                    img(app_icon::mark())
                        .flex_none()
                        .size(px(BRAND_MARK))
                        .rounded(px(BRAND_MARK * 0.24)),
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
                .child(sidebar_navigation(app, busy, cx))
                .vertical_scrollbar(&app.sidebar_scroll),
        )
        .child(
            nav_row(
                "settings",
                Glyph::Settings,
                labels::SETTINGS,
                NAV_WIDTH,
                app.page == Page::Settings,
            )
            .on_click(cx.listener(|app, _, window, cx| app.navigate(Page::Settings, window, cx))),
        )
}

fn sidebar_navigation(app: &Desktop, busy: bool, cx: &Context<Desktop>) -> impl IntoElement {
    div()
        .id("navigation")
        .size_full()
        .flex()
        .flex_col()
        .gap_0p5()
        .track_scroll(&app.sidebar_scroll)
        .overflow_y_scroll()
        .child(nav(app, Page::Library, labels::ALL_TRACKS, cx))
        .child(nav(app, Page::Favorites, labels::FAVORITES, cx))
        .when(app.folder.is_some() || app.page == Page::Folder, |list| {
            list.child(nav(app, Page::Folder, labels::FOLDER, cx))
        })
        .child(
            div()
                .w(px(NAV_WIDTH))
                .flex()
                .items_center()
                .pl_2p5()
                .pt_5()
                .pb_1()
                .child(section_label(labels::MUSIC_FOLDERS).flex_1())
                .child(
                    icon_button("open-folder", Glyph::FolderAdd, labels::OPEN_FOLDER)
                        .small()
                        .disabled(busy)
                        .on_click(cx.listener(|app, _, _, cx| app.open_folder(cx))),
                )
                .child(
                    icon_button("refresh", Glyph::Refresh, labels::RELOAD)
                        .small()
                        .disabled(busy)
                        .on_click(cx.listener(|app, _, _, cx| app.refresh(cx))),
                ),
        )
        .children(
            app.saved
                .folder_roots
                .iter()
                .map(|path| folder_branch(app, path, 0.0, cx)),
        )
        .when(!app.saved.playlists.is_empty(), |list| {
            list.child(section_label(labels::PLAYLISTS).px_2p5().pt_5().pb_2())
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
        .h(px(NAV_HEIGHT))
        .px_2p5()
        .justify_start()
        .overflow_hidden()
        .tooltip(name.to_owned())
        .text_color(rgb(if selected { color::TEXT } else { color::MUTED }))
        .when(selected, |row| {
            row.bg(rgb(color::selected()))
                .font_weight(FontWeight::SEMIBOLD)
        })
        .rounded_lg()
        .child(
            div()
                .flex()
                .items_center()
                .gap_2p5()
                .child(
                    icon.icon()
                        .size(px(NAV_ICON_SIZE))
                        .when(selected, |icon| icon.text_color(rgb(color::accent_text()))),
                )
                .child(
                    div()
                        .w(px(width - 20.0 - NAV_ICON_SIZE - 10.0))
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
        .pt(px(28.0))
        .pb_1()
        .child(
            div()
                .flex()
                .items_end()
                .justify_between()
                .gap_6()
                .px_2()
                .pt_4()
                .pb_6()
                .when(columns == Columns::Compact, |header| {
                    header.flex_col().items_start().justify_start().gap_4()
                })
                .child(
                    div()
                        .flex_1()
                        .min_w_0()
                        .max_w_full()
                        .flex()
                        .flex_col()
                        .gap_1()
                        .child(page_title(title))
                        .child(
                            div()
                                .text_sm()
                                .text_color(rgb(color::MUTED))
                                .when(app.visible.is_empty(), |count| count.invisible())
                                .child(track_count(app.visible.len())),
                        ),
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
                        .h_10()
                        .flex()
                        .items_center()
                        .rounded_full()
                        .px_3()
                        .bg(rgb(color::surface()))
                        .child(
                            Input::new(&app.search)
                                .appearance(false)
                                .prefix(glyph(Glyph::Search).text_color(rgb(color::DIM))),
                        ),
                ),
        )
        .child(
            div()
                .flex()
                .flex_wrap()
                .items_center()
                .gap_2()
                .px_2()
                .pb_5()
                .when(!app.visible.is_empty(), |row| {
                    row.child(
                        pill("shuffle-visible")
                            .h(px(SHUFFLE_HEIGHT))
                            .px_5()
                            .bg(rgb(color::accent()))
                            .text_color(rgb(color::ink()))
                            .text_base()
                            .font_weight(FontWeight::BOLD)
                            .shadow_lg()
                            .hover(|shuffle| shuffle.opacity(0.9))
                            .active(|shuffle| shuffle.opacity(0.8))
                            .child(
                                Glyph::Shuffle
                                    .icon()
                                    .size(px(18.0))
                                    .text_color(rgb(color::ink())),
                            )
                            .child(labels::SHUFFLE)
                            .tooltip(|window, cx| {
                                Tooltip::new(labels::SMART_SHUFFLE).build(window, cx)
                            })
                            .map(|shuffle| {
                                if app.shuffle.starting.is_some() {
                                    shuffle.opacity(0.5)
                                } else {
                                    shuffle.cursor_pointer().on_click(cx.listener(
                                        |app, _, window, cx| app.shuffle_visible(window, cx),
                                    ))
                                }
                            }),
                    )
                })
                .when(!app.visible.is_empty(), |row| {
                    row.child(
                        pill("play-visible")
                            .h(px(SHUFFLE_HEIGHT))
                            .px_5()
                            .bg(rgb(color::surface()))
                            .text_color(rgb(color::TEXT))
                            .text_base()
                            .font_weight(FontWeight::BOLD)
                            .cursor_pointer()
                            .hover(|play| play.bg(rgb(color::hover())))
                            .active(|play| play.bg(rgb(color::raised())))
                            .child(Glyph::Play.icon().size(px(18.0)))
                            .child(labels::PLAY)
                            .tooltip(|window, cx| {
                                Tooltip::new(labels::PLAY_IN_ORDER).build(window, cx)
                            })
                            .on_click(cx.listener(|app, _, window, cx| {
                                app.play_visible_queue(0, window, cx)
                            })),
                    )
                    .child(div().w_3().flex_none())
                })
                .child(search_filters(app, cx)),
        )
        .when_some(error, |layout, error| {
            layout.child(
                div()
                    .mx_2()
                    .mb_3()
                    .px_4()
                    .py_2()
                    .rounded_lg()
                    .bg(rgb(color::selected()))
                    .text_sm()
                    .text_color(rgb(color::accent_text()))
                    .child(error),
            )
        })
        .when(app.visible.is_empty(), |layout| {
            let icon = if empty == labels::NO_RESULTS {
                Glyph::Search
            } else if app.page == Page::Favorites {
                Glyph::Favorite
            } else {
                Glyph::Music
            };
            layout.child(div().flex_1().child(panel_empty(icon, empty)))
        })
        .when(!app.visible.is_empty(), |layout| {
            layout
                .child(
                    track_columns(
                        div().w(px(INDEX_WIDTH)).flex_none(),
                        div()
                            .ml(px(THUMB_SIZE))
                            .pl_3()
                            .truncate()
                            .child(labels::TRACK.to_uppercase()),
                        (columns != Columns::Compact).then(|| labels::ARTIST.to_uppercase()),
                        (columns == Columns::Full).then(|| labels::ALBUM.to_uppercase()),
                        &labels::TIME.to_uppercase(),
                    )
                    .when(app.page != Page::Folder, |row| {
                        row.child(div().w(px(FAVORITE_WIDTH)).flex_none())
                    })
                    .h(px(HEADER_HEIGHT))
                    .mb_1()
                    .mx_neg_1()
                    .text_size(px(11.0))
                    .font_weight(FontWeight::SEMIBOLD)
                    .text_color(rgb(color::DIM)),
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
    div().flex().flex_wrap().gap_2().children(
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
            let selected = app.search_filter == filter;
            pill(id)
                .child(label)
                .font_weight(FontWeight::MEDIUM)
                .cursor_pointer()
                .map(|chip| {
                    if selected {
                        chip.bg(rgb(color::TEXT)).text_color(rgb(color::frame()))
                    } else {
                        chip.bg(rgb(color::surface()))
                            .text_color(rgb(color::MUTED))
                            .hover(|chip| {
                                chip.bg(rgb(color::raised())).text_color(rgb(color::TEXT))
                            })
                    }
                })
                .on_click(cx.listener(move |app, _, _, cx| {
                    app.search_filter = filter;
                    app.search_visible(cx);
                }))
        }),
    )
}

// Shuffle and the filters share one shape so the row reads as a single control strip.
fn pill(id: &'static str) -> gpui::Stateful<gpui::Div> {
    div()
        .id(id)
        .flex_none()
        .h(px(PILL_HEIGHT))
        .px_4()
        .flex()
        .items_center()
        .gap_2()
        .rounded_full()
        .text_sm()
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
    lead: impl IntoElement,
    title: impl IntoElement,
    artist: Option<impl Into<SharedString>>,
    album: Option<impl Into<SharedString>>,
    time: &str,
) -> gpui::Div {
    div()
        .w_full()
        .flex()
        .items_center()
        .gap_3()
        .px_3()
        .child(lead)
        .child(div().min_w_0().flex_1().child(title))
        .when_some(artist, |row, artist| {
            row.child(
                div()
                    .w(gpui::relative(0.24))
                    .flex_none()
                    .min_w_0()
                    .line_clamp(1)
                    .text_ellipsis()
                    .child(artist.into()),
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
                    .child(album.into()),
            )
        })
        .child(
            div()
                .w(px(TIME_WIDTH))
                .flex_none()
                .text_right()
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
                        .text_color(rgb(if playing {
                            color::accent_text()
                        } else {
                            color::TEXT
                        }))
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
                                .child(track.artist.clone()),
                        )
                    },
                ),
        )
        .when(lyric_tooltip.is_some(), |title| {
            title.child(glyph(Glyph::Lyrics).text_color(rgb(color::accent_text())))
        });
    let animate = playing && app.playback.playing();
    let lead = div()
        .w(px(INDEX_WIDTH))
        .flex_none()
        .relative()
        .h_full()
        .flex()
        .items_center()
        .justify_center()
        .map(|cell| {
            if playing {
                return cell.child(equalizer(animate));
            }
            cell.child(
                div()
                    .text_xs()
                    .text_color(rgb(color::DIM))
                    .group_hover("track-row", |number| number.invisible())
                    .child((index + 1).to_string()),
            )
            .child(
                div()
                    .absolute()
                    .top_0()
                    .left_0()
                    .size_full()
                    .flex()
                    .items_center()
                    .justify_center()
                    .invisible()
                    .group_hover("track-row", |play| play.visible())
                    .child(
                        Glyph::Play
                            .icon()
                            .size(px(14.0))
                            .text_color(rgb(color::TEXT)),
                    ),
            )
        });
    let row = track_columns(
        lead,
        track_title,
        (columns != Columns::Compact).then(|| track.artist.clone()),
        (columns == Columns::Full).then(|| track.album.clone()),
        &time,
    )
    .text_sm()
    .text_color(rgb(color::MUTED))
    .group("track-row")
    .when(app.page != Page::Folder, |row| {
        row.child(
            div()
                .w(px(FAVORITE_WIDTH))
                .flex_none()
                .flex()
                .justify_end()
                .when(!favorite, |cell| {
                    cell.opacity(0.0)
                        .group_hover("track-row", |cell| cell.opacity(1.0))
                })
                .child(
                    Button::new("favorite")
                        .ghost()
                        .compact()
                        .icon(if favorite {
                            glyph(Glyph::FavoriteFilled).text_color(rgb(color::accent()))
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
    .mx_neg_1()
    .rounded_lg()
    .id(index)
    .when_some(lyric_tooltip, |row, tooltip| {
        row.tooltip(move |window, cx| {
            Tooltip::new(tooltip.clone())
                .max_w(px(SEARCH_WIDTH))
                .build(window, cx)
        })
    })
    .when(playing, |row| row.bg(rgb(color::selected())))
    .cursor_pointer()
    .hover(|row| row.bg(rgb(color::hover())))
    .active(|row| row.bg(rgb(color::raised())))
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
    // Images ignore their parent's clip, so the corner goes on both.
    let radius = px((edge * 0.08).clamp(5.0, 12.0));
    div()
        .size(px(edge))
        .flex_none()
        .rounded(radius)
        .overflow_hidden()
        .bg(rgb(color::raised()))
        .flex()
        .items_center()
        .justify_center()
        .map(|art| {
            if let Some(cover) = cover {
                art.child(
                    img(cover)
                        .size_full()
                        .rounded(radius)
                        .object_fit(ObjectFit::Cover),
                )
            } else {
                art.child(
                    placeholder
                        .icon()
                        .size(px(edge * 0.42))
                        .text_color(rgb(color::DIM)),
                )
            }
        })
}

fn section_label(text: &'static str) -> gpui::Div {
    div()
        .text_size(px(11.0))
        .font_weight(FontWeight::SEMIBOLD)
        .text_color(rgb(color::DIM))
        .child(text.to_uppercase())
}

pub(crate) fn panel_empty(icon: Glyph, message: &'static str) -> gpui::Div {
    div()
        .size_full()
        .min_h_0()
        .flex()
        .flex_col()
        .items_center()
        .justify_center()
        .gap_4()
        .p_4()
        .text_sm()
        .text_center()
        .text_color(rgb(color::MUTED))
        .child(
            div()
                .size_16()
                .rounded_full()
                .flex()
                .items_center()
                .justify_center()
                .bg(rgb(color::surface()))
                .child(
                    icon.icon()
                        .size(px(26.0))
                        .text_color(rgb(color::accent_text())),
                ),
        )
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
