use std::sync::Arc;

use gpui::{
    Animation, AnimationExt, Context, FontWeight, IntoElement, RenderImage, Rgba, div,
    ease_out_quint, prelude::*, px, rgb,
};

use super::{
    Desktop, Glyph, TITLEBAR_HEIGHT, artwork, color, icon_button, labels, panel,
    transport::TRANSPORT_HEIGHT,
};
use wispie_core::LibraryTrack;

use crate::{library::title, theme::motion};

/// Stage width from which the cover column fits beside the lyrics.
const WIDE: f32 = 880.0;
const COVER_MIN: f32 = 240.0;
const COVER_MAX: f32 = 460.0;
const SOLO_COVER_MAX: f32 = 400.0;
const HEADER_COVER: f32 = 56.0;
const GUTTER: f32 = 56.0;
const COLUMN_GAP: f32 = 72.0;
const LYRICS_MAX_WIDTH: f32 = 720.0;

fn white(alpha: f32) -> Rgba {
    Rgba {
        a: alpha,
        ..rgb(color::TEXT)
    }
}

pub fn render(
    app: &Desktop,
    cover: Option<Arc<RenderImage>>,
    width: f32,
    height: f32,
    cx: &Context<Desktop>,
) -> impl IntoElement {
    let track = app.playback.current();
    let stage_height = height - TRANSPORT_HEIGHT;
    let missing = track.is_none() || app.lyrics.read(cx).missing();
    let body = if missing {
        solo(track, cover, width, stage_height, cx).into_any_element()
    } else if width >= WIDE {
        split(app, track, cover, width, stage_height).into_any_element()
    } else {
        stacked(app, track, cover).into_any_element()
    };
    panel()
        .flex_1()
        .min_w_0()
        .h_full()
        .relative()
        .bg(rgb(color::stage()))
        .child(body)
        .child(
            div()
                .absolute()
                .top_3()
                .right_3()
                .flex()
                .items_center()
                .gap_1()
                .children(super::lyrics_search::controls(app, cx))
                .child(
                    icon_button(
                        "close-lyrics",
                        Glyph::ArrowDown,
                        labels::CLOSE_FULL_SCREEN_LYRICS,
                    )
                    .on_click(cx.listener(|app, _, window, cx| app.toggle_lyrics(window, cx))),
                ),
        )
        .with_animation(
            "lyrics-stage",
            Animation::new(motion::SWAP).with_easing(ease_out_quint()),
            |stage, delta| stage.opacity(delta),
        )
}

/// Cover beside the lyrics; the pair is centred so a wide window has no dead right half.
fn split(
    app: &Desktop,
    track: Option<&LibraryTrack>,
    cover: Option<Arc<RenderImage>>,
    width: f32,
    height: f32,
) -> gpui::Div {
    let edge = (height * 0.46)
        .min((width - GUTTER * 2.0 - COLUMN_GAP) * 0.4)
        .clamp(COVER_MIN, COVER_MAX);
    div()
        .size_full()
        .flex()
        .justify_center()
        .px(px(GUTTER))
        .child(
            div()
                .h_full()
                .w_full()
                .max_w(px(edge + COLUMN_GAP + LYRICS_MAX_WIDTH))
                .flex()
                .flex_row()
                .gap(px(COLUMN_GAP))
                .child(
                    div()
                        .flex_none()
                        .w(px(edge))
                        .h_full()
                        .flex()
                        .flex_col()
                        .justify_center()
                        .gap_6()
                        .child(rising_cover(cover, edge))
                        .child(details(track, edge, false)),
                )
                .child(
                    div()
                        .flex_1()
                        .min_w_0()
                        .h_full()
                        .pt(px(TITLEBAR_HEIGHT))
                        .relative()
                        .child(app.lyrics.clone()),
                ),
        )
}

/// Narrow windows keep the lyrics full width under a compact now-playing header.
fn stacked(
    app: &Desktop,
    track: Option<&LibraryTrack>,
    cover: Option<Arc<RenderImage>>,
) -> gpui::Div {
    div()
        .size_full()
        .flex()
        .flex_col()
        .pt(px(TITLEBAR_HEIGHT.max(16.0)))
        .px(px(GUTTER * 0.6))
        .child(
            div()
                .flex_none()
                .flex()
                .items_center()
                .gap_4()
                .pr_12()
                .pb_2()
                .child(artwork(cover, HEADER_COVER, Glyph::Album).shadow_lg())
                .child(
                    div()
                        .flex_1()
                        .min_w_0()
                        .flex()
                        .flex_col()
                        .gap_0p5()
                        .child(
                            div()
                                .truncate()
                                .text_lg()
                                .font_weight(FontWeight::BOLD)
                                .child(track.map_or("", title).to_owned()),
                        )
                        .when_some(track, |info, track| {
                            info.child(
                                div()
                                    .truncate()
                                    .text_sm()
                                    .text_color(white(0.68))
                                    .child(track.artist.clone()),
                            )
                        }),
                ),
        )
        .child(
            div()
                .flex_1()
                .min_h_0()
                .w_full()
                .max_w(px(LYRICS_MAX_WIDTH))
                .relative()
                .child(app.lyrics.clone()),
        )
}

/// Nothing to sing along to: the cover takes the stage, with a quiet note below.
fn solo(
    track: Option<&LibraryTrack>,
    cover: Option<Arc<RenderImage>>,
    width: f32,
    height: f32,
    cx: &Context<Desktop>,
) -> gpui::Div {
    let edge = (height * 0.48)
        .min(width - GUTTER * 2.0)
        .clamp(COVER_MIN * 0.6, SOLO_COVER_MAX);
    let note = if track.is_some() {
        labels::LYRICS_UNAVAILABLE
    } else {
        labels::PICK_TRACK
    };
    div()
        .size_full()
        .flex()
        .flex_col()
        .items_center()
        .justify_center()
        .gap_6()
        .px(px(GUTTER))
        .pt(px(TITLEBAR_HEIGHT))
        .child(rising_cover(cover, edge))
        .child(details(track, (edge * 1.6).min(width - GUTTER * 2.0), true))
        .child(
            div()
                .flex()
                .items_center()
                .gap_2()
                .px_4()
                .py_2()
                .rounded_full()
                .bg(white(0.08))
                .text_sm()
                .text_color(white(0.72))
                .child(
                    Glyph::Lyrics
                        .icon()
                        .size(px(16.0))
                        .text_color(rgb(color::accent_text())),
                )
                .child(note),
        )
        .when(track.is_some(), |stage| {
            stage.child(
                super::pill_button(
                    "stage-find-lyrics",
                    Glyph::Search,
                    labels::FIND_LYRICS_ONLINE,
                    true,
                )
                .on_click(cx.listener(|app, _, window, cx| app.find_playing_lyrics(window, cx))),
            )
        })
}

fn rising_cover(cover: Option<Arc<RenderImage>>, edge: f32) -> impl IntoElement {
    artwork(cover, edge, Glyph::Album)
        .shadow_2xl()
        .with_animation(
            "stage-cover",
            Animation::new(motion::STAGE).with_easing(ease_out_quint()),
            |cover, delta| cover.opacity(delta).mt(px(24.0 * (1.0 - delta))),
        )
}

fn details(track: Option<&LibraryTrack>, width: f32, centred: bool) -> gpui::Div {
    let line = move || {
        div()
            .w(px(width))
            .truncate()
            .when(centred, |line| line.text_center())
    };
    div()
        .w(px(width))
        .flex()
        .flex_col()
        .gap_1()
        .when(centred, |info| info.items_center())
        .when_some(track, |info, track| {
            info.child(
                div()
                    .w(px(width))
                    .line_clamp(2)
                    .text_ellipsis()
                    .when(centred, |line| line.text_center())
                    .text_3xl()
                    .line_height(gpui::relative(1.15))
                    .font_weight(FontWeight::EXTRA_BOLD)
                    .child(title(track).to_owned()),
            )
            .child(
                line()
                    .mt_1()
                    .text_lg()
                    .font_weight(FontWeight::MEDIUM)
                    .text_color(white(0.74))
                    .child(track.artist.clone()),
            )
            .child(
                line()
                    .text_sm()
                    .text_color(white(0.48))
                    .child(track.album.clone()),
            )
        })
}
