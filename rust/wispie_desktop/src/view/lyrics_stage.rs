use std::sync::Arc;

use gpui::{
    Animation, AnimationExt, Context, FontWeight, IntoElement, RenderImage, Rgba, div,
    ease_out_quint, prelude::*, px, rgb,
};

use super::{Desktop, Glyph, TITLEBAR_HEIGHT, artwork, color, icon_button, labels, panel};
use crate::{library::title, theme::motion};

/// Stage width from which the cover column fits beside the lyrics.
pub const WIDE: f32 = 880.0;
const COVER: f32 = 300.0;
const GUTTER: f32 = 56.0;
const LYRICS_MAX_WIDTH: f32 = 760.0;

fn white(alpha: f32) -> Rgba {
    Rgba {
        a: alpha,
        ..rgb(color::TEXT)
    }
}

pub fn render(
    app: &Desktop,
    cover: Option<Arc<RenderImage>>,
    wide: bool,
    cx: &Context<Desktop>,
) -> impl IntoElement {
    let track = app.playback.current();
    panel()
        .flex_1()
        .min_w_0()
        .h_full()
        .flex_row()
        .bg(rgb(color::stage()))
        .when(wide, |stage| {
            stage.child(
                div()
                    .w(px(COVER + GUTTER * 2.0))
                    .flex_none()
                    .h_full()
                    .flex()
                    .flex_col()
                    .justify_center()
                    .px(px(GUTTER))
                    .gap_6()
                    .child(
                        artwork(cover, COVER, Glyph::Album)
                            .shadow_2xl()
                            .with_animation(
                                "stage-cover",
                                Animation::new(motion::STAGE).with_easing(ease_out_quint()),
                                |cover, delta| cover.opacity(delta).mt(px(24.0 * (1.0 - delta))),
                            ),
                    )
                    .child(
                        div()
                            .w(px(COVER))
                            .flex()
                            .flex_col()
                            .gap_1()
                            .child(
                                div()
                                    .w(px(COVER))
                                    .line_clamp(2)
                                    .text_ellipsis()
                                    .text_2xl()
                                    .line_height(gpui::relative(1.2))
                                    .font_weight(FontWeight::BOLD)
                                    .child(track.map_or("", title).to_owned()),
                            )
                            .when_some(track, |info, track| {
                                info.child(
                                    div()
                                        .w(px(COVER))
                                        .truncate()
                                        .text_base()
                                        .font_weight(FontWeight::MEDIUM)
                                        .text_color(white(0.72))
                                        .child(track.artist.clone()),
                                )
                                .child(
                                    div()
                                        .w(px(COVER))
                                        .truncate()
                                        .text_sm()
                                        .text_color(white(0.46))
                                        .child(track.album.clone()),
                                )
                            }),
                    ),
            )
        })
        .child(
            div()
                .flex_1()
                .min_w_0()
                .h_full()
                .pt(px(TITLEBAR_HEIGHT))
                .pl(px(if wide { 8.0 } else { GUTTER }))
                .pr(px(GUTTER))
                .child(
                    div()
                        .size_full()
                        .max_w(px(LYRICS_MAX_WIDTH))
                        .relative()
                        .child(app.lyrics.clone()),
                ),
        )
        .child(
            div().absolute().top_3().right_3().child(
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
