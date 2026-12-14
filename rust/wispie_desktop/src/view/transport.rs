use gpui::{Context, FontWeight, IntoElement, MouseButton, RenderImage, div, prelude::*, px, rgb};
use gpui_component::{Disableable, Sizable, button::Button, slider::Slider, tooltip::Tooltip};
use std::sync::Arc;

use wispie_core::LibraryList;

use super::{Desktop, FRAME_GAP, Glyph, artwork, color, icon_button, labels, time_label};
use crate::library::title;

const TRANSPORT_THUMB: f32 = 56.0;
const TRANSPORT_HEIGHT: f32 = 92.0;
const PLAY_SIZE: f32 = 42.0;
const PLAY_ICON: f32 = 20.0;
const SKIP_SIZE: f32 = 36.0;
const TIME_WIDTH: f32 = 44.0;
const SEEK_MAX_WIDTH: f32 = 600.0;
const VOLUME_WIDTH: f32 = 112.0;

pub fn render(
    app: &Desktop,
    cover: Option<Arc<RenderImage>>,
    panel_visible: bool,
    cx: &Context<Desktop>,
) -> impl IntoElement {
    let current = app.playback.current();
    div()
        .flex_none()
        .h(px(TRANSPORT_HEIGHT))
        .flex()
        .items_center()
        .gap_6()
        .px(px(FRAME_GAP + 12.0))
        .bg(rgb(color::frame()))
        .child(
            div()
                .flex_1()
                .min_w_0()
                .flex()
                .items_center()
                .gap_3()
                .child(artwork(cover, TRANSPORT_THUMB, Glyph::Music).shadow_md())
                .child(
                    div()
                        .flex_1()
                        .min_w_0()
                        .flex()
                        .flex_col()
                        .gap_0p5()
                        .child(
                            div()
                                .line_clamp(1)
                                .text_ellipsis()
                                .text_sm()
                                .font_weight(FontWeight::SEMIBOLD)
                                .text_color(rgb(color::TEXT))
                                .child(current.map_or(labels::NOTHING_PLAYING, title).to_owned()),
                        )
                        .when_some(current, |label, track| {
                            label.child(
                                div()
                                    .line_clamp(1)
                                    .text_ellipsis()
                                    .text_xs()
                                    .text_color(rgb(color::MUTED))
                                    .child(track.artist.clone()),
                            )
                        }),
                )
                .when_some(favorite_button(app, cx), |row, button| row.child(button)),
        )
        .child(
            div()
                .flex_1()
                .min_w_0()
                .max_w(px(SEEK_MAX_WIDTH))
                .flex()
                .flex_col()
                .items_center()
                .gap_1()
                .child(playback_controls(app, cx))
                .child(timeline(app, cx)),
        )
        .child(
            div()
                .flex_1()
                .min_w_0()
                .flex()
                .items_center()
                .justify_end()
                .gap_2()
                .child(
                    icon_button("lyrics", Glyph::Lyrics, labels::FULL_SCREEN_LYRICS)
                        .mr_2()
                        .when(app.lyrics_open, |button| {
                            button
                                .bg(rgb(color::raised()))
                                .text_color(rgb(color::accent()))
                        })
                        .on_click(cx.listener(|app, _, window, cx| app.toggle_lyrics(window, cx))),
                )
                .child(mute_button(app, cx))
                .child(
                    div()
                        .id("volume")
                        .w(px(VOLUME_WIDTH))
                        .tooltip(|window, cx| Tooltip::new(labels::VOLUME).build(window, cx))
                        .child(
                            Slider::new(&app.volume)
                                .bg(rgb(color::TEXT))
                                .text_color(rgb(color::TEXT)),
                        ),
                )
                .child(
                    icon_button(
                        "player-panel",
                        Glyph::Panel,
                        if panel_visible {
                            labels::HIDE_PLAYER_PANEL
                        } else {
                            labels::SHOW_PLAYER_PANEL
                        },
                    )
                    .ml_2()
                    .when(panel_visible, |button| {
                        button
                            .bg(rgb(color::raised()))
                            .text_color(rgb(color::accent()))
                    })
                    .on_click(cx.listener(|app, _, window, cx| app.toggle_panel(window, cx))),
                ),
        )
}

fn playback_controls(app: &Desktop, cx: &Context<Desktop>) -> gpui::Div {
    let playback = &app.playback;
    let playing = playback.playing();
    div()
        .flex()
        .items_center()
        .gap_5()
        .child(
            icon_button("previous", Glyph::Previous, labels::PREVIOUS)
                .with_size(px(SKIP_SIZE))
                .rounded_full()
                .disabled(!playback.current.is_some_and(|index| index > 0))
                .on_click(cx.listener(|app, _, window, cx| app.previous(window, cx))),
        )
        .child(
            Button::new("play-pause")
                .with_size(px(PLAY_SIZE))
                .rounded_full()
                .bg(rgb(color::TEXT))
                .text_color(rgb(color::frame()))
                .shadow_md()
                .icon(
                    (if playing { Glyph::Pause } else { Glyph::Play })
                        .icon()
                        .size(px(PLAY_ICON)),
                )
                .tooltip(if playing { labels::PAUSE } else { labels::PLAY })
                .disabled(playback.current().is_none() && app.visible.is_empty())
                .on_click(cx.listener(|app, _, window, cx| app.toggle(window, cx))),
        )
        .child(
            icon_button("next", Glyph::Next, labels::NEXT)
                .with_size(px(SKIP_SIZE))
                .rounded_full()
                .disabled(
                    !playback
                        .current
                        .is_some_and(|index| index + 1 < playback.queue.len()),
                )
                .on_click(cx.listener(|app, _, window, cx| app.next(window, cx))),
        )
}

fn timeline(app: &Desktop, cx: &Context<Desktop>) -> gpui::Div {
    let playback = &app.playback;
    div()
        .w_full()
        .max_w(px(SEEK_MAX_WIDTH))
        .min_w_0()
        .flex()
        .items_center()
        .gap_2()
        .text_size(px(11.0))
        .text_color(rgb(color::DIM))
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
                .capture_any_mouse_down(cx.listener(|app, event: &gpui::MouseDownEvent, _, _| {
                    if event.button == MouseButton::Left {
                        app.begin_scrub();
                    }
                }))
                .capture_any_mouse_up(cx.listener(|app, event: &gpui::MouseUpEvent, window, cx| {
                    if event.button == MouseButton::Left {
                        app.finish_scrub(window, cx);
                    }
                }))
                .on_mouse_up_out(
                    MouseButton::Left,
                    cx.listener(|app, _, window, cx| app.finish_scrub(window, cx)),
                )
                .child(
                    Slider::new(&app.seek)
                        .bg(rgb(color::accent()))
                        .text_color(rgb(color::TEXT))
                        .disabled(!app.can_seek()),
                ),
        )
        .child(
            div()
                .w(px(TIME_WIDTH))
                .flex_none()
                .child(playback.audio.duration.map(time_label).unwrap_or_default()),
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

/// Heart for the playing track; tracks from a browsed folder are not in the library.
fn favorite_button(app: &Desktop, cx: &Context<Desktop>) -> Option<Button> {
    let track = app
        .playback
        .current()
        .filter(|_| !app.playback.external_queue)?;
    let favorite = app.saved.favorites.contains(&track.filename);
    let filename = track.filename.clone();
    Some(
        icon_button(
            "now-playing-favorite",
            if favorite {
                Glyph::FavoriteFilled
            } else {
                Glyph::Favorite
            },
            if favorite {
                labels::UNFAVORITE
            } else {
                labels::FAVORITE
            },
        )
        .flex_none()
        .when(favorite, |button| {
            button.text_color(rgb(color::accent_text()))
        })
        .disabled(!app.can_edit_library())
        .on_click(cx.listener(move |app, _, _, cx| {
            app.update_song_list(LibraryList::Favorites, filename.clone(), !favorite, cx);
        })),
    )
}
