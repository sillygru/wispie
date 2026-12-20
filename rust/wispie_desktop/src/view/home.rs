//! The landing page: what is playing, then shelves into the rest of the library.

use gpui::{
    AnyElement, Context, FontWeight, IntoElement, SharedString, Window, div, prelude::*, px, rgb,
};
use gpui_component::scroll::ScrollableElement;

use super::{
    DISPLAY_SIZE, Desktop, GRID_GAP, Glyph, HERO_TITLE_SIZE, Layout, PAGE_PAD, PLAY_BUTTON,
    accent_button, album_count, artwork, collections, color, eyebrow, labels, link, meta_line,
    page_title, panel_empty, pill_button, section_title, track_count,
};
use crate::{Page, artwork::Size, library::title};

const SPOTLIGHT_COVER: f32 = 200.0;

pub fn render(
    app: &mut Desktop,
    layout: Layout,
    window: &mut Window,
    cx: &mut Context<Desktop>,
) -> AnyElement {
    if app.saved.tracks.is_empty() {
        let message = if app.loading_library {
            labels::LOADING
        } else {
            labels::NO_LIBRARY
        };
        return div()
            .flex_1()
            .flex()
            .flex_col()
            .items_center()
            .justify_center()
            .gap_2()
            .child(div().h(px(200.0)).child(panel_empty(Glyph::Music, message)))
            .when(!app.loading_library, |page| {
                page.child(
                    pill_button(
                        "home-open-folder",
                        Glyph::FolderAdd,
                        labels::OPEN_FOLDER,
                        true,
                    )
                    .on_click(cx.listener(|app, _, _, cx| app.open_folder(cx))),
                )
            })
            .into_any_element();
    }

    let (per_row, width) = layout.grid();
    let spotlight = spotlight(app, window, cx);

    let playlists: Vec<_> = app
        .saved
        .playlists
        .iter()
        .filter(|playlist| !playlist.tracks.is_empty() && !app.home_hidden.contains(&playlist.id))
        .take(per_row)
        .map(|playlist| {
            (
                playlist.id.clone(),
                playlist.name.clone(),
                playlist.tracks.clone(),
            )
        })
        .collect();
    let playlist_cards: Vec<_> = playlists
        .into_iter()
        .enumerate()
        .map(|(position, (id, name, tracks))| {
            let first = app.saved.tracks[tracks[0]].clone();
            let cover = app.artwork.sized(&first, Size::Card, window, cx);
            let count = track_count(tracks.len());
            collections::card_shell(
                ("playlist-card", position),
                artwork(cover, width, Glyph::Playlist).shadow_lg(),
                collections::CardText {
                    title: name,
                    byline: count,
                    round: false,
                },
                width,
                Some(super::play_button(
                    ("playlist-play", position),
                    44.0,
                    labels::PLAY,
                    cx.listener(move |app, _, window, cx| {
                        cx.stop_propagation();
                        app.play_library(&tracks, window, cx);
                    }),
                )),
                app,
                cx,
            )
            .on_click(cx.listener(move |app, _, window, cx| {
                app.navigate(Page::Playlist(id.clone()), window, cx)
            }))
            .into_any_element()
        })
        .collect();

    // Albums and artists you favourite most come first, then the biggest.
    let mut albums: Vec<usize> = (0..app.saved.albums.len()).collect();
    albums.sort_by_cached_key(|&position| {
        let album = &app.saved.albums[position];
        let favorites = album
            .tracks
            .iter()
            .filter(|&&index| app.saved.is_favorite(index))
            .count();
        (
            std::cmp::Reverse(favorites),
            std::cmp::Reverse(album.tracks.len()),
        )
    });
    let album_cards: Vec<_> = albums
        .into_iter()
        .take(per_row)
        .map(|position| collections::album_card(app, position, width, window, cx))
        .collect();

    let mut artists: Vec<usize> = (0..app.saved.artists.len()).collect();
    artists.sort_by_cached_key(|&position| {
        let artist = &app.saved.artists[position];
        let favorites = artist
            .tracks
            .iter()
            .filter(|&&index| app.saved.is_favorite(index))
            .count();
        (
            std::cmp::Reverse(favorites),
            std::cmp::Reverse(artist.tracks.len()),
        )
    });
    let artist_cards: Vec<_> = artists
        .into_iter()
        .take(per_row)
        .map(|position| collections::artist_card(app, position, width, window, cx))
        .collect();

    div()
        .relative()
        .flex_1()
        .min_w_0()
        .min_h_0()
        .child(
            div()
                .id("home")
                .size_full()
                .overflow_y_scroll()
                .track_scroll(&app.home_scroll)
                .pb_10()
                .flex()
                .flex_col()
                .gap_10()
                .child(spotlight)
                .when(!playlist_cards.is_empty(), |page| {
                    page.child(shelf(labels::PLAYLISTS, None, playlist_cards, cx))
                })
                .when(!album_cards.is_empty(), |page| {
                    page.child(shelf(labels::ALBUMS, Some(Page::Albums), album_cards, cx))
                })
                .when(!artist_cards.is_empty(), |page| {
                    page.child(shelf(
                        labels::ARTISTS,
                        Some(Page::Artists),
                        artist_cards,
                        cx,
                    ))
                }),
        )
        .vertical_scrollbar(&app.home_scroll)
        .into_any_element()
}

/// The playing track at poster size, or a way to start when nothing plays.
fn spotlight(app: &mut Desktop, window: &mut Window, cx: &mut Context<Desktop>) -> AnyElement {
    let Some(track) = app.playback.current().cloned() else {
        let meta = meta_line(&[
            &track_count(app.saved.all_tracks.len()),
            &album_count(app.saved.albums.len()),
        ]);
        let all = app.saved.all_tracks.clone();
        return div()
            .px(px(PAGE_PAD))
            .pt_4()
            .flex()
            .flex_col()
            .gap_2()
            .child(page_title(labels::HOME, DISPLAY_SIZE))
            .child(div().text_sm().text_color(rgb(color::MUTED)).child(meta))
            .child(div().pt_4().child(
                pill_button("home-shuffle", Glyph::Shuffle, labels::SHUFFLE, true).on_click(
                    cx.listener(move |app, _, window, cx| app.shuffle_library(&all, window, cx)),
                ),
            ))
            .into_any_element();
    };
    let cover = app.artwork.sized(&track, Size::Large, window, cx);
    let album_key = app.saved.album_of(&track).map(|album| album.key.clone());
    let artist_key = track.artist.trim().to_lowercase();
    let has_artist = app.saved.artist(&artist_key).is_some();
    let playing = app.playback.playing();
    div()
        .px(px(PAGE_PAD))
        .pt_2()
        .flex()
        .items_end()
        .gap_8()
        .child(artwork(cover, SPOTLIGHT_COVER, Glyph::Album).shadow_2xl())
        .child(
            div()
                .flex_1()
                .min_w_0()
                .flex()
                .flex_col()
                .gap_2()
                .child(eyebrow(labels::NOW_PLAYING))
                .child(page_title(title(&track), HERO_TITLE_SIZE))
                .child(
                    div()
                        .flex()
                        .flex_wrap()
                        .items_center()
                        .gap_2()
                        .text_sm()
                        .child(div().font_weight(FontWeight::BOLD).map(|line| {
                            if has_artist {
                                line.child(link("spotlight-artist", track.artist.clone()).on_click(
                                    cx.listener(move |app, _, window, cx| {
                                        app.navigate(Page::Artist(artist_key.clone()), window, cx)
                                    }),
                                ))
                            } else {
                                line.child(track.artist.clone())
                            }
                        }))
                        .when_some(album_key, |line, key| {
                            line.child(div().opacity(0.6).child("\u{00b7}")).child(
                                div().opacity(0.8).child(
                                    link("spotlight-album", track.album.clone()).on_click(
                                        cx.listener(move |app, _, window, cx| {
                                            app.navigate(Page::Album(key.clone()), window, cx)
                                        }),
                                    ),
                                ),
                            )
                        }),
                )
                .child(
                    div()
                        .pt_3()
                        .flex()
                        .items_center()
                        .gap_3()
                        .child(accent_button(
                            "spotlight-toggle",
                            PLAY_BUTTON,
                            if playing { Glyph::Pause } else { Glyph::Play },
                            if playing { labels::PAUSE } else { labels::PLAY },
                            cx.listener(|app, _, window, cx| app.toggle(window, cx)),
                        ))
                        .child(
                            pill_button(
                                "spotlight-lyrics",
                                Glyph::Lyrics,
                                labels::FULL_SCREEN_LYRICS,
                                false,
                            )
                            .on_click(
                                cx.listener(|app, _, window, cx| app.toggle_lyrics(window, cx)),
                            ),
                        ),
                ),
        )
        .into_any_element()
}

fn shelf(
    title: &'static str,
    all: Option<Page>,
    cards: Vec<AnyElement>,
    cx: &Context<Desktop>,
) -> impl IntoElement {
    div()
        .px(px(PAGE_PAD))
        .flex()
        .flex_col()
        .gap_4()
        .child(
            div()
                .flex()
                .items_end()
                .child(section_title(title).flex_1())
                .when_some(all, |header, page| {
                    header.child(
                        div()
                            .text_sm()
                            .font_weight(FontWeight::SEMIBOLD)
                            .text_color(rgb(color::MUTED))
                            .child(
                                link(
                                    SharedString::from(format!("see-all-{title}")),
                                    labels::SEE_ALL,
                                )
                                .on_click(cx.listener(
                                    move |app, _, window, cx| {
                                        app.navigate(page.clone(), window, cx)
                                    },
                                )),
                            ),
                    )
                }),
        )
        .child(div().flex().gap(px(GRID_GAP)).children(cards))
}
