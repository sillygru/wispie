use gpui::{
    Animation, AnimationExt, Context, FontWeight, IntoElement, MouseButton, RenderImage, div,
    ease_out_quint, prelude::*, px, rgb,
};
use gpui_component::{button::Button, slider::Slider, tooltip::Tooltip};
use std::sync::Arc;

use super::{Desktop, Glyph, artwork, color, heart, icon_button, labels, link, time_label};
use crate::{Page, library::title, theme::motion};

const TRANSPORT_THUMB: f32 = 56.0;
pub(super) const TRANSPORT_HEIGHT: f32 = 88.0;
const PLAY_SIZE: f32 = 44.0;
const PLAY_ICON: f32 = 20.0;
const SKIP_SIZE: f32 = 36.0;
const SKIP_ICON: f32 = 18.0;
/// How far a skip arrow travels on a press.
const SKIP_NUDGE: f32 = 4.0;
/// Size the play glyph starts from when it swaps, as a share of its rest size.
const PLAY_POP: f32 = 0.6;
const TIME_WIDTH: f32 = 44.0;
const SEEK_MAX_WIDTH: f32 = 620.0;
const VOLUME_WIDTH: f32 = 104.0;
const SIDE_MIN: f32 = 220.0;
const SIDE_MAX: f32 = 380.0;
const FAVORITE_SLOT: f32 = 36.0;

pub fn render(
    app: &Desktop,
    cover: Option<Arc<RenderImage>>,
    panel_visible: bool,
    window_width: f32,
    cx: &Context<Desktop>,
) -> impl IntoElement {
    let current = app.playback.current();
    // Both sides share one width so the controls stay centred in the window.
    let side = (window_width * 0.28).clamp(SIDE_MIN, SIDE_MAX);
    let text_width = side - TRANSPORT_THUMB - FAVORITE_SLOT - 24.0;
    let album_key = current
        .filter(|_| !app.playback.external_queue)
        .and_then(|track| app.saved.album_of(track))
        .map(|album| album.key.clone());
    let artist_key = current
        .map(|track| track.artist.trim().to_lowercase())
        .filter(|key| !app.playback.external_queue && app.saved.artist(key).is_some());
    div()
        .flex_none()
        .h(px(TRANSPORT_HEIGHT))
        .flex()
        .items_center()
        .px_4()
        .bg(rgb(color::frame()))
        .child(
            div()
                .w(px(side))
                .flex_none()
                .flex()
                .items_center()
                .gap_3()
                .child(
                    div()
                        .id("transport-cover")
                        .flex_none()
                        .child(artwork(cover, TRANSPORT_THUMB, Glyph::Music))
                        .when_some(album_key.clone(), |art, key| {
                            art.cursor_pointer()
                                .on_click(cx.listener(move |app, _, window, cx| {
                                    app.navigate(Page::Album(key.clone()), window, cx)
                                }))
                        }),
                )
                .child(
                    div()
                        .w(px(text_width))
                        .flex()
                        .flex_col()
                        .gap_0p5()
                        .child(
                            div()
                                .w(px(text_width))
                                .truncate()
                                .text_sm()
                                .font_weight(FontWeight::SEMIBOLD)
                                .text_color(rgb(color::TEXT))
                                .map(|line| match current {
                                    Some(track) => line.child(
                                        link("transport-title", title(track).to_owned())
                                            .tooltip(|window, cx| {
                                                Tooltip::new(labels::FULL_SCREEN_LYRICS)
                                                    .build(window, cx)
                                            })
                                            .on_click(cx.listener(|app, _, window, cx| {
                                                app.toggle_lyrics(window, cx)
                                            })),
                                    ),
                                    None => line.child(labels::NOTHING_PLAYING),
                                }),
                        )
                        .when_some(current, |label, track| {
                            label.child(
                                div()
                                    .w(px(text_width))
                                    .truncate()
                                    .text_xs()
                                    .text_color(rgb(color::MUTED))
                                    .map(|line| match artist_key {
                                        Some(key) => line.child(
                                            link("transport-artist", track.artist.clone())
                                                .on_click(cx.listener(
                                                    move |app, _, window, cx| {
                                                        app.navigate(
                                                            Page::Artist(key.clone()),
                                                            window,
                                                            cx,
                                                        )
                                                    },
                                                )),
                                        ),
                                        None => line.child(track.artist.clone()),
                                    }),
                            )
                        }),
                )
                .when_some(favorite_button(app, cx), |row, button| row.child(button)),
        )
        .child(
            div().flex_1().min_w_0().flex().justify_center().child(
                div()
                    .w_full()
                    .max_w(px(SEEK_MAX_WIDTH))
                    .flex()
                    .flex_col()
                    .items_center()
                    .gap_1p5()
                    .child(playback_controls(app, cx))
                    .child(timeline(app, cx)),
            ),
        )
        .child(
            div()
                .w(px(side))
                .flex_none()
                .flex()
                .items_center()
                .justify_end()
                .gap_1()
                .child(
                    icon_button("lyrics", Glyph::Lyrics, labels::FULL_SCREEN_LYRICS)
                        .when(app.lyrics_open, |button| {
                            button.text_color(rgb(color::accent()))
                        })
                        .on_click(cx.listener(|app, _, window, cx| app.toggle_lyrics(window, cx))),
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
                    .when(panel_visible, |button| {
                        button.text_color(rgb(color::accent()))
                    })
                    .on_click(cx.listener(|app, _, window, cx| app.toggle_panel(window, cx))),
                )
                .child(div().w_2())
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
                ),
        )
}

fn playback_controls(app: &Desktop, cx: &Context<Desktop>) -> gpui::Div {
    let playback = &app.playback;
    let playing = playback.playing();
    let can_play = playback.current().is_some() || !app.visible.is_empty();
    let shade = rgb(color::TEXT);
    let play = div()
        .id("play-pause")
        .size(px(PLAY_SIZE))
        .flex_none()
        .rounded_full()
        .flex()
        .items_center()
        .justify_center()
        .bg(shade)
        .tooltip(move |window, cx| {
            Tooltip::new(if playing { labels::PAUSE } else { labels::PLAY }).build(window, cx)
        })
        .map(|button| {
            if can_play {
                button
                    .cursor_pointer()
                    .hover(|button| button.bg(gpui::Rgba { a: 0.88, ..shade }))
                    .active(|button| button.bg(gpui::Rgba { a: 0.72, ..shade }))
                    .on_click(cx.listener(|app, _, window, cx| app.toggle(window, cx)))
            } else {
                button.opacity(0.4)
            }
        })
        .child(
            (if playing { Glyph::Pause } else { Glyph::Play })
                .icon()
                .size(px(PLAY_ICON))
                .text_color(rgb(color::frame()))
                // Keyed on the state, so each switch pops the new glyph in.
                .with_animation(
                    ("play-glyph", playing as usize),
                    Animation::new(motion::SWAP).with_easing(ease_out_quint()),
                    |icon, delta| {
                        icon.opacity(delta)
                            .size(px(PLAY_ICON * (PLAY_POP + (1.0 - PLAY_POP) * delta)))
                    },
                ),
        );
    let can_previous = playback.current.is_some_and(|index| index > 0);
    let can_next = playback
        .current
        .is_some_and(|index| index + 1 < playback.queue.len());
    div()
        .flex()
        .items_center()
        .gap_6()
        .child(
            skip_button(app, false, can_previous).when(can_previous, |button| {
                button.on_click(cx.listener(|app, _, window, cx| {
                    app.skip_pulse[0] += 1;
                    app.previous(window, cx)
                }))
            }),
        )
        .child(play)
        .child(skip_button(app, true, can_next).when(can_next, |button| {
            button.on_click(cx.listener(|app, _, window, cx| {
                app.skip_pulse[1] += 1;
                app.next(window, cx)
            }))
        }))
}

/// Previous or next; the arrow nudges the way it skips on every press.
fn skip_button(app: &Desktop, next: bool, enabled: bool) -> gpui::Stateful<gpui::Div> {
    let (id, glyph, tooltip) = if next {
        ("next", Glyph::Next, labels::NEXT)
    } else {
        ("previous", Glyph::Previous, labels::PREVIOUS)
    };
    let presses = app.skip_pulse[next as usize];
    let direction = if next { 1.0 } else { -1.0 };
    let icon = glyph
        .icon()
        .size(px(SKIP_ICON))
        .relative()
        .text_color(rgb(if enabled { color::TEXT } else { color::DIM }));
    div()
        .id(id)
        .size(px(SKIP_SIZE))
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
                .active(|button| button.bg(rgb(color::raised())))
        })
        .map(|button| {
            // Nothing animates until the first press, so launch draws the arrows at rest.
            if presses == 0 {
                button.child(icon)
            } else {
                button.child(icon.with_animation(
                    (id, presses),
                    Animation::new(motion::NUDGE).with_easing(ease_out_quint()),
                    move |icon, delta| {
                        let travel = (delta * std::f32::consts::PI).sin();
                        icon.left(px(direction * SKIP_NUDGE * travel))
                    },
                ))
            }
        })
}

fn timeline(app: &Desktop, cx: &Context<Desktop>) -> gpui::Div {
    let playback = &app.playback;
    div()
        .w_full()
        .min_w_0()
        .flex()
        .items_center()
        .gap_2()
        .text_size(px(11.0))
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
fn favorite_button(app: &Desktop, cx: &Context<Desktop>) -> Option<gpui::Stateful<gpui::Div>> {
    let track = app
        .playback
        .current()
        .filter(|_| !app.playback.external_queue)?;
    let filename = track.filename.clone();
    Some(
        heart(app, "now-playing-favorite", &filename, FAVORITE_SLOT, false).when(
            app.can_edit_library(),
            |button| {
                button.on_click(
                    cx.listener(move |app, _, _, cx| app.press_heart(filename.clone(), false, cx)),
                )
            },
        ),
    )
}
