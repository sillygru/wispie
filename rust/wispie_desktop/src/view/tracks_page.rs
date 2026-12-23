//! Every page that is a list of songs: the library, favorites, playlists, folders, and the
//! album and artist pages, which add a cover hero above the same list.

use std::{ops::Range, time::Duration};

use gpui::{
    AnyElement, ClickEvent, Context, FontWeight, IntoElement, MouseButton, MouseDownEvent,
    SharedString, Window, div, prelude::*, px, rgb, uniform_list,
};
use gpui_component::{scroll::ScrollableElement, tooltip::Tooltip};
use wispie_core::SearchFilter;

use super::menu::{self, DropdownButton, Entry, Host, Mark};
use super::{
    Columns, DISPLAY_SIZE, Desktop, Glyph, HERO_TITLE_SIZE, Layout, PAGE_PAD, PILL_HEIGHT,
    PLAY_BUTTON, album_count, artwork, banner, color, equalizer, eyebrow, glyph, icon_button,
    labels, link, meta_line, minutes, page_button, page_title, panel_empty, pill_button,
    play_button, portrait, song_menu, time_label, track_count,
};
use crate::{
    Page,
    artwork::Size,
    library::title,
    settings::{TrackSort, TrackSortKey},
};

const ROW_HEIGHT: f32 = 52.0;
const FAVORITE_BUTTON: f32 = 28.0;
const SORT_MENU_WIDTH: f32 = 220.0;
const HEADER_HEIGHT: f32 = 32.0;
const THUMB_SIZE: f32 = 36.0;
const INDEX_WIDTH: f32 = 28.0;
const TIME_WIDTH: f32 = 52.0;
const FAVORITE_WIDTH: f32 = 32.0;
const HERO_COVER: f32 = 184.0;
const STRIP_THUMB: f32 = 44.0;
const STRIP_TEXT: f32 = 140.0;
const TOOLTIP_WIDTH: f32 = 320.0;

pub fn render(
    app: &mut Desktop,
    layout: Layout,
    window: &mut Window,
    cx: &mut Context<Desktop>,
) -> AnyElement {
    let album_page = matches!(app.page, Page::Album(_));
    let columns = layout.columns;
    let hero = match app.page.clone() {
        Page::Album(key) => album_hero(app, &key, window, cx),
        Page::Artist(key) => artist_hero(app, &key, window, cx),
        _ => list_hero(app, cx),
    };
    let searching = !app.search.read(cx).value().trim().is_empty();
    let selecting = !app.selection.is_empty();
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
        || app.sort_task.is_some()
    {
        labels::LOADING
    } else if app.page == Page::Library && app.saved.tracks.is_empty() {
        labels::NO_LIBRARY
    } else if searching {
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
        .child(hero)
        .child(
            div()
                .flex_none()
                .px(px(PAGE_PAD))
                .pb_4()
                .flex()
                .items_center()
                .gap_3()
                .when(selecting, |row| row.child(selection_bar(app, cx)))
                .when(!selecting && !app.visible.is_empty(), |row| {
                    row.child(play_button(
                        "play-visible",
                        PLAY_BUTTON,
                        labels::PLAY_IN_ORDER,
                        cx.listener(|app, _, window, cx| app.play_visible_queue(0, window, cx)),
                    ))
                    .child(
                        pill_button("shuffle-visible", Glyph::Shuffle, labels::SHUFFLE, false)
                            .tooltip(|window, cx| {
                                Tooltip::new(labels::SMART_SHUFFLE).build(window, cx)
                            })
                            .when(app.shuffle.starting.is_some(), |button| button.opacity(0.5))
                            .on_click(
                                cx.listener(|app, _, window, cx| app.shuffle_visible(window, cx)),
                            ),
                    )
                })
                .when(!selecting, |row| row.child(div().flex_1()))
                .when(!selecting && app.page == Page::Library, |row| {
                    row.child(page_button(app, Page::Merged, labels::MERGED_TRACKS, cx))
                })
                .map(|row| {
                    if selecting {
                        row
                    } else if searching {
                        row.child(search_filters(app, cx))
                    } else if !app.visible.is_empty() && app.page_sorts() {
                        row.child(sort_menu(app, "track-sort", cx))
                    } else {
                        row
                    }
                }),
        )
        .when_some(error, |page, error| {
            page.child(div().px(px(PAGE_PAD)).pb_3().child(banner(error)))
        })
        .map(|page| {
            if app.visible.is_empty() {
                let icon = if empty == labels::NO_RESULTS {
                    Glyph::Search
                } else if app.page == Page::Favorites {
                    Glyph::Favorite
                } else {
                    Glyph::Music
                };
                return page.child(div().flex_1().child(panel_empty(icon, empty)));
            }
            page.child(
                columns_row(
                    lead_header(),
                    div()
                        .when(!album_page, |title| title.ml(px(THUMB_SIZE)).pl_3())
                        .whitespace_nowrap()
                        .child(labels::TRACK.to_uppercase()),
                    (columns != Columns::Compact).then(|| labels::ARTIST.to_uppercase()),
                    (columns == Columns::Full && !album_page).then(|| labels::ALBUM.to_uppercase()),
                    &labels::TIME.to_uppercase(),
                    false,
                )
                .when(app.page != Page::Folder, |row| {
                    row.child(div().w(px(FAVORITE_WIDTH)).flex_none())
                })
                .flex_none()
                .h(px(HEADER_HEIGHT))
                .mx(px(PAGE_PAD - 12.0))
                .w_auto()
                .text_size(px(super::CAPTION_SIZE))
                .font_weight(FontWeight::BOLD)
                .text_color(rgb(color::DIM)),
            )
            .child(
                div()
                    .relative()
                    .flex_1()
                    .min_h_0()
                    .px(px(PAGE_PAD - 12.0))
                    .child(
                        uniform_list(
                            "tracks",
                            app.visible.len(),
                            cx.processor(move |app, range: Range<usize>, window, cx| {
                                range
                                    .map(|index| {
                                        track_row(app, index, columns, album_page, window, cx)
                                    })
                                    .collect()
                            }),
                        )
                        .size_full()
                        .pb_4()
                        .track_scroll(app.scroll.clone()),
                    )
                    .vertical_scrollbar(&app.scroll),
            )
        })
        .into_any_element()
}

fn lead_header() -> gpui::Div {
    div()
        .w(px(INDEX_WIDTH))
        .flex_none()
        .text_center()
        .child("#")
}

/// Title, count and running time for pages without a cover of their own.
fn list_hero(app: &Desktop, cx: &Context<Desktop>) -> AnyElement {
    let (kicker, title) = match &app.page {
        Page::Library => (None, labels::ALL_TRACKS.to_owned()),
        Page::Favorites => (None, labels::FAVORITES.to_owned()),
        Page::Playlist(id) => (
            Some(labels::PLAYLIST),
            app.saved
                .playlists
                .iter()
                .find(|playlist| &playlist.id == id)
                .map_or(labels::PLAYLISTS.to_owned(), |playlist| {
                    playlist.name.clone()
                }),
        ),
        Page::Folder => (
            Some(labels::FOLDER),
            app.folder
                .as_ref()
                .and_then(|(path, _)| path.file_name()?.to_str())
                .unwrap_or(labels::FOLDER)
                .to_owned(),
        ),
        Page::MusicFolder(path) => (
            Some(labels::FOLDER),
            path.file_name()
                .and_then(|name| name.to_str())
                .unwrap_or(labels::FOLDER)
                .to_owned(),
        ),
        _ => (None, String::new()),
    };
    let catalog = app.catalog();
    let total: i64 = app
        .visible
        .iter()
        .map(|hit| catalog.tracks[hit.index].duration_ms.unwrap_or(0).max(0))
        .sum();
    let count = track_count(app.visible.len());
    let running = minutes(total);
    let searching = !app.search.read(cx).value().trim().is_empty();
    div()
        .flex_none()
        .px(px(PAGE_PAD))
        .pt_4()
        .pb_6()
        .flex()
        .flex_col()
        .gap_2()
        .when_some(kicker, |hero, kicker| hero.child(eyebrow(kicker)))
        .child(page_title(&title, DISPLAY_SIZE))
        .child(
            div()
                .text_sm()
                .text_color(rgb(color::MUTED))
                .when(app.visible.is_empty(), |meta| meta.invisible())
                .child(if searching {
                    count
                } else {
                    meta_line(&[&count, &running])
                }),
        )
        .into_any_element()
}

fn album_hero(
    app: &mut Desktop,
    key: &str,
    window: &mut Window,
    cx: &mut Context<Desktop>,
) -> AnyElement {
    let Some(album) = app.saved.album(key) else {
        return div().into_any_element();
    };
    let first = album
        .tracks
        .first()
        .map(|&index| app.saved.tracks[index].clone());
    let title = album.title.clone();
    let artist = album.artist.clone();
    let artist_key = artist.to_lowercase();
    let has_artist = app.saved.artist(&artist_key).is_some();
    let meta = meta_line(&[
        &track_count(album.tracks.len()),
        &minutes(album.duration_ms),
    ]);
    let cover = first.and_then(|track| app.artwork.sized(&track, Size::Large, window, cx));
    hero_row(
        artwork(cover, HERO_COVER, Glyph::Album).shadow_2xl(),
        div()
            .flex_1()
            .min_w_0()
            .flex()
            .flex_col()
            .gap_2()
            .child(eyebrow(labels::ALBUM))
            .child(page_title(&title, HERO_TITLE_SIZE))
            .child(
                div()
                    .flex()
                    .flex_wrap()
                    .items_center()
                    .gap_2()
                    .text_sm()
                    .text_color(rgb(color::TEXT))
                    .when(!artist.is_empty(), |line| {
                        line.child(div().font_weight(FontWeight::BOLD).map(|name| {
                            if has_artist {
                                name.child(link("album-artist", artist).on_click(cx.listener(
                                    move |app, _, window, cx| {
                                        app.navigate(Page::Artist(artist_key.clone()), window, cx)
                                    },
                                )))
                            } else {
                                name.child(artist)
                            }
                        }))
                        .child(div().opacity(0.6).child("\u{00b7}"))
                    })
                    .child(div().opacity(0.72).child(meta)),
            ),
    )
}

fn artist_hero(
    app: &mut Desktop,
    key: &str,
    window: &mut Window,
    cx: &mut Context<Desktop>,
) -> AnyElement {
    let Some(artist) = app.saved.artist(key) else {
        return div().into_any_element();
    };
    let name = artist.name.clone();
    let meta = meta_line(&[
        &album_count(artist.albums.len()),
        &track_count(artist.tracks.len()),
    ]);
    let first = artist
        .tracks
        .first()
        .map(|&index| app.saved.tracks[index].clone());
    let albums: Vec<_> = artist
        .albums
        .iter()
        .map(|&position| {
            let album = &app.saved.albums[position];
            (
                album.key.clone(),
                album.title.clone(),
                track_count(album.tracks.len()),
                app.saved.tracks[album.tracks[0]].clone(),
            )
        })
        .collect();
    let cover = first.and_then(|track| app.artwork.sized(&track, Size::Large, window, cx));
    let strip: Vec<_> = albums
        .into_iter()
        .map(|(key, title, count, track)| {
            let cover = app.artwork.sized(&track, Size::Thumb, window, cx);
            div()
                .id(SharedString::from(format!("artist-album-{key}")))
                .flex_none()
                .flex()
                .items_center()
                .gap_3()
                .p_2()
                .pr_4()
                .rounded_lg()
                .bg(gpui::Rgba {
                    a: 0.55,
                    ..rgb(color::sidebar())
                })
                .cursor_pointer()
                .hover(|chip| chip.bg(rgb(color::raised())))
                .child(artwork(cover, STRIP_THUMB, Glyph::Album))
                .child(
                    div()
                        .w(px(STRIP_TEXT))
                        .flex()
                        .flex_col()
                        .child(
                            div()
                                .w(px(STRIP_TEXT))
                                .truncate()
                                .text_sm()
                                .font_weight(FontWeight::SEMIBOLD)
                                .child(title),
                        )
                        .child(
                            div()
                                .w(px(STRIP_TEXT))
                                .truncate()
                                .text_xs()
                                .text_color(rgb(color::MUTED))
                                .child(count),
                        ),
                )
                .on_click(cx.listener(move |app, _, window, cx| {
                    app.navigate(Page::Album(key.clone()), window, cx)
                }))
        })
        .collect();
    let has_albums = !strip.is_empty();
    div()
        .flex_none()
        .flex()
        .flex_col()
        .child(hero_row(
            portrait(cover, HERO_COVER).shadow_2xl(),
            div()
                .flex_1()
                .min_w_0()
                .flex()
                .flex_col()
                .gap_2()
                .child(eyebrow(labels::ARTIST))
                .child(page_title(&name, HERO_TITLE_SIZE))
                .child(div().text_sm().opacity(0.72).child(meta)),
        ))
        .when(has_albums, |hero| {
            hero.child(
                div()
                    .id("artist-albums")
                    .flex_none()
                    .overflow_x_scroll()
                    .px(px(PAGE_PAD))
                    .pb_5()
                    .flex()
                    .gap_3()
                    .children(strip),
            )
        })
        .into_any_element()
}

fn hero_row(art: gpui::Div, text: gpui::Div) -> AnyElement {
    div()
        .flex_none()
        .px(px(PAGE_PAD))
        .pt_2()
        .pb_6()
        .flex()
        .items_end()
        .gap_8()
        .child(art)
        .child(text)
        .into_any_element()
}

fn sort_label(key: TrackSortKey) -> &'static str {
    match key {
        TrackSortKey::Title => labels::SORT_TITLE,
        TrackSortKey::Artist => labels::SORT_ARTIST,
        TrackSortKey::Album => labels::SORT_ALBUM,
        TrackSortKey::DateAdded => labels::SORT_DATE_ADDED,
        TrackSortKey::ReleaseDate => labels::SORT_RELEASE_DATE,
        TrackSortKey::PlayCount => labels::SORT_PLAY_COUNT,
        TrackSortKey::RecentlyPlayed => labels::SORT_LAST_PLAYED,
        TrackSortKey::Recommended => labels::SORT_RECOMMENDED,
    }
}

/// Ascending then descending, worded for what the key measures.
fn direction_labels(key: TrackSortKey) -> [&'static str; 2] {
    match key {
        TrackSortKey::Title | TrackSortKey::Artist | TrackSortKey::Album => {
            [labels::SORT_A_TO_Z, labels::SORT_Z_TO_A]
        }
        TrackSortKey::PlayCount => [labels::SORT_FEWEST_PLAYS, labels::SORT_MOST_PLAYS],
        _ => [labels::SORT_OLDEST, labels::SORT_NEWEST],
    }
}

/// The song order every sortable list shares: a key, then a direction, as two groups.
pub(crate) fn sort_menu(
    app: &Desktop,
    id: &'static str,
    cx: &Context<Desktop>,
) -> impl IntoElement + use<> {
    let sort = app.track_sort;
    DropdownButton {
        id,
        icon: Some(if sort.key.has_direction() && !sort.descending {
            Glyph::SortAscending
        } else {
            Glyph::Sort
        }),
        label: sort_label(sort.key).into(),
        tooltip: Some(labels::SORT),
        width: SORT_MENU_WIDTH,
        disabled: false,
    }
    .render(app, sort_entries, cx)
}

/// Takes the place of the play row while songs are selected.
fn selection_bar(app: &Desktop, cx: &Context<Desktop>) -> gpui::Div {
    let total: i64 = app
        .selected_tracks()
        .iter()
        .map(|track| track.duration_ms.unwrap_or(0).max(0))
        .sum();
    let count = labels::SELECTED_COUNT.replace("{count}", &app.selection.len().to_string());
    div()
        .flex_1()
        .min_w_0()
        .flex()
        .items_center()
        .gap_3()
        .child(play_button(
            "play-selected",
            PLAY_BUTTON,
            labels::PLAY_SELECTED,
            cx.listener(|app, _, window, cx| {
                let external = app.page == Page::Folder;
                app.play_tracks(app.selected_tracks().into(), 0, external, window, cx);
                app.clear_selection(cx);
            }),
        ))
        .child(
            div()
                .flex_1()
                .min_w_0()
                .truncate()
                .font_weight(FontWeight::SEMIBOLD)
                .child(meta_line(&[&count, &minutes(total)])),
        )
        .child(
            pill_button("select-all", Glyph::Check, labels::SELECT_ALL, false)
                .on_click(cx.listener(|app, _, _, cx| app.select_all(cx))),
        )
        .child(
            DropdownButton {
                id: "selection-actions",
                icon: None,
                label: labels::ACTIONS.into(),
                tooltip: None,
                width: menu::WIDTH,
                disabled: false,
            }
            .render(
                app,
                |app| song_menu::selection_entries(app, app.page == Page::Folder),
                cx,
            ),
        )
        .child(
            icon_button("clear-selection", Glyph::Close, labels::CLEAR_SELECTION).on_click(
                cx.listener(|app, _, _, cx| {
                    app.clear_selection(cx);
                }),
            ),
        )
}

fn sort_entries(app: &Desktop) -> Vec<Entry> {
    let sort = app.track_sort;
    let mut entries = vec![Entry::Caption(labels::SORT_BY.into())];
    entries.extend(TrackSortKey::ALL.into_iter().map(|key| {
        Entry::item(
            sort_label(key),
            None,
            Mark::checked(sort.key == key),
            move |app, _, cx| {
                // A new key starts from the direction it reads best in.
                let descending = key.natural_descending();
                app.set_track_sort(TrackSort { key, descending }, cx)
            },
        )
    }));
    if sort.key.has_direction() {
        entries.push(Entry::Gap);
        entries.push(Entry::Caption(labels::SORT_ORDER.into()));
        let [ascending, descending] = direction_labels(sort.key);
        entries.extend([(ascending, false), (descending, true)].into_iter().map(
            |(label, down)| {
                Entry::item(
                    label,
                    None,
                    Mark::checked(sort.descending == down),
                    move |app, _, cx| {
                        app.set_track_sort(
                            TrackSort {
                                descending: down,
                                ..app.track_sort
                            },
                            cx,
                        )
                    },
                )
            },
        ));
    }
    entries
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
            div()
                .id(id)
                .h(px(PILL_HEIGHT))
                .px_4()
                .flex()
                .items_center()
                .rounded_full()
                .text_sm()
                .font_weight(FontWeight::MEDIUM)
                .cursor_pointer()
                .child(label)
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

/// Lays out the shared columns. `in_list` rows clamp with an ellipsis, which GPUI only does
/// reliably where the list hands text a definite width; the header stays on one line instead.
fn columns_row(
    lead: impl IntoElement,
    title: impl IntoElement,
    artist: Option<impl IntoElement>,
    album: Option<impl IntoElement>,
    time: &str,
    in_list: bool,
) -> gpui::Div {
    let cell = move |content: AnyElement| {
        let cell = div().min_w_0();
        if in_list {
            cell.line_clamp(1).text_ellipsis().child(content)
        } else {
            cell.whitespace_nowrap().overflow_hidden().child(content)
        }
    };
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
                    .w(gpui::relative(0.26))
                    .flex_none()
                    .min_w_0()
                    .child(cell(artist.into_any_element())),
            )
        })
        .when_some(album, |row, album| {
            row.child(
                div()
                    .w(gpui::relative(0.24))
                    .flex_none()
                    .min_w_0()
                    .child(cell(album.into_any_element())),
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
    album_page: bool,
    window: &mut Window,
    cx: &mut Context<Desktop>,
) -> impl IntoElement + use<> {
    let hit = app.visible[index];
    let track_index = hit.index;
    let external = app.page == Page::Folder;
    let catalog = app.catalog();
    let lyric_tooltip = catalog
        .search
        .lyric_line(hit)
        .map(|line| SharedString::from(labels::SEARCH_LYRICS_INCLUDES.replace("{line}", line)));
    let track = catalog.tracks[track_index].clone();
    let album_key = (!external)
        .then(|| app.saved.album_of(&track).map(|album| album.key.clone()))
        .flatten();
    let artist_key = track.artist.trim().to_lowercase();
    let artist_linked = !external && app.saved.artist(&artist_key).is_some();
    let cover = (!album_page)
        .then(|| app.artwork.get(&track, false, window, cx))
        .flatten();
    let favorite = app.saved.favorites.contains(&track.filename);
    // A suggest-less track keeps its broken heart in view, like a favourite's heart.
    let marked = favorite || app.saved.suggest_less.contains(&track.filename);
    let favorite_filename = track.filename.clone();
    let menu_track = track.clone();
    let playing = app
        .playback
        .current()
        .is_some_and(|current| current.path == track.path);
    let selected = app.selection.contains(&track);
    let selecting = !app.selection.is_empty();
    let time = track
        .duration_ms
        .and_then(|ms| u64::try_from(ms).ok())
        .map(|ms| time_label(Duration::from_millis(ms)))
        .unwrap_or_default();

    let name = div()
        .line_clamp(1)
        .text_ellipsis()
        .text_size(px(14.0))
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
        .child(title(&track).to_owned());
    let track_title = div()
        .flex()
        .min_w_0()
        .items_center()
        .gap_3()
        .when(!album_page, |row| {
            row.child(artwork(cover, THUMB_SIZE, Glyph::Music))
        })
        .child(div().min_w_0().flex_1().flex().flex_col().child(name).when(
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
        ))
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
            if selected {
                return cell.child(glyph(Glyph::Check).text_color(rgb(color::accent_text())));
            }
            if playing {
                return cell.child(equalizer(animate));
            }
            cell.child(
                div()
                    .text_xs()
                    .text_color(rgb(color::DIM))
                    .when(!selecting, |number| {
                        number.group_hover("track-row", |number| number.invisible())
                    })
                    .child((index + 1).to_string()),
            )
            .when(!selecting, |cell| {
                cell.child(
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
            })
        });

    let artist_cell = (columns != Columns::Compact).then(|| {
        let artist_key = artist_key.clone();
        let name = track.artist.clone();
        if artist_linked {
            link(("row-artist", index), name)
                .on_click(cx.listener(move |app, event: &ClickEvent, window, cx| {
                    cx.stop_propagation();
                    if app.click_selects(event.modifiers()) {
                        return app.press_row(index, event.modifiers(), window, cx);
                    }
                    app.navigate(Page::Artist(artist_key.clone()), window, cx)
                }))
                .into_any_element()
        } else {
            div().child(name).into_any_element()
        }
    });
    let album_cell = (columns == Columns::Full && !album_page).then(|| {
        let name = track.album.clone();
        match album_key.clone() {
            Some(key) => link(("row-album", index), name)
                .on_click(cx.listener(move |app, event: &ClickEvent, window, cx| {
                    cx.stop_propagation();
                    if app.click_selects(event.modifiers()) {
                        return app.press_row(index, event.modifiers(), window, cx);
                    }
                    app.navigate(Page::Album(key.clone()), window, cx)
                }))
                .into_any_element(),
            None => div().child(name).into_any_element(),
        }
    });

    let row = columns_row(lead, track_title, artist_cell, album_cell, &time, true)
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
                    .when(!marked, |cell| {
                        cell.opacity(0.0)
                            .group_hover("track-row", |cell| cell.opacity(1.0))
                    })
                    .child(
                        super::heart(app, "favorite", &favorite_filename, FAVORITE_BUTTON, true)
                            .when(app.can_edit_library(), |button| {
                                button.on_click(cx.listener(move |app, _, _, cx| {
                                    cx.stop_propagation();
                                    app.press_heart(favorite_filename.clone(), true, cx);
                                }))
                            }),
                    ),
            )
        })
        .h(px(ROW_HEIGHT))
        .rounded_lg()
        .id(index)
        .when_some(lyric_tooltip, |row, tooltip| {
            row.tooltip(move |window, cx| {
                Tooltip::new(tooltip.clone())
                    .max_w(px(TOOLTIP_WIDTH))
                    .build(window, cx)
            })
        })
        .cursor_pointer()
        .map(|row| {
            if selected {
                return row.bg(rgb(color::selected()));
            }
            row.when(playing, |row| row.bg(rgb(color::hover())))
                .hover(|row| row.bg(rgb(color::surface())))
                .active(|row| row.bg(rgb(color::raised())))
        })
        .on_click(cx.listener(move |app, event: &ClickEvent, window, cx| {
            app.press_row(index, event.modifiers(), window, cx)
        }));
    row.on_mouse_down(
        MouseButton::Right,
        cx.listener(move |app, event: &MouseDownEvent, _, cx| {
            let entries = song_menu::row_entries(app, &menu_track, external);
            app.open_menu(Host::Pointer(event.position), menu::WIDTH, entries, cx);
        }),
    )
}
