//! Album and artist grids, and the cards the home shelves share with them.

use std::{ops::Range, rc::Rc};

use gpui::{
    AnyElement, Context, FontWeight, IntoElement, Window, div, prelude::*, px, rgb, uniform_list,
};
use gpui_component::scroll::ScrollableElement;

use super::{
    DISPLAY_SIZE, Desktop, GRID_GAP, Glyph, Layout, PAGE_PAD, album_count, artwork, color, labels,
    page_title, panel_empty, play_button, portrait, track_count,
};
use crate::{Page, artwork::Size};

/// Title and byline under a card's cover.
const CARD_TEXT: f32 = 46.0;
const CARD_PLAY: f32 = 44.0;

pub fn albums(app: &mut Desktop, layout: Layout, cx: &mut Context<Desktop>) -> AnyElement {
    let query = app.search.read(cx).value().trim().to_lowercase();
    let matches: Rc<[usize]> = app
        .saved
        .albums
        .iter()
        .enumerate()
        .filter(|(_, album)| {
            query.is_empty()
                || album.title.to_lowercase().contains(&query)
                || album.artist.to_lowercase().contains(&query)
        })
        .map(|(position, _)| position)
        .collect();
    grid_page(
        app,
        layout,
        labels::ALBUMS,
        album_count(matches.len()),
        matches,
        labels::NO_ALBUMS,
        Glyph::Album,
        cx,
        album_card,
    )
}

pub fn artists(app: &mut Desktop, layout: Layout, cx: &mut Context<Desktop>) -> AnyElement {
    let query = app.search.read(cx).value().trim().to_lowercase();
    let matches: Rc<[usize]> = app
        .saved
        .artists
        .iter()
        .enumerate()
        .filter(|(_, artist)| query.is_empty() || artist.name.to_lowercase().contains(&query))
        .map(|(position, _)| position)
        .collect();
    let count = matches.len();
    grid_page(
        app,
        layout,
        labels::ARTISTS,
        if count == 1 {
            labels::ARTIST_COUNT_ONE.to_owned()
        } else {
            labels::ARTISTS_COUNT.replace("{count}", &count.to_string())
        },
        matches,
        labels::NO_ARTISTS,
        Glyph::Artist,
        cx,
        artist_card,
    )
}

type Card = fn(&mut Desktop, usize, f32, &mut Window, &mut Context<Desktop>) -> AnyElement;

#[allow(
    clippy::too_many_arguments,
    reason = "One page shape shared by two grids"
)]
fn grid_page(
    app: &mut Desktop,
    layout: Layout,
    title: &'static str,
    meta: String,
    items: Rc<[usize]>,
    empty: &'static str,
    icon: Glyph,
    cx: &mut Context<Desktop>,
    card: Card,
) -> AnyElement {
    let (per_row, width) = layout.grid();
    let rows = items.len().div_ceil(per_row);
    let row_height = width + CARD_TEXT + GRID_GAP + 12.0;
    div()
        .flex()
        .flex_col()
        .flex_1()
        .min_w_0()
        .min_h_0()
        .child(
            div()
                .flex_none()
                .px(px(PAGE_PAD))
                .pt_4()
                .pb_6()
                .flex()
                .flex_col()
                .gap_2()
                .child(page_title(title, DISPLAY_SIZE))
                .child(
                    div()
                        .text_sm()
                        .text_color(rgb(color::MUTED))
                        .when(items.is_empty(), |meta| meta.invisible())
                        .child(meta),
                ),
        )
        .map(|page| {
            if items.is_empty() {
                let message = if app.loading_library {
                    labels::LOADING
                } else {
                    empty
                };
                return page.child(div().flex_1().child(panel_empty(icon, message)));
            }
            page.child(
                div()
                    .relative()
                    .flex_1()
                    .min_h_0()
                    .px(px(PAGE_PAD))
                    .child(
                        uniform_list(
                            "grid",
                            rows,
                            cx.processor(move |app, range: Range<usize>, window, cx| {
                                range
                                    .map(|row| {
                                        let start = row * per_row;
                                        let end = (start + per_row).min(items.len());
                                        div().h(px(row_height)).flex().gap(px(GRID_GAP)).children(
                                            items[start..end]
                                                .iter()
                                                .map(|&item| card(app, item, width, window, cx)),
                                        )
                                    })
                                    .collect()
                            }),
                        )
                        .size_full()
                        .track_scroll(app.grid_scroll.clone()),
                    )
                    .vertical_scrollbar(&app.grid_scroll),
            )
        })
        .into_any_element()
}

/// Cover, title and artist; hovering shows a play button that starts the album in place.
pub(crate) fn album_card(
    app: &mut Desktop,
    position: usize,
    width: f32,
    window: &mut Window,
    cx: &mut Context<Desktop>,
) -> AnyElement {
    let album = &app.saved.albums[position];
    let key = album.key.clone();
    let title = album.title.clone();
    let artist = album.artist.clone();
    let tracks = album.tracks.clone();
    let first = app.saved.tracks[album.tracks[0]].clone();
    let cover = app.artwork.sized(&first, Size::Card, window, cx);
    card_shell(
        ("album-card", position),
        artwork(cover, width, Glyph::Album).shadow_lg(),
        title,
        artist,
        width,
        false,
        Some(play_button(
            ("album-play", position),
            CARD_PLAY,
            labels::PLAY,
            cx.listener(move |app, _, window, cx| {
                cx.stop_propagation();
                app.play_library(&tracks, window, cx);
            }),
        )),
    )
    .on_click(
        cx.listener(move |app, _, window, cx| app.navigate(Page::Album(key.clone()), window, cx)),
    )
    .into_any_element()
}

pub(crate) fn artist_card(
    app: &mut Desktop,
    position: usize,
    width: f32,
    window: &mut Window,
    cx: &mut Context<Desktop>,
) -> AnyElement {
    let artist = &app.saved.artists[position];
    let key = artist.key.clone();
    let name = artist.name.clone();
    let meta = if artist.albums.is_empty() {
        track_count(artist.tracks.len())
    } else {
        album_count(artist.albums.len())
    };
    let first = app.saved.tracks[artist.tracks[0]].clone();
    let cover = app.artwork.sized(&first, Size::Card, window, cx);
    card_shell(
        ("artist-card", position),
        portrait(cover, width).shadow_lg(),
        name,
        meta,
        width,
        true,
        None,
    )
    .on_click(
        cx.listener(move |app, _, window, cx| app.navigate(Page::Artist(key.clone()), window, cx)),
    )
    .into_any_element()
}

pub(crate) fn card_shell(
    id: impl Into<gpui::ElementId>,
    art: gpui::Div,
    title: String,
    byline: String,
    width: f32,
    centered: bool,
    play: Option<gpui::Stateful<gpui::Div>>,
) -> gpui::Stateful<gpui::Div> {
    let line = move |text: String| {
        div()
            .w(px(width))
            .truncate()
            .when(centered, |line| line.text_center())
            .child(text)
    };
    div()
        .id(id)
        .w(px(width))
        .flex_none()
        .flex()
        .flex_col()
        .gap_2p5()
        .group("card")
        .cursor_pointer()
        .child(
            div()
                .relative()
                .child(art)
                // Lifts slightly on hover by dimming everything else instead of moving.
                .child(
                    div()
                        .absolute()
                        .top_0()
                        .left_0()
                        .size_full()
                        .rounded_lg()
                        .bg(gpui::Rgba {
                            a: 0.0,
                            ..rgb(color::frame())
                        })
                        .group_hover("card", |veil| {
                            veil.bg(gpui::Rgba {
                                a: 0.18,
                                ..rgb(color::frame())
                            })
                        }),
                )
                .when_some(play, |art, play| {
                    art.child(
                        div()
                            .absolute()
                            .right_2()
                            .bottom_2()
                            .invisible()
                            .group_hover("card", |slot| slot.visible())
                            .child(play.shadow_lg()),
                    )
                }),
        )
        .child(
            div()
                .flex()
                .flex_col()
                .gap_0p5()
                .child(
                    line(title)
                        .text_sm()
                        .font_weight(FontWeight::SEMIBOLD)
                        .text_color(rgb(color::TEXT)),
                )
                .child(line(byline).text_xs().text_color(rgb(color::MUTED))),
        )
}
