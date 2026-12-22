//! Settings: a category rail beside one pane at a time, each led by a colour block.

use std::{cell::Cell, rc::Rc};

use gpui::{
    Animation, AnimationExt, AnyElement, Context, Entity, FontWeight, IntoElement, Pixels,
    SharedString, Window, canvas, div, ease_out_quint, prelude::*, px, rgb,
};
use gpui_component::{
    Disableable,
    scroll::ScrollableElement,
    slider::{Slider, SliderState},
    switch::Switch,
};

use super::{
    DISPLAY_SIZE, Desktop, Glyph, Layout, PAGE_PAD, artwork, color, enter, glyph, icon_button,
    labels,
    menu::{DropdownButton, Entry, Mark},
    page_title, pill_button, sync_page, track_count,
};
use wispie_core::LibraryFilter;

use crate::{
    artwork::Size, settings::PlaylistPlace, shuffle::DISCOVERY_DIVISIONS, theme::motion,
    transitions::Length,
};

const PANE_MAX_WIDTH: f32 = 680.0;
const RAIL_WIDTH: f32 = 264.0;
/// Below this content width the rail folds into a row of chips above the pane.
const STACK_BREAKPOINT: f32 = 820.0;
const RAIL_TILE: f32 = 36.0;
const HERO_TILE: f32 = 64.0;
const HERO_TITLE: f32 = 30.0;
const READOUT_SIZE: f32 = 24.0;
const STAT_SIZE: f32 = 32.0;
const ROW_GAP: f32 = 2.0;
const GROUP_RADIUS: f32 = 12.0;
const FOLDER_TILE: f32 = 40.0;
const PLAYLIST_THUMB: f32 = 36.0;
/// One column per place a playlist can show, so the switches line up under their captions.
const PLACE_COLUMN: f32 = 72.0;
const LIMIT_MENU_WIDTH: f32 = 160.0;
/// The same steps as the Flutter app.
const FILE_SIZES: [u64; 13] = [
    0,
    10 << 10,
    50 << 10,
    100 << 10,
    200 << 10,
    500 << 10,
    1 << 20,
    2 << 20,
    5 << 20,
    10 << 20,
    25 << 20,
    50 << 20,
    100 << 20,
];
const DURATIONS_MS: [i64; 10] = [
    0, 5_000, 10_000, 15_000, 20_000, 30_000, 45_000, 60_000, 120_000, 300_000,
];
const LENGTH_CONTROL: f32 = 248.0;
const LENGTH_READOUT: f32 = 48.0;

#[derive(Clone, Copy, PartialEq, Eq, Default)]
pub(crate) enum SettingsTab {
    #[default]
    Playback,
    Shuffle,
    Lyrics,
    Layout,
    Library,
    Sync,
}

impl SettingsTab {
    const ALL: [Self; 6] = [
        Self::Playback,
        Self::Shuffle,
        Self::Lyrics,
        Self::Layout,
        Self::Library,
        Self::Sync,
    ];

    fn id(self) -> &'static str {
        match self {
            Self::Playback => "settings-tab-playback",
            Self::Shuffle => "settings-tab-shuffle",
            Self::Lyrics => "settings-tab-lyrics",
            Self::Layout => "settings-tab-layout",
            Self::Library => "settings-tab-library",
            Self::Sync => "settings-tab-sync",
        }
    }

    fn glyph(self) -> Glyph {
        match self {
            Self::Playback => Glyph::Play,
            Self::Shuffle => Glyph::Shuffle,
            Self::Lyrics => Glyph::Lyrics,
            Self::Layout => Glyph::Layout,
            Self::Library => Glyph::Folder,
            Self::Sync => Glyph::Cloud,
        }
    }

    fn title(self) -> &'static str {
        match self {
            Self::Playback => labels::PLAYBACK,
            Self::Shuffle => labels::SMART_SHUFFLE,
            Self::Lyrics => labels::LYRICS,
            Self::Layout => labels::SIDEBAR_AND_HOME,
            Self::Library => labels::LIBRARY,
            Self::Sync => labels::SYNC,
        }
    }

    fn summary(self) -> &'static str {
        match self {
            Self::Playback => labels::SETTINGS_PLAYBACK_SUMMARY,
            Self::Shuffle => labels::SETTINGS_SHUFFLE_SUMMARY,
            Self::Lyrics => labels::SETTINGS_LYRICS_SUMMARY,
            Self::Layout => labels::SETTINGS_LAYOUT_SUMMARY,
            Self::Library => labels::SETTINGS_LIBRARY_SUMMARY,
            Self::Sync => labels::SETTINGS_SYNC_SUMMARY,
        }
    }
}

pub fn render(
    app: &mut Desktop,
    layout: Layout,
    window: &mut Window,
    cx: &mut Context<Desktop>,
) -> impl IntoElement {
    let stacked = layout.content < STACK_BREAKPOINT;
    let tab = app.settings_tab;
    let pane = match tab {
        SettingsTab::Playback => playback_pane(app, cx),
        SettingsTab::Shuffle => shuffle_pane(app, cx),
        SettingsTab::Lyrics => lyrics_pane(app, cx),
        SettingsTab::Layout => layout_pane(app, window, cx),
        SettingsTab::Library => library_pane(app, cx),
        SettingsTab::Sync => sync_page::pane(app, cx),
    };
    let pane = div()
        // Stacked, growing would run down the page: the pane would be sized as if it had no
        // height, and its text wrapped to a sliver.
        .map(|pane| {
            if stacked {
                pane.w_full().flex_none()
            } else {
                pane.flex_1().min_w_0()
            }
        })
        .max_w(px(PANE_MAX_WIDTH))
        .flex()
        .flex_col()
        .gap_8()
        .child(hero(tab))
        .children(pane);
    let rail = rail(app, stacked, cx);

    div()
        .relative()
        .flex_1()
        .min_w_0()
        .min_h_0()
        .child(
            div()
                .id("settings-page")
                .size_full()
                .overflow_y_scroll()
                .track_scroll(&app.settings_scroll)
                .px(px(PAGE_PAD))
                .pt_2()
                .pb_12()
                .flex()
                .flex_col()
                .gap_8()
                .child(page_title(labels::SETTINGS, DISPLAY_SIZE))
                .when_some(app.library_error.clone(), |page, error| {
                    page.child(super::banner(error))
                })
                .child(
                    div()
                        .w_full()
                        .flex_none()
                        .flex()
                        .when(stacked, |body| body.flex_col().gap_6())
                        .when(!stacked, |body| body.items_start().gap_10())
                        .child(rail)
                        .child(enter(("settings-pane", tab as usize), pane)),
                ),
        )
        .vertical_scrollbar(&app.settings_scroll)
}

/// Categories down the left, or a wrapping row of chips when the column is narrow.
fn rail(app: &Desktop, stacked: bool, cx: &Context<Desktop>) -> gpui::Div {
    let items = SettingsTab::ALL.into_iter().map(|tab| {
        let selected = app.settings_tab == tab;
        let tile = div()
            .size(px(RAIL_TILE))
            .flex_none()
            .rounded_lg()
            .flex()
            .items_center()
            .justify_center()
            .bg(rgb(if selected {
                color::accent()
            } else {
                color::raised()
            }))
            .child(glyph(tab.glyph()).text_color(rgb(if selected {
                color::ink()
            } else {
                color::MUTED
            })));
        let item = div()
            .id(tab.id())
            .flex()
            .items_center()
            .gap_3()
            .rounded_xl()
            .cursor_pointer()
            .map(|item| {
                if stacked {
                    item.pl_1p5().pr_4().py_1p5()
                } else {
                    item.p_2p5()
                }
            })
            .when(!selected, |item| {
                item.hover(|item| item.bg(rgb(color::hover())))
            })
            .child(tile)
            .child(
                div()
                    .min_w_0()
                    .flex()
                    .flex_col()
                    .gap_0p5()
                    .child(
                        div()
                            .text_sm()
                            .font_weight(FontWeight::SEMIBOLD)
                            .text_color(rgb(if selected { color::TEXT } else { color::MUTED }))
                            .child(tab.title()),
                    )
                    .when(!stacked, |text| {
                        text.child(
                            div()
                                .text_xs()
                                .text_color(rgb(color::DIM))
                                .child(tab.summary()),
                        )
                    }),
            )
            .on_click(cx.listener(move |app, _, _, cx| {
                if app.settings_tab != tab {
                    app.settings_tab = tab;
                    app.settings_scroll
                        .set_offset(gpui::point(px(0.0), px(0.0)));
                    cx.notify();
                }
            }));
        if !selected {
            return item.into_any_element();
        }
        // A fresh key per selection replays the fill, so the highlight settles onto the new tab.
        item.with_animation(
            ("settings-rail-selected", tab as usize),
            Animation::new(motion::SWAP).with_easing(ease_out_quint()),
            |item, delta| {
                item.bg(gpui::Rgba {
                    a: delta,
                    ..rgb(color::surface())
                })
            },
        )
        .into_any_element()
    });
    div()
        .flex()
        .gap_1()
        .map(|rail| {
            if stacked {
                rail.flex_wrap()
            } else {
                rail.flex_col().w(px(RAIL_WIDTH)).flex_none()
            }
        })
        .children(items)
        .child(
            div()
                .px_2p5()
                .py_1p5()
                .text_xs()
                .text_color(rgb(color::DIM))
                .child(labels::APP_VERSION),
        )
}

/// The accent block that heads every pane.
fn hero(tab: SettingsTab) -> gpui::Div {
    div()
        .flex()
        .items_center()
        .gap_5()
        .p_6()
        .rounded_2xl()
        .bg(rgb(color::selected()))
        .child(
            div()
                .size(px(HERO_TILE))
                .flex_none()
                .rounded_2xl()
                .flex()
                .items_center()
                .justify_center()
                .bg(rgb(color::accent()))
                .child(
                    tab.glyph()
                        .icon()
                        .size(px(HERO_TILE * 0.45))
                        .text_color(rgb(color::ink())),
                ),
        )
        .child(
            div()
                .min_w_0()
                .flex()
                .flex_col()
                .gap_1()
                .child(
                    div()
                        .text_size(px(HERO_TITLE))
                        .line_height(gpui::relative(1.1))
                        .font_weight(FontWeight::EXTRA_BOLD)
                        .child(tab.title()),
                )
                .child(
                    div()
                        .text_sm()
                        .text_color(rgb(color::MUTED))
                        .child(tab.summary()),
                ),
        )
}

/// Rows that read as one block; the hairline gaps between them are the canvas showing
/// through, not drawn lines.
pub(super) fn group<E: Styled + IntoElement>(rows: Vec<E>) -> AnyElement {
    let last = rows.len().saturating_sub(1);
    // GPUI clips to rectangles, so the outer rows carry the block's corners themselves.
    let rows = rows.into_iter().enumerate().map(|(index, row)| {
        row.when(index == 0, |row| row.rounded_t(px(GROUP_RADIUS)))
            .when(index == last, |row| row.rounded_b(px(GROUP_RADIUS)))
    });
    div()
        .flex_none()
        .flex()
        .flex_col()
        .gap(px(ROW_GAP))
        .children(rows)
        .into_any_element()
}

/// A small heading over a group, with room for actions on the right.
pub(super) fn heading(title: &'static str, actions: Option<AnyElement>) -> AnyElement {
    div()
        .flex()
        .items_center()
        .gap_3()
        .min_h(px(40.0))
        .child(
            div()
                .flex_1()
                .text_size(px(super::CAPTION_SIZE))
                .font_weight(FontWeight::BOLD)
                .text_color(rgb(color::DIM))
                .child(title.to_uppercase()),
        )
        .children(actions)
        .into_any_element()
}

pub(super) fn block(children: Vec<AnyElement>) -> AnyElement {
    div()
        .flex()
        .flex_col()
        .gap_2()
        .children(children)
        .into_any_element()
}

pub(super) fn row() -> gpui::Div {
    div().px_5().py_4().bg(rgb(color::sidebar()))
}

/// A setting's name and explanation on the left, its control on the right.
pub(super) fn setting(
    title: impl Into<SharedString>,
    description: impl Into<SharedString>,
    control: impl IntoElement,
) -> gpui::Div {
    row()
        .flex()
        .items_center()
        .gap_8()
        .child(
            div()
                .flex_1()
                .min_w_0()
                .flex()
                .flex_col()
                .gap_1()
                .child(div().font_weight(FontWeight::SEMIBOLD).child(title.into()))
                .child(
                    div()
                        .text_sm()
                        .text_color(rgb(color::MUTED))
                        .child(description.into()),
                ),
        )
        .child(div().flex_none().child(control))
}

/// A length in seconds: its slider, then what it is set to.
fn length_setting(
    app: &Desktop,
    title: &'static str,
    description: &'static str,
    length: Length,
) -> gpui::Div {
    let seconds = length.of(&app.transitions.values);
    let readout = if seconds > 0.0 {
        let value = (f64::from(seconds) * 100.0).round() / 100.0;
        labels::DURATION_SECONDS.replace("{seconds}", &value.to_string())
    } else {
        labels::OFF.to_owned()
    };
    let slider = app.transitions.slider(length);
    let control = div()
        .w(px(LENGTH_CONTROL))
        .flex()
        .items_center()
        .gap_3()
        .child(
            div()
                .flex_1()
                .min_w_0()
                .child(slider_track(&slider.state, slider.width.clone())),
        )
        .child(
            div()
                .w(px(LENGTH_READOUT))
                .flex_none()
                .text_right()
                .text_sm()
                .font_weight(FontWeight::SEMIBOLD)
                .text_color(rgb(if seconds > 0.0 {
                    color::accent_text()
                } else {
                    color::DIM
                }))
                .child(readout),
        );
    setting(title, description, control)
}

fn playback_pane(app: &Desktop, cx: &Context<Desktop>) -> Vec<AnyElement> {
    let values = app.transitions.values;
    let mut muting = vec![setting(
        labels::PAUSE_ON_MUTE,
        labels::PAUSE_ON_MUTE_DESCRIPTION,
        Switch::new("pause-on-mute")
            .checked(values.pause_on_mute)
            .on_click(cx.listener(|app, checked: &bool, _, cx| {
                let mut values = app.transitions.values;
                values.pause_on_mute = *checked;
                app.set_transitions(values, cx);
            })),
    )];
    if values.pause_on_mute {
        muting.push(setting(
            labels::RESUME_ON_UNMUTE,
            labels::RESUME_ON_UNMUTE_DESCRIPTION,
            Switch::new("resume-on-unmute")
                .checked(values.resume_on_unmute)
                .on_click(cx.listener(|app, checked: &bool, _, cx| {
                    let mut values = app.transitions.values;
                    values.resume_on_unmute = *checked;
                    app.set_transitions(values, cx);
                })),
        ));
    }
    vec![
        block(vec![
            heading(labels::BETWEEN_TRACKS, None),
            group(vec![
                length_setting(
                    app,
                    labels::FADE_OUT,
                    labels::FADE_OUT_DESCRIPTION,
                    Length::FadeOut,
                ),
                length_setting(
                    app,
                    labels::FADE_IN,
                    labels::FADE_IN_DESCRIPTION,
                    Length::FadeIn,
                ),
                length_setting(app, labels::GAP, labels::GAP_DESCRIPTION, Length::Gap),
            ]),
        ]),
        block(vec![
            heading(labels::PLAY_AND_PAUSE, None),
            group(vec![
                length_setting(
                    app,
                    labels::PLAY_FADE,
                    labels::PLAY_FADE_DESCRIPTION,
                    Length::PlayFade,
                ),
                length_setting(
                    app,
                    labels::PAUSE_FADE,
                    labels::PAUSE_FADE_DESCRIPTION,
                    Length::PauseFade,
                ),
            ]),
        ]),
        block(vec![heading(labels::VOLUME, None), group(muting)]),
    ]
}

fn shuffle_pane(app: &Desktop, cx: &Context<Desktop>) -> Vec<AnyElement> {
    let settings = app.shuffle.settings;
    let level = settings.discovery_level;
    let readout = if level < 0.34 {
        labels::SHUFFLE_LEAN_FAMILIAR
    } else if level <= 0.66 {
        labels::SHUFFLE_BALANCED
    } else {
        labels::SHUFFLE_LEAN_DISCOVER
    };
    let end = |icon: Glyph, text: &'static str| {
        div()
            .flex()
            .items_center()
            .gap_1p5()
            .text_sm()
            .text_color(rgb(color::MUTED))
            .child(icon.icon().size(px(15.0)))
            .child(text)
    };
    let discovery = div()
        .p_6()
        .rounded_xl()
        .bg(rgb(color::sidebar()))
        .flex()
        .flex_col()
        .gap_5()
        .child(
            div()
                .flex()
                .flex_col()
                .gap_1()
                .child(
                    div()
                        .text_sm()
                        .font_weight(FontWeight::SEMIBOLD)
                        .text_color(rgb(color::MUTED))
                        .child(labels::SHUFFLE_DISCOVERY),
                )
                .child(
                    div()
                        .text_size(px(READOUT_SIZE))
                        .font_weight(FontWeight::BOLD)
                        .text_color(rgb(color::accent_text()))
                        .child(readout),
                ),
        )
        .child(discovery_slider(app))
        .child(
            div()
                .flex()
                .justify_between()
                .child(end(Glyph::FavoriteFilled, labels::SHUFFLE_FAMILIAR))
                .child(end(Glyph::Discover, labels::SHUFFLE_DISCOVER)),
        );
    vec![
        discovery.into_any_element(),
        group(vec![
            setting(
                labels::SHUFFLE_RECENT,
                labels::SHUFFLE_RECENT_DESCRIPTION,
                Switch::new("shuffle-recent")
                    .checked(settings.anti_repeat_enabled)
                    .on_click(cx.listener(|app, checked: &bool, _, cx| {
                        app.shuffle.settings.anti_repeat_enabled = *checked;
                        app.commit_shuffle_settings(cx);
                    })),
            ),
            setting(
                labels::SHUFFLE_SPACING,
                labels::SHUFFLE_SPACING_DESCRIPTION,
                Switch::new("shuffle-spacing")
                    .checked(settings.streak_breaker_enabled)
                    .on_click(cx.listener(|app, checked: &bool, _, cx| {
                        app.shuffle.settings.streak_breaker_enabled = *checked;
                        app.commit_shuffle_settings(cx);
                    })),
            ),
        ]),
    ]
}

fn lyrics_pane(app: &Desktop, cx: &Context<Desktop>) -> Vec<AnyElement> {
    vec![group(vec![setting(
        labels::SIMULATE_WORD_LYRICS,
        labels::SIMULATE_WORD_LYRICS_DESCRIPTION,
        Switch::new("simulate-word-lyrics")
            .checked(app.simulate_word_lyrics)
            .on_click(cx.listener(|app, checked: &bool, window, cx| {
                app.set_simulate_word_lyrics(*checked, window, cx);
            })),
    )])]
}

fn layout_pane(
    app: &mut Desktop,
    window: &mut Window,
    cx: &mut Context<Desktop>,
) -> Vec<AnyElement> {
    let folders = group(vec![setting(
        labels::SHOW_MUSIC_FOLDERS,
        labels::SHOW_MUSIC_FOLDERS_DESCRIPTION,
        Switch::new("sidebar-music-folders")
            .checked(app.sidebar_folders)
            .on_click(cx.listener(|app, checked: &bool, _, cx| {
                app.set_sidebar_folders(*checked, cx);
            })),
    )]);

    let automatic: Vec<_> = app
        .saved
        .playlists
        .iter()
        .filter(|playlist| !playlist.editable)
        .map(|playlist| {
            (
                playlist.id.clone(),
                playlist.name.clone(),
                playlist.tracks.len(),
                playlist
                    .tracks
                    .first()
                    .map(|&index| app.saved.tracks[index].clone()),
            )
        })
        .collect();
    let column = || {
        div()
            .w(px(PLACE_COLUMN))
            .flex_none()
            .flex()
            .justify_center()
    };
    let caption = |text: &'static str| {
        column()
            .child(text)
            .text_xs()
            .font_weight(FontWeight::BOLD)
            .text_color(rgb(color::DIM))
    };
    let mut rows = vec![
        row()
            .flex()
            .items_center()
            .gap_4()
            .child(
                div()
                    .flex_1()
                    .min_w_0()
                    .flex()
                    .flex_col()
                    .gap_1()
                    .child(
                        div()
                            .font_weight(FontWeight::SEMIBOLD)
                            .child(labels::AUTO_PLAYLISTS),
                    )
                    .child(div().text_sm().text_color(rgb(color::MUTED)).child(
                        if automatic.is_empty() {
                            labels::NO_AUTO_PLAYLISTS
                        } else {
                            labels::AUTO_PLAYLISTS_DESCRIPTION
                        },
                    )),
            )
            .when(!automatic.is_empty(), |row| {
                row.child(caption(labels::SIDEBAR))
                    .child(caption(labels::HOME))
            }),
    ];
    for (id, name, count, first) in automatic {
        let cover = first.and_then(|track| app.artwork.sized(&track, Size::Thumb, window, cx));
        let switch = |place: PlaylistPlace, hidden: bool| {
            let id = id.clone();
            let element = match place {
                PlaylistPlace::Sidebar => format!("sidebar-playlist-{id}"),
                PlaylistPlace::Home => format!("home-playlist-{id}"),
            };
            column().child(
                Switch::new(SharedString::from(element))
                    .checked(!hidden)
                    .on_click(cx.listener(move |app, checked: &bool, _, cx| {
                        app.set_playlist_shown(place, &id, *checked, cx);
                    })),
            )
        };
        rows.push(
            row()
                .py_3()
                .flex()
                .items_center()
                .gap_4()
                .child(artwork(cover, PLAYLIST_THUMB, Glyph::Playlist))
                .child(
                    div()
                        .flex_1()
                        .min_w_0()
                        .flex()
                        .flex_col()
                        .child(div().truncate().font_weight(FontWeight::MEDIUM).child(name))
                        .child(
                            div()
                                .text_xs()
                                .text_color(rgb(color::MUTED))
                                .child(track_count(count)),
                        ),
                )
                .child(switch(
                    PlaylistPlace::Sidebar,
                    app.sidebar_hidden.contains(&id),
                ))
                .child(switch(PlaylistPlace::Home, app.home_hidden.contains(&id))),
        );
    }
    vec![
        block(vec![heading(labels::MUSIC_FOLDERS, None), folders]),
        block(vec![heading(labels::VISIBILITY, None), group(rows)]),
    ]
}

/// What the library leaves out. Each change reloads it, so nothing takes input meanwhile.
fn filter_settings(app: &Desktop, cx: &Context<Desktop>) -> Vec<gpui::Div> {
    let filter = app.library_filter;
    let locked = !app.can_edit_library();
    let limit = |id, label: String| DropdownButton {
        id,
        icon: None,
        label: label.into(),
        tooltip: None,
        width: LIMIT_MENU_WIDTH,
        disabled: locked,
    };
    vec![
        setting(
            labels::INCLUDE_VIDEOS,
            labels::INCLUDE_VIDEOS_DESCRIPTION,
            Switch::new("include-videos")
                .checked(filter.include_videos)
                .disabled(locked)
                .on_click(cx.listener(|app, include_videos: &bool, _, cx| {
                    let filter = LibraryFilter {
                        include_videos: *include_videos,
                        ..app.library_filter
                    };
                    app.set_library_filter(filter, cx)
                })),
        ),
        setting(
            labels::MIN_FILE_SIZE,
            labels::MIN_FILE_SIZE_DESCRIPTION,
            limit("min-file-size", size_limit(filter.min_file_size)).render(
                app,
                |app| {
                    limit_entries(
                        &FILE_SIZES,
                        app.library_filter.min_file_size,
                        size_limit,
                        |filter, size| filter.min_file_size = size,
                    )
                },
                cx,
            ),
        ),
        setting(
            labels::MIN_DURATION,
            labels::MIN_DURATION_DESCRIPTION,
            limit("min-duration", duration_limit(filter.min_duration_ms)).render(
                app,
                |app| {
                    limit_entries(
                        &DURATIONS_MS,
                        app.library_filter.min_duration_ms,
                        duration_limit,
                        |filter, ms| filter.min_duration_ms = ms,
                    )
                },
                cx,
            ),
        ),
    ]
}

fn limit_entries<T: Copy + PartialEq + 'static>(
    steps: &[T],
    current: T,
    label: fn(T) -> String,
    set: fn(&mut LibraryFilter, T),
) -> Vec<Entry> {
    steps
        .iter()
        .map(|&step| {
            Entry::item(
                label(step),
                None,
                Mark::checked(step == current),
                move |app, _, cx| {
                    let mut filter = app.library_filter;
                    set(&mut filter, step);
                    app.set_library_filter(filter, cx)
                },
            )
        })
        .collect()
}

fn size_limit(bytes: u64) -> String {
    if bytes == 0 {
        labels::NO_LIMIT.to_owned()
    } else {
        super::file_size(bytes)
    }
}

fn duration_limit(ms: i64) -> String {
    let seconds = ms / 1000;
    if seconds <= 0 {
        labels::NO_LIMIT.to_owned()
    } else if seconds % 60 == 0 {
        labels::DURATION_MINUTES.replace("{minutes}", &(seconds / 60).to_string())
    } else {
        labels::DURATION_SECONDS.replace("{seconds}", &seconds.to_string())
    }
}

fn library_pane(app: &Desktop, cx: &Context<Desktop>) -> Vec<AnyElement> {
    let busy = app.loading_library || app.loading_folder;
    let playlists = app
        .saved
        .playlists
        .iter()
        .filter(|playlist| playlist.editable)
        .count();
    let figures = [
        (labels::TRACKS, app.saved.all_tracks.len()),
        (labels::ALBUMS, app.saved.albums.len()),
        (labels::ARTISTS, app.saved.artists.len()),
        (labels::PLAYLISTS, playlists),
    ];
    // The first figure is the one solid accent block; the rest sit on the sidebar tone.
    let summary =
        div()
            .flex_none()
            .flex()
            .gap(px(ROW_GAP))
            .children(
                figures
                    .into_iter()
                    .enumerate()
                    .map(|(position, (label, value))| {
                        let lead = position == 0;
                        div()
                            .when(lead, |tile| tile.rounded_l(px(GROUP_RADIUS)))
                            .when(position == figures.len() - 1, |tile| {
                                tile.rounded_r(px(GROUP_RADIUS))
                            })
                            .flex_1()
                            .min_w_0()
                            .px_5()
                            .pt_5()
                            .pb_4()
                            .flex()
                            .flex_col()
                            .gap_1()
                            .bg(rgb(if lead {
                                color::accent()
                            } else {
                                color::sidebar()
                            }))
                            .child(
                                div()
                                    .text_size(px(STAT_SIZE))
                                    .line_height(gpui::relative(1.0))
                                    .font_weight(FontWeight::EXTRA_BOLD)
                                    .text_color(rgb(if lead { color::ink() } else { color::TEXT }))
                                    .child(value.to_string()),
                            )
                            .child(
                                div()
                                    .truncate()
                                    .text_sm()
                                    .font_weight(FontWeight::SEMIBOLD)
                                    .text_color(rgb(if lead { color::ink() } else { color::MUTED }))
                                    .child(label),
                            )
                    }),
            );

    let actions = pill_button("settings-refresh", Glyph::Refresh, labels::RELOAD, false)
        .when(busy, |button| button.opacity(0.5))
        .when(!busy, |button| {
            button.on_click(cx.listener(|app, _, _, cx| app.refresh(cx)))
        })
        .into_any_element();

    let mut folders = Vec::new();
    if app.saved.folder_roots.is_empty() {
        folders.push(
            row()
                .id("settings-no-folders")
                .py_6()
                .flex()
                .items_center()
                .gap_4()
                .text_sm()
                .text_color(rgb(color::MUTED))
                .child(folder_tile())
                .child(labels::NO_MUSIC_FOLDERS),
        );
    }
    for path in &app.saved.folder_roots {
        let name = path
            .file_name()
            .unwrap_or(path.as_os_str())
            .to_string_lossy()
            .into_owned();
        let remove = path.clone();
        let display = path.display().to_string();
        let folder = app.saved.folders.get(path);
        let issue = folder.and_then(|folder| folder.error.clone());
        let count = folder.map_or(0, |folder| folder.tracks.len());
        folders.push(
            row()
                .id(SharedString::from(display.clone()))
                .flex()
                .items_center()
                .gap_4()
                .child(folder_tile())
                .child(
                    div()
                        .flex_1()
                        .min_w_0()
                        .flex()
                        .flex_col()
                        .gap_0p5()
                        .child(
                            div()
                                .flex()
                                .items_baseline()
                                .gap_2()
                                .child(div().font_weight(FontWeight::SEMIBOLD).child(name))
                                .child(
                                    div()
                                        .text_xs()
                                        .text_color(rgb(color::accent_text()))
                                        .child(track_count(count)),
                                ),
                        )
                        .child(
                            div()
                                .text_xs()
                                .text_color(rgb(color::DIM))
                                .truncate()
                                .child(display),
                        )
                        .when_some(issue, |text, issue| {
                            text.child(
                                div()
                                    .text_xs()
                                    .text_color(rgb(color::accent_text()))
                                    .child(issue),
                            )
                        }),
                )
                .child(
                    icon_button("remove-folder", Glyph::Remove, labels::REMOVE_FROM_LIBRARY)
                        .disabled(busy)
                        .on_click(
                            cx.listener(move |app, _, _, cx| app.remove_folder(remove.clone(), cx)),
                        ),
                ),
        );
    }

    // Adding a folder closes the list it adds to, so it reads as the list's next row.
    folders.push(
        row()
            .id("settings-open-folder")
            .py_3()
            .flex()
            .items_center()
            .gap_4()
            .child(
                div()
                    .size(px(FOLDER_TILE))
                    .flex_none()
                    .rounded_lg()
                    .flex()
                    .items_center()
                    .justify_center()
                    .bg(rgb(color::accent()))
                    .child(glyph(Glyph::FolderAdd).text_color(rgb(color::ink()))),
            )
            .child(
                div()
                    .font_weight(FontWeight::SEMIBOLD)
                    .child(labels::OPEN_FOLDER),
            )
            .map(|item| {
                if busy {
                    item.opacity(0.5)
                } else {
                    item.cursor_pointer()
                        .hover(|item| item.bg(rgb(color::hover())))
                        .on_click(cx.listener(|app, _, _, cx| app.open_folder(cx)))
                }
            }),
    );

    vec![
        summary.into_any_element(),
        block(vec![
            heading(labels::MUSIC_FOLDERS, Some(actions)),
            group(folders),
        ]),
        block(vec![
            heading(labels::LIBRARY_FILTERS, None),
            group(filter_settings(app, cx)),
        ]),
        block(vec![
            heading(labels::SONG_ORDER, None),
            group(vec![setting(
                labels::SORT_SONGS,
                labels::SORT_SONGS_DESCRIPTION,
                super::tracks_page::sort_menu(app, "settings-sort", cx),
            )]),
        ]),
    ]
}

fn folder_tile() -> gpui::Div {
    div()
        .size(px(FOLDER_TILE))
        .flex_none()
        .rounded_lg()
        .flex()
        .items_center()
        .justify_center()
        .bg(rgb(color::selected()))
        .child(glyph(Glyph::Folder).text_color(rgb(color::accent_text())))
}

/// A slider in the accent colour that stays right while its column resizes.
fn slider_track(state: &Entity<SliderState>, width: Rc<Cell<Pixels>>) -> gpui::Div {
    div()
        .relative()
        .h_6()
        .flex()
        .child(
            Slider::new(state)
                .bg(rgb(color::accent()))
                .text_color(rgb(color::accent())),
        )
        .child(
            canvas(
                move |bounds, window, _| {
                    // GPUI positions the fill and thumb using the previous layout's width.
                    if width.replace(bounds.size.width) != bounds.size.width {
                        window.request_animation_frame();
                    }
                },
                |_, _, _, _| {},
            )
            .absolute()
            .size_full(),
        )
}

fn discovery_slider(app: &Desktop) -> gpui::Div {
    div()
        .flex()
        .flex_col()
        .px_2()
        .child(slider_track(
            &app.shuffle.discovery,
            app.shuffle.discovery_width.clone(),
        ))
        .child(
            div()
                .flex()
                .justify_between()
                .children((0..=DISCOVERY_DIVISIONS).map(|_| {
                    div().w_0().flex().justify_center().child(
                        div()
                            .flex_none()
                            .size_1()
                            .rounded_full()
                            .bg(rgb(color::DIM)),
                    )
                })),
        )
}
