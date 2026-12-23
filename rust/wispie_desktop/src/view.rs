mod collections;
mod history_page;
mod home;
mod lyrics_search;
mod lyrics_stage;
mod menu;
mod merges_page;
mod player_panel;
mod playlist_menu;
mod settings_page;
mod song_editor;
mod song_info;
mod song_menu;
mod stats_page;
mod sync_page;
mod tracks_page;
mod transport;

use std::{path::Path, sync::Arc, time::Duration};

use super::{
    CloseLyrics, CycleRepeat, Desktop, FocusSearch, NextTrack, OpenFolder, OpenSettings, Page,
    PreviousTrack, Refresh, SelectAll, TogglePlayback, labels,
};
use crate::{
    app_icon,
    artwork::{Ambience, Size},
    icons::Glyph,
    theme::{Palette, motion},
};
use gpui::{
    Animation, AnimationExt, AnyElement, ClickEvent, Context, ElementId, Focusable, FontWeight,
    IntoElement, MouseButton, MouseDownEvent, ObjectFit, RenderImage, SharedString, Window, div,
    ease_out_quint, img, linear_color_stop, linear_gradient, prelude::*, px, rgb,
};
use gpui_component::{
    Root,
    button::{Button, ButtonVariants},
    input::Input,
    scroll::ScrollableElement,
    tooltip::Tooltip,
};

pub(crate) use crate::theme::color;
pub(crate) use lyrics_search::LyricsSearchView;
pub(crate) use menu::OpenMenu;
pub(crate) use settings_page::SettingsTab;
pub(crate) use stats_page::{StatsModel, StatsView, TopList};
pub(crate) use sync_page::SyncForm;

const SIDEBAR_WIDTH: f32 = 240.0;
pub(crate) const PLAYER_WIDTH: f32 = 340.0;
/// Horizontal inset of everything in the main column.
pub(crate) const PAGE_PAD: f32 = 32.0;
const TOP_BAR_HEIGHT: f32 = 60.0;
const SCROLL_EDGE: f32 = 18.0;
const PLAYER_BREAKPOINT: f32 = 1100.0;
const SCROLLBAR_ALLOWANCE: f32 = 12.0;
const BACKDROP_HEIGHT: f32 = 400.0;

// One type scale for every page.
pub(crate) const DISPLAY_SIZE: f32 = 44.0;
pub(crate) const HERO_TITLE_SIZE: f32 = 48.0;
pub(crate) const SECTION_SIZE: f32 = 20.0;
pub(crate) const CAPTION_SIZE: f32 = 11.0;
/// Corner of popovers and dialogs drawn by gpui-component.
pub(crate) const MENU_RADIUS: f32 = 12.0;

const ICON_SIZE: f32 = 18.0;
/// How far a heart grows when filled, and shrinks when cleared, as a share of its size.
const HEART_POP: f32 = 0.35;
const HEART_DIP: f32 = 0.2;
const SEARCH_WIDTH: f32 = 340.0;
const CONTROL_HEIGHT: f32 = 36.0;
pub(crate) const PLAY_BUTTON: f32 = 52.0;
const PILL_HEIGHT: f32 = 32.0;
const EQUALIZER_HEIGHT: f32 = 14.0;

const BRAND_SIZE: f32 = 17.0;
const BRAND_MARK: f32 = 28.0;
const NAV_HEIGHT: f32 = 36.0;
const NAV_THUMB: f32 = 26.0;
const NAV_WIDTH: f32 = SIDEBAR_WIDTH - 24.0;
const FOLDER_INDENT: f32 = 12.0;
const FOLDER_MAX_INDENT: f32 = 36.0;
const DISCLOSURE_WIDTH: f32 = 24.0;
const DISCLOSURE_ICON: f32 = 15.0;
const SIDEBAR_ACTION: f32 = 24.0;
// Clears the macOS traffic lights, which sit over the content in a transparent title bar.
pub(crate) const TITLEBAR_HEIGHT: f32 = if cfg!(target_os = "macos") { 44.0 } else { 0.0 };

/// How many track columns fit in the main column.
#[derive(Clone, Copy, PartialEq, Eq)]
pub(crate) enum Columns {
    Compact,
    Standard,
    Full,
}

/// Measurements every page lays out against, computed once per frame from the window.
#[derive(Clone, Copy)]
pub(crate) struct Layout {
    /// Usable width inside the main column's padding.
    pub content: f32,
    pub columns: Columns,
}

impl Layout {
    /// Card count and width for a grid or shelf. Text in cards gets these widths because
    /// GPUI only ellipsizes text that knows its width up front.
    pub fn grid(self) -> (usize, f32) {
        const MIN_CARD: f32 = 168.0;
        const GAP: f32 = 20.0;
        let width = (self.content - SCROLLBAR_ALLOWANCE).max(MIN_CARD);
        let count = (((width + GAP) / (MIN_CARD + GAP)).floor() as usize).max(2);
        let card = (width - GAP * (count - 1) as f32) / count as f32;
        (count, card)
    }
}

pub(crate) const GRID_GAP: f32 = 20.0;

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
    let width = f32::from(window.viewport_size().width);
    let panel_shown = panel_visible(app, window);
    let player_visible = panel_shown && !app.lyrics_open;
    let content =
        width - SIDEBAR_WIDTH - PAGE_PAD * 2.0 - if player_visible { PLAYER_WIDTH } else { 0.0 };
    let layout = Layout {
        content,
        columns: if content >= 640.0 {
            Columns::Full
        } else if content >= 440.0 {
            Columns::Standard
        } else {
            Columns::Compact
        },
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
    let playing_ambient =
        app.artwork
            .ambient(Ambience::Playing, app.playback.current(), window, cx);
    // Album and artist pages wear their own cover; Home wears the playing one.
    let page_track = match &app.page {
        Page::Album(key) => app.saved.album(key).map(|album| album.tracks[0]),
        Page::Artist(key) => app.saved.artist(key).map(|artist| artist.tracks[0]),
        _ => None,
    }
    .map(|index| app.saved.tracks[index].clone());
    let own_ambient = app
        .artwork
        .ambient(Ambience::Page, page_track.as_ref(), window, cx);
    let page_ambient = match &app.page {
        Page::Home if app.playback.current().is_some() => Some(playing_ambient.clone()),
        Page::Album(_) | Page::Artist(_) => Some(own_ambient),
        _ => None,
    };

    let (morph, morphing) = app.panel_morph_state(std::time::Instant::now());
    if player_visible && morphing {
        window.request_animation_frame();
    }
    let body = if app.lyrics_open {
        let height = f32::from(window.viewport_size().height);
        lyrics_stage::render(app, cover.clone(), width, height, cx).into_any_element()
    } else {
        let page = match &app.page {
            Page::Settings => settings_page::render(app, layout, window, cx).into_any_element(),
            Page::Stats => stats_page::cached(app, layout, cx),
            Page::History => history_page::render(app, cx),
            Page::Merged => merges_page::render(app, cx),
            Page::Home => home::render(app, layout, window, cx),
            Page::Albums => collections::albums(app, layout, cx),
            Page::Artists => collections::artists(app, layout, cx),
            _ => tracks_page::render(app, layout, window, cx),
        };
        div()
            .flex()
            .flex_1()
            .min_w_0()
            .min_h_0()
            .child(sidebar(app, window, cx))
            .child(
                div()
                    .relative()
                    .flex_1()
                    .min_w_0()
                    .flex()
                    .flex_col()
                    .bg(rgb(color::canvas()))
                    .overflow_hidden()
                    .when_some(page_ambient, |column, ambient| {
                        column.child(backdrop(ambient, BACKDROP_HEIGHT, color::canvas()))
                    })
                    .child(top_bar(app, cx))
                    .child(enter(
                        ("page", app.page_epoch),
                        div().flex().flex_1().min_h_0().child(page),
                    ))
                    .when(page_scrolled(app), |column| column.child(scroll_edge())),
            )
            .when(player_visible, |layout| {
                layout.child(player_panel::render(
                    app,
                    cover.clone(),
                    playing_ambient.clone(),
                    morph,
                    morphing,
                    cx,
                ))
            })
            .into_any_element()
    };

    div()
        .key_context("WispiePlayer")
        .track_focus(&app.focus)
        .on_action(cx.listener(|app, _: &TogglePlayback, window, cx| app.toggle(window, cx)))
        .on_action(cx.listener(|app, _: &NextTrack, window, cx| {
            app.skip_pulse[1] += 1;
            app.next(window, cx)
        }))
        .on_action(cx.listener(|app, _: &PreviousTrack, window, cx| {
            app.skip_pulse[0] += 1;
            app.previous(window, cx)
        }))
        .on_action(cx.listener(|app, _: &CycleRepeat, _, cx| app.cycle_repeat(cx)))
        .on_action(cx.listener(|app, _: &FocusSearch, window, cx| {
            if matches!(
                app.page,
                Page::Settings | Page::Stats | Page::History | Page::Merged
            ) {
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
            if app.close_menu(cx) {
                return;
            }
            if app.lyrics_open {
                app.toggle_lyrics(window, cx);
                return;
            }
            app.clear_selection(cx);
        }))
        .on_action(cx.listener(|app, _: &SelectAll, _, cx| app.select_all(cx)))
        .size_full()
        .bg(rgb(color::frame()))
        .text_color(rgb(color::TEXT))
        .text_size(px(14.0))
        .flex()
        .flex_col()
        .child(div().flex().flex_1().min_h_0().child(body))
        .when_some(
            app.playback
                .error
                .clone()
                .or_else(|| app.settings_error.clone()),
            |layout, error| {
                layout.child(enter(
                    "window-banner",
                    banner(error).mx(px(PAGE_PAD)).my_2(),
                ))
            },
        )
        .child(transport::render(app, thumb, panel_shown, width, cx))
        .children(menu::overlay(app, window, cx))
        .children(Root::render_dialog_layer(window, cx))
}

fn top_bar(app: &Desktop, cx: &Context<Desktop>) -> impl IntoElement {
    let can_go_back = !app.history.is_empty();
    div()
        .flex_none()
        .h(px(TOP_BAR_HEIGHT))
        .px(px(PAGE_PAD))
        .flex()
        .items_center()
        .gap_3()
        .child(
            div()
                .id("back")
                .size(px(CONTROL_HEIGHT))
                .flex_none()
                .rounded_full()
                .flex()
                .items_center()
                .justify_center()
                .bg(wash())
                .child(
                    Glyph::ArrowLeft
                        .icon()
                        .size(px(ICON_SIZE))
                        .text_color(rgb(if can_go_back { color::TEXT } else { color::DIM })),
                )
                .when(can_go_back, |back| {
                    back.cursor_pointer()
                        .hover(|back| back.bg(rgb(color::raised())))
                        .tooltip(|window, cx| Tooltip::new(labels::BACK).build(window, cx))
                        .on_click(cx.listener(|app, _, window, cx| app.back(window, cx)))
                }),
        )
        .when(
            !matches!(
                app.page,
                Page::Settings | Page::Stats | Page::History | Page::Merged
            ),
            |bar| {
                bar.child(
                    div()
                        .w(px(SEARCH_WIDTH))
                        .flex_shrink()
                        .min_w_0()
                        .h(px(CONTROL_HEIGHT))
                        .flex()
                        .items_center()
                        .rounded_full()
                        .px_3()
                        .bg(wash())
                        .child(
                            Input::new(&app.search)
                                .appearance(false)
                                .prefix(glyph(Glyph::Search).text_color(rgb(color::MUTED))),
                        ),
                )
            },
        )
        .child(div().flex_1())
        .child(
            div()
                .flex_none()
                .flex()
                .items_center()
                .gap_1()
                .child(page_button(app, Page::History, labels::HISTORY, cx))
                .child(page_button(app, Page::Stats, labels::STATS, cx)),
        )
}

/// Opens a page kept out of the sidebar.
pub(crate) fn page_button(
    app: &Desktop,
    page: Page,
    label: &'static str,
    cx: &Context<Desktop>,
) -> Button {
    let (id, icon) = match page {
        Page::History => ("open-history", Glyph::History),
        Page::Stats => ("open-stats", Glyph::Stats),
        Page::Merged => ("open-merged", Glyph::Merge),
        _ => ("open-page", Glyph::Library),
    };
    icon_button(id, icon, label)
        .when(app.page == page, |button| {
            button.text_color(rgb(color::accent()))
        })
        .on_click(cx.listener(move |app, _, window, cx| app.navigate(page.clone(), window, cx)))
}

fn page_scrolled(app: &Desktop) -> bool {
    let offset = match app.page {
        Page::Home => app.home_scroll.offset(),
        Page::Settings => app.settings_scroll.offset(),
        Page::Stats => app.stats_scroll.offset(),
        // Lists and grids keep the hard cut; only the open, card-led pages get the shade.
        _ => return false,
    };
    offset.y < px(0.0)
}

/// Softens the cut where scrolled content meets the top bar; shown only once the page moves.
fn scroll_edge() -> impl IntoElement {
    let shade = rgb(color::frame());
    div()
        .absolute()
        .top(px(TOP_BAR_HEIGHT))
        .left_0()
        .w_full()
        .h(px(SCROLL_EDGE))
        .bg(linear_gradient(
            180.0,
            linear_color_stop(gpui::Rgba { a: 0.55, ..shade }, 0.0),
            linear_color_stop(gpui::Rgba { a: 0.0, ..shade }, 1.0),
        ))
        .with_animation(
            "scroll-edge",
            Animation::new(motion::SWAP).with_easing(ease_out_quint()),
            |edge, delta| edge.opacity(delta),
        )
}

/// A full-height block of the window, such as the lyrics stage.
pub(crate) fn panel() -> gpui::Div {
    div()
        .relative()
        .flex()
        .flex_col()
        .min_h_0()
        .overflow_hidden()
}

/// Dark translucent fill for controls that may sit on a cover backdrop.
fn wash() -> gpui::Rgba {
    gpui::Rgba {
        a: 0.6,
        ..rgb(color::frame())
    }
}

pub(crate) fn banner(message: String) -> gpui::Div {
    div()
        .px_4()
        .py_2()
        .rounded_lg()
        .bg(rgb(color::selected()))
        .text_sm()
        .text_color(rgb(color::accent_text()))
        .child(message)
}

/// The cover blurred into a colour field that melts into the column below it.
pub(crate) fn backdrop(ambient: Option<Arc<RenderImage>>, height: f32, base: u32) -> gpui::Div {
    let base = rgb(base);
    let layer = div()
        .absolute()
        .top_0()
        .left_0()
        .w_full()
        .h(px(height))
        .overflow_hidden();
    let Some(ambient) = ambient else {
        return layer.bg(linear_gradient(
            180.0,
            linear_color_stop(rgb(color::glow()), 0.0),
            linear_color_stop(base, 1.0),
        ));
    };
    let key = Arc::as_ptr(&ambient) as usize;
    layer
        // Fill, not cover: a covering image overflows its box, and GPUI images ignore clips.
        .child(
            img(ambient)
                .absolute()
                .size_full()
                .object_fit(ObjectFit::Fill)
                .with_animation(
                    ("ambient", key),
                    Animation::new(motion::COVER).with_easing(ease_out_quint()),
                    |art, delta| art.opacity(0.4 + 0.6 * delta),
                ),
        )
        .child(div().absolute().size_full().bg(linear_gradient(
            180.0,
            linear_color_stop(gpui::Rgba { a: 0.1, ..base }, 0.0),
            linear_color_stop(base, 1.0),
        )))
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

fn sidebar(app: &mut Desktop, window: &mut Window, cx: &mut Context<Desktop>) -> impl IntoElement {
    let busy = app.loading_folder || app.loading_library;
    div()
        .w(px(SIDEBAR_WIDTH))
        .flex_none()
        .flex()
        .flex_col()
        .min_h_0()
        .bg(rgb(color::sidebar()))
        .px_3()
        .pt(px(TITLEBAR_HEIGHT.max(12.0)))
        .pb_3()
        .gap_3()
        .child(
            div()
                .h_8()
                .px_2()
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
                .child(sidebar_navigation(app, busy, window, cx))
                .vertical_scrollbar(&app.sidebar_scroll),
        )
        .child(nav(app, Page::Settings, labels::SETTINGS, None, cx))
}

fn sidebar_navigation(
    app: &mut Desktop,
    busy: bool,
    window: &mut Window,
    cx: &mut Context<Desktop>,
) -> gpui::Stateful<gpui::Div> {
    let firsts: Vec<_> = app
        .saved
        .playlists
        .iter()
        // An empty mix has nothing to open, as on Home.
        .filter(|playlist| {
            !app.sidebar_hidden.contains(&playlist.id)
                && (playlist.editable || !playlist.tracks.is_empty())
        })
        .map(|playlist| {
            (
                playlist.id.clone(),
                playlist.name.clone(),
                playlist
                    .tracks
                    .first()
                    .map(|&index| app.saved.tracks[index].clone()),
                playlist.editable,
            )
        })
        .collect();
    let playlists: Vec<_> = firsts
        .into_iter()
        .map(|(id, name, first, editable)| {
            let thumb = first.and_then(|track| app.artwork.sized(&track, Size::Thumb, window, cx));
            let row = nav(app, Page::Playlist(id.clone()), &name, Some(thumb), cx);
            row.when(editable, |row| {
                row.on_mouse_down(
                    MouseButton::Right,
                    cx.listener(move |app, event: &MouseDownEvent, _, cx| {
                        let entries = playlist_menu::entries(app, &id, &name);
                        let host = menu::Host::Pointer(event.position);
                        app.open_menu(host, menu::WIDTH, entries, cx);
                    }),
                )
            })
        })
        .collect();
    let roots = app.saved.folder_roots.clone();
    div()
        .id("navigation")
        .size_full()
        .flex()
        .flex_col()
        .gap_0p5()
        .track_scroll(&app.sidebar_scroll)
        .overflow_y_scroll()
        .child(nav(app, Page::Home, labels::HOME, None, cx))
        .child(section_label(labels::LIBRARY))
        .child(nav(app, Page::Library, labels::ALL_TRACKS, None, cx))
        .child(nav(app, Page::Albums, labels::ALBUMS, None, cx))
        .child(nav(app, Page::Artists, labels::ARTISTS, None, cx))
        .child(nav(app, Page::Favorites, labels::FAVORITES, None, cx))
        .when(app.folder.is_some() || app.page == Page::Folder, |list| {
            list.child(nav(app, Page::Folder, labels::FOLDER, None, cx))
        })
        .when(!playlists.is_empty(), |list| {
            list.child(section_label(labels::PLAYLISTS))
        })
        .children(playlists)
        .when(app.sidebar_folders, |list| {
            list.child(
                div()
                    .w(px(NAV_WIDTH))
                    .flex()
                    .items_end()
                    .child(section_label(labels::MUSIC_FOLDERS).flex_1())
                    .child(
                        div()
                            .pb_1()
                            .pr_1()
                            .flex()
                            .gap_0p5()
                            .child(
                                sidebar_action(
                                    "open-folder",
                                    Glyph::FolderAdd,
                                    labels::OPEN_FOLDER,
                                    busy,
                                )
                                .when(!busy, |action| {
                                    action
                                        .on_click(cx.listener(|app, _, _, cx| app.open_folder(cx)))
                                }),
                            )
                            .child(
                                sidebar_action("refresh", Glyph::Refresh, labels::RELOAD, busy)
                                    .when(!busy, |action| {
                                        action
                                            .on_click(cx.listener(|app, _, _, cx| app.refresh(cx)))
                                    }),
                            ),
                    ),
            )
            .children(roots.iter().map(|path| folder_branch(app, path, 0.0, cx)))
        })
}

fn folder_branch(app: &Desktop, path: &Path, indent: f32, cx: &Context<Desktop>) -> AnyElement {
    let folder = &app.saved.folders[path];
    let name = path
        .file_name()
        .unwrap_or(path.as_os_str())
        .to_string_lossy();
    let expanded = app.expanded_folders.contains(path);
    let page = Page::MusicFolder(path.to_path_buf());
    let selected = app.page == page;
    // The disclosure lives inside the row, so the hover and selection fill the same width
    // as every other sidebar row instead of stopping short of an empty column.
    let disclosure = (!folder.children.is_empty()).then(|| {
        let path = path.to_path_buf();
        let (icon, label) = if expanded {
            (Glyph::ArrowDown, labels::COLLAPSE_FOLDER)
        } else {
            (Glyph::ArrowRight, labels::EXPAND_FOLDER)
        };
        div()
            .id("disclosure")
            .size(px(DISCLOSURE_WIDTH))
            .flex_none()
            .rounded_md()
            .flex()
            .items_center()
            .justify_center()
            .text_color(rgb(color::DIM))
            .hover(|button| button.bg(rgb(color::raised())).text_color(rgb(color::TEXT)))
            .child(icon.icon().size(px(DISCLOSURE_ICON)))
            .tooltip(move |window, cx| Tooltip::new(label).build(window, cx))
            .on_click(cx.listener(move |app, _, _, cx| {
                cx.stop_propagation();
                app.toggle_folder(&path, cx);
            }))
            .into_any_element()
    });
    let row = div().flex().pl(px(indent)).flex_none().child(
        nav_row_with(
            SharedString::from(format!("folder-{}", path.display())),
            NavIcon::Glyph(Glyph::Folder),
            &name,
            NAV_WIDTH - indent,
            selected,
            disclosure,
        )
        .on_click(cx.listener(move |app, _, window, cx| app.navigate(page.clone(), window, cx))),
    );

    let remove_path = path.to_path_buf();
    let disabled = app.loading_library || app.loading_folder;
    div()
        .id(SharedString::from(path.to_string_lossy().into_owned()))
        .flex()
        .flex_col()
        .flex_none()
        .child(row.on_mouse_down(
            MouseButton::Right,
            cx.listener(move |app, event: &MouseDownEvent, _, cx| {
                let remove = remove_path.clone();
                let entries = vec![menu::Entry::item(
                    labels::REMOVE_FROM_LIBRARY,
                    Some(Glyph::Hide),
                    menu::Mark::disabled(disabled),
                    move |app, _, cx| app.remove_folder(remove.clone(), cx),
                )];
                app.open_menu(
                    menu::Host::Pointer(event.position),
                    menu::WIDTH,
                    entries,
                    cx,
                );
            }),
        ))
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

enum NavIcon {
    Glyph(Glyph),
    /// A playlist's first cover, or `None` while it loads or when there is none.
    Cover(Option<Arc<RenderImage>>),
}

fn nav_row(
    id: SharedString,
    icon: NavIcon,
    name: &str,
    width: f32,
    selected: bool,
) -> gpui::Stateful<gpui::Div> {
    nav_row_with(id, icon, name, width, selected, None)
}

fn nav_row_with(
    id: SharedString,
    icon: NavIcon,
    name: &str,
    width: f32,
    selected: bool,
    trailing: Option<AnyElement>,
) -> gpui::Stateful<gpui::Div> {
    let trailing_width = if trailing.is_some() {
        DISCLOSURE_WIDTH + 4.0
    } else {
        0.0
    };
    let lead = match icon {
        NavIcon::Glyph(glyph) => div()
            .size(px(NAV_THUMB))
            .flex_none()
            .flex()
            .items_center()
            .justify_center()
            .child(
                glyph
                    .icon()
                    .size(px(ICON_SIZE))
                    .text_color(rgb(if selected {
                        color::accent_text()
                    } else {
                        color::MUTED
                    })),
            ),
        NavIcon::Cover(cover) => artwork(cover, NAV_THUMB, Glyph::Playlist),
    };
    div()
        .id(id)
        .w(px(width))
        .h(px(NAV_HEIGHT))
        .flex_none()
        .px_2()
        .flex()
        .items_center()
        .gap_3()
        .relative()
        .rounded_lg()
        .cursor_pointer()
        .text_sm()
        .map(|row| {
            if selected {
                // Drawn as its own layer so the fill can fade onto a newly chosen row.
                row.child(
                    div()
                        .absolute()
                        .inset_0()
                        .rounded_lg()
                        .bg(rgb(color::surface()))
                        .with_animation(
                            "nav-fill",
                            Animation::new(motion::SWAP).with_easing(ease_out_quint()),
                            |fill, delta| fill.opacity(delta),
                        ),
                )
                .text_color(rgb(color::TEXT))
                .font_weight(FontWeight::SEMIBOLD)
            } else {
                row.text_color(rgb(color::MUTED))
                    .font_weight(FontWeight::MEDIUM)
                    .hover(|row| row.bg(rgb(color::hover())).text_color(rgb(color::TEXT)))
            }
        })
        .child(lead)
        .child(
            div()
                .w(px(width - 16.0 - NAV_THUMB - 12.0 - trailing_width))
                .truncate()
                .child(name.to_owned()),
        )
        .children(trailing.map(|trailing| div().ml_auto().child(trailing)))
}

/// A small square action beside a sidebar heading; its hover matches the nav rows.
fn sidebar_action(
    id: &'static str,
    icon: Glyph,
    tooltip: &'static str,
    disabled: bool,
) -> gpui::Stateful<gpui::Div> {
    div()
        .id(id)
        .size(px(SIDEBAR_ACTION))
        .flex_none()
        .rounded_md()
        .flex()
        .items_center()
        .justify_center()
        .text_color(rgb(color::DIM))
        .when(disabled, |action| action.opacity(0.4))
        .when(!disabled, |action| {
            action
                .cursor_pointer()
                .hover(|action| action.bg(rgb(color::hover())).text_color(rgb(color::TEXT)))
        })
        .child(icon.icon().size(px(DISCLOSURE_ICON)))
        .tooltip(move |window, cx| Tooltip::new(tooltip).build(window, cx))
}

fn nav(
    app: &Desktop,
    page: Page,
    name: &str,
    cover: Option<Option<Arc<RenderImage>>>,
    cx: &Context<Desktop>,
) -> gpui::Stateful<gpui::Div> {
    let (id, glyph) = match &page {
        Page::Home => ("home".into(), Glyph::Home),
        Page::Library => ("songs".into(), Glyph::Library),
        Page::Albums => ("albums".into(), Glyph::Album),
        Page::Artists => ("artists".into(), Glyph::Artist),
        Page::Favorites => ("favorites".into(), Glyph::Favorite),
        Page::Folder => ("folder".into(), Glyph::Folder),
        Page::Playlist(id) => (format!("playlist-{id}"), Glyph::Playlist),
        Page::MusicFolder(path) => (format!("music-folder-{}", path.display()), Glyph::Folder),
        Page::Album(key) => (format!("album-{key}"), Glyph::Album),
        Page::Artist(key) => (format!("artist-{key}"), Glyph::Artist),
        Page::Settings => ("settings".into(), Glyph::Settings),
        Page::Stats => ("stats".into(), Glyph::Stats),
        Page::History => ("history".into(), Glyph::History),
        Page::Merged => ("merged".into(), Glyph::Merge),
    };
    let icon = match cover {
        Some(cover) => NavIcon::Cover(cover),
        None => NavIcon::Glyph(glyph),
    };
    nav_row(id.into(), icon, name, NAV_WIDTH, app.page == page)
        .on_click(cx.listener(move |app, _, window, cx| app.navigate(page.clone(), window, cx)))
}

fn section_label(text: &'static str) -> gpui::Div {
    div()
        .px_2()
        .pt_5()
        .pb_1p5()
        .text_size(px(CAPTION_SIZE))
        .font_weight(FontWeight::BOLD)
        .text_color(rgb(color::DIM))
        .child(text.to_uppercase())
}

pub(crate) fn glyph(icon: Glyph) -> gpui_component::Icon {
    icon.icon().size(px(ICON_SIZE))
}

pub(crate) fn icon_button(id: &'static str, icon: Glyph, tooltip: &'static str) -> Button {
    Button::new(id)
        .ghost()
        .compact()
        .icon(glyph(icon))
        .tooltip(tooltip)
}

impl Desktop {
    /// Flips a favourite from one of its hearts and replays that heart's pop. With
    /// `mark_less`, a suggest-less track's press only lifts suggest less.
    pub(crate) fn press_heart(
        &mut self,
        filename: String,
        mark_less: bool,
        cx: &mut Context<Desktop>,
    ) {
        let presses = self
            .favorite_pop
            .as_ref()
            .map_or(0, |(_, presses)| *presses);
        self.favorite_pop = Some((filename.clone(), presses + 1));
        if mark_less && self.saved.suggest_less.contains(&filename) {
            self.update_song_list(
                wispie_core::LibraryList::SuggestLess,
                vec![filename],
                false,
                cx,
            );
            return;
        }
        let favorite = self.saved.favorites.contains(&filename);
        self.update_song_list(
            wispie_core::LibraryList::Favorites,
            vec![filename],
            !favorite,
            cx,
        );
    }
}

/// A heart toggle. It pops when filled and dips when cleared, only after its own press, so
/// moving between tracks never sets it off.
/// With `mark_less`, a suggest-less track shows a broken heart instead.
pub(crate) fn heart(
    app: &Desktop,
    id: impl Into<ElementId>,
    filename: &str,
    edge: f32,
    mark_less: bool,
) -> gpui::Stateful<gpui::Div> {
    let favorite = app.saved.favorites.contains(filename);
    let less = mark_less && app.saved.suggest_less.contains(filename);
    let enabled = app.can_edit_library();
    let presses = app
        .favorite_pop
        .as_ref()
        .filter(|(pressed, _)| pressed == filename)
        .map(|(_, presses)| *presses);
    let icon = (if less {
        Glyph::BrokenHeart
    } else if favorite {
        Glyph::FavoriteFilled
    } else {
        Glyph::Favorite
    })
    .icon()
    .size(px(ICON_SIZE))
    .text_color(rgb(if favorite && !less {
        color::accent_text()
    } else if enabled {
        color::MUTED
    } else {
        color::DIM
    }));
    let tooltip = if less {
        labels::SUGGEST_MORE
    } else if favorite {
        labels::UNFAVORITE
    } else {
        labels::FAVORITE
    };
    div()
        .id(id)
        .size(px(edge))
        .flex_none()
        .rounded_full()
        .flex()
        .items_center()
        .justify_center()
        .tooltip(move |window, cx| Tooltip::new(tooltip).build(window, cx))
        .when(enabled, |button| {
            button
                .cursor_pointer()
                .hover(|button| button.bg(rgb(color::hover())))
        })
        .map(|button| match presses {
            None => button.child(icon),
            Some(presses) => {
                let swing = if favorite { HEART_POP } else { -HEART_DIP };
                button.child(icon.with_animation(
                    ("heart", presses),
                    Animation::new(motion::HEART).with_easing(ease_out_quint()),
                    move |icon, delta| {
                        let scale = 1.0 + swing * (delta * std::f32::consts::PI).sin();
                        icon.size(px(ICON_SIZE * scale))
                    },
                ))
            }
        })
}

/// The accent play button every collection header leads with.
pub(crate) fn play_button(
    id: impl Into<ElementId>,
    size: f32,
    tooltip: &'static str,
    on_click: impl Fn(&ClickEvent, &mut Window, &mut gpui::App) + 'static,
) -> gpui::Stateful<gpui::Div> {
    accent_button(id, size, Glyph::Play, tooltip, on_click)
}

pub(crate) fn accent_button(
    id: impl Into<ElementId>,
    size: f32,
    icon: Glyph,
    tooltip: &'static str,
    on_click: impl Fn(&ClickEvent, &mut Window, &mut gpui::App) + 'static,
) -> gpui::Stateful<gpui::Div> {
    div()
        .id(id)
        .size(px(size))
        .flex_none()
        .rounded_full()
        .flex()
        .items_center()
        .justify_center()
        .bg(rgb(color::accent()))
        .cursor_pointer()
        .hover(|button| button.opacity(0.9))
        .active(|button| button.opacity(0.75))
        .child(
            icon.icon()
                .size(px(size * 0.42))
                .text_color(rgb(color::ink())),
        )
        .tooltip(move |window, cx| Tooltip::new(tooltip).build(window, cx))
        .on_click(on_click)
}

/// A labelled secondary action beside a play button.
pub(crate) fn pill_button(
    id: impl Into<ElementId>,
    icon: Glyph,
    label: &'static str,
    primary: bool,
) -> gpui::Stateful<gpui::Div> {
    div()
        .id(id)
        .h(px(CONTROL_HEIGHT + 4.0))
        .flex_none()
        .px_4()
        .rounded_full()
        .flex()
        .items_center()
        .gap_2()
        .text_sm()
        .font_weight(FontWeight::SEMIBOLD)
        .cursor_pointer()
        .map(|button| {
            if primary {
                button
                    .bg(rgb(color::accent()))
                    .text_color(rgb(color::ink()))
                    .hover(|button| button.opacity(0.9))
            } else {
                button
                    .bg(rgb(color::surface()))
                    .text_color(rgb(color::TEXT))
                    .hover(|button| button.bg(rgb(color::raised())))
            }
        })
        .child(icon.icon().size(px(ICON_SIZE)).text_color(rgb(if primary {
            color::ink()
        } else {
            color::TEXT
        })))
        .child(label)
}

/// Text that opens an album or artist page; it lifts to full white on hover.
pub(crate) fn link(
    id: impl Into<ElementId>,
    text: impl Into<SharedString>,
) -> gpui::Stateful<gpui::Div> {
    div()
        .id(id)
        .cursor_pointer()
        .hover(|link| link.text_color(rgb(color::TEXT)).underline())
        .child(text.into())
}

pub(crate) fn eyebrow(text: &'static str) -> gpui::Div {
    div()
        .text_size(px(CAPTION_SIZE))
        .font_weight(FontWeight::BOLD)
        .text_color(rgb(color::TEXT))
        .opacity(0.7)
        .child(text.to_uppercase())
}

pub(crate) fn page_title(title: &str, size: f32) -> gpui::Div {
    // Wraps rather than ellipsizes: GPUI measures ellipsized text too early in a flex layout.
    div()
        .text_size(px(size))
        .line_height(gpui::relative(1.05))
        .font_weight(FontWeight::EXTRA_BOLD)
        .child(title.to_owned())
}

pub(crate) fn section_title(title: &'static str) -> gpui::Div {
    div()
        .text_size(px(SECTION_SIZE))
        .font_weight(FontWeight::BOLD)
        .child(title)
}

pub(crate) fn artwork(cover: Option<Arc<RenderImage>>, edge: f32, placeholder: Glyph) -> gpui::Div {
    cover_frame(cover, edge, art_radius(edge), placeholder)
}

/// Corner of square artwork; overlays on a cover reuse it so their corners line up.
pub(crate) fn art_radius(edge: f32) -> gpui::Pixels {
    px((edge * 0.06).clamp(4.0, 10.0))
}

/// Artists are drawn round, so a glance tells them apart from albums.
pub(crate) fn portrait(cover: Option<Arc<RenderImage>>, edge: f32) -> gpui::Div {
    // Images ignore their parent's clip, so the corner goes on both the frame and the image.
    cover_frame(cover, edge, px(edge / 2.0), Glyph::Artist)
}

fn cover_frame(
    cover: Option<Arc<RenderImage>>,
    edge: f32,
    radius: gpui::Pixels,
    placeholder: Glyph,
) -> gpui::Div {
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
                        .size(px(edge * 0.38))
                        .text_color(rgb(color::DIM)),
                )
            }
        })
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

pub(crate) fn time_label(duration: Duration) -> String {
    let secs = duration.as_secs();
    if secs >= 3600 {
        format!("{}:{:02}:{:02}", secs / 3600, secs / 60 % 60, secs % 60)
    } else {
        format!("{}:{:02}", secs / 60, secs % 60)
    }
}

pub(crate) fn track_count(count: usize) -> String {
    if count == 1 {
        labels::TRACK_COUNT_ONE.to_owned()
    } else {
        labels::TRACKS_COUNT.replace("{count}", &count.to_string())
    }
}

/// Today, Yesterday, or the date.
pub(crate) fn day_label(moment: &wispie_core::LocalMoment) -> &str {
    match moment.days_ago {
        0 => labels::TODAY,
        1 => labels::YESTERDAY,
        _ => &moment.date,
    }
}

pub(crate) fn album_count(count: usize) -> String {
    if count == 1 {
        labels::ALBUM_COUNT_ONE.to_owned()
    } else {
        labels::ALBUMS_COUNT.replace("{count}", &count.to_string())
    }
}

pub(crate) fn minutes(total_ms: i64) -> String {
    let minutes = (total_ms.max(0) + 30_000) / 60_000;
    labels::MINUTES.replace("{count}", &minutes.to_string())
}

/// Kilobytes and up, with a decimal only where it says something.
pub(crate) fn file_size(bytes: u64) -> String {
    let kb = bytes as f64 / 1024.0;
    let (value, label) = if kb < 1024.0 {
        (kb, labels::SIZE_KB)
    } else if kb < 1024.0 * 1024.0 {
        (kb / 1024.0, labels::SIZE_MB)
    } else {
        (kb / (1024.0 * 1024.0), labels::SIZE_GB)
    };
    let digits = usize::from(value < 100.0 && value.fract() >= 0.05);
    label.replace("{value}", &format!("{value:.digits$}"))
}

/// "a · b · c", skipping blanks.
pub(crate) fn meta_line(parts: &[&str]) -> String {
    parts
        .iter()
        .filter(|part| !part.is_empty())
        .copied()
        .collect::<Vec<_>>()
        .join(" \u{00b7} ")
}
