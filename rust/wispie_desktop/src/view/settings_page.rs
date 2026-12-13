use gpui::{Context, FontWeight, IntoElement, SharedString, canvas, div, prelude::*, px, rgb};
use gpui_component::{
    Disableable,
    button::{Button, ButtonVariants},
    scroll::ScrollableElement,
    slider::Slider,
    switch::Switch,
};

use super::{Desktop, Glyph, TITLEBAR_HEIGHT, color, glyph, icon_button, labels, page_title};
use crate::shuffle::DISCOVERY_DIVISIONS;

const SETTINGS_MAX_WIDTH: f32 = 760.0;

pub fn render(app: &Desktop, cx: &Context<Desktop>) -> impl IntoElement {
    let busy = app.loading_library || app.loading_folder;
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
                .px_8()
                .pt(px(TITLEBAR_HEIGHT.max(20.0) + 8.0))
                .pb_6()
                .max_w(px(SETTINGS_MAX_WIDTH))
                .flex()
                .flex_col()
                .gap_5()
                .child(page_title(labels::SETTINGS))
                .when_some(app.library_error.clone(), |pane, error| {
                    pane.child(div().text_color(rgb(color::accent())).child(error))
                })
                .child(shuffle_settings(app, cx))
                .child(lyrics_settings(app, cx))
                .child(
                    card(labels::MUSIC_FOLDERS)
                        .when(app.saved.folder_roots.is_empty(), |card| {
                            card.child(
                                div()
                                    .text_sm()
                                    .text_color(rgb(color::MUTED))
                                    .child(labels::NO_MUSIC_FOLDERS),
                            )
                        })
                        .children(app.saved.folder_roots.iter().map(|path| {
                            let name = path
                                .file_name()
                                .unwrap_or(path.as_os_str())
                                .to_string_lossy()
                                .into_owned();
                            let remove = path.clone();
                            let display = path.display().to_string();
                            let issue = app
                                .saved
                                .folders
                                .get(path)
                                .and_then(|folder| folder.error.as_ref());
                            div()
                                .id(SharedString::from(display.clone()))
                                .flex()
                                .items_center()
                                .gap_3()
                                .px_3()
                                .py_2()
                                .bg(rgb(color::surface()))
                                .rounded_lg()
                                .child(glyph(Glyph::Folder).text_color(rgb(color::accent())))
                                .child(
                                    div()
                                        .flex_1()
                                        .min_w_0()
                                        .child(
                                            div()
                                                .truncate()
                                                .font_weight(FontWeight::SEMIBOLD)
                                                .child(name),
                                        )
                                        .child(
                                            div()
                                                .truncate()
                                                .text_xs()
                                                .text_color(rgb(color::MUTED))
                                                .child(display),
                                        )
                                        .when_some(issue, |row, issue| {
                                            row.child(
                                                div()
                                                    .truncate()
                                                    .text_xs()
                                                    .text_color(rgb(color::accent()))
                                                    .child(issue.clone()),
                                            )
                                        }),
                                )
                                .child(
                                    icon_button(
                                        "remove-folder",
                                        Glyph::Remove,
                                        labels::REMOVE_FROM_LIBRARY,
                                    )
                                    .disabled(busy)
                                    .on_click(cx.listener(
                                        move |app, _, _, cx| app.remove_folder(remove.clone(), cx),
                                    )),
                                )
                        }))
                        .child(
                            div()
                                .flex()
                                .flex_wrap()
                                .gap_2()
                                .child(
                                    Button::new("settings-open-folder")
                                        .primary()
                                        .label(labels::OPEN_FOLDER)
                                        .icon(glyph(Glyph::FolderAdd))
                                        .disabled(busy)
                                        .on_click(cx.listener(|app, _, _, cx| app.open_folder(cx))),
                                )
                                .child(
                                    Button::new("settings-refresh")
                                        .ghost()
                                        .label(labels::RELOAD)
                                        .icon(glyph(Glyph::Refresh))
                                        .disabled(busy)
                                        .on_click(cx.listener(|app, _, _, cx| app.refresh(cx))),
                                ),
                        ),
                ),
        )
        .vertical_scrollbar(&app.settings_scroll)
}

fn shuffle_settings(app: &Desktop, cx: &Context<Desktop>) -> gpui::Div {
    let settings = app.shuffle.settings;
    card(labels::SMART_SHUFFLE)
        .child(
            div()
                .flex()
                .flex_col()
                .gap_2()
                .child(labels::SHUFFLE_DISCOVERY)
                .child(discovery_slider(app))
                .child(
                    div()
                        .flex()
                        .justify_between()
                        .text_sm()
                        .text_color(rgb(color::MUTED))
                        .child(labels::SHUFFLE_FAMILIAR)
                        .child(labels::SHUFFLE_DISCOVER),
                ),
        )
        .child(shuffle_switch(
            Switch::new("shuffle-recent")
                .label(labels::SHUFFLE_RECENT)
                .checked(settings.anti_repeat_enabled)
                .on_click(cx.listener(|app, checked: &bool, _, cx| {
                    app.shuffle.settings.anti_repeat_enabled = *checked;
                    app.commit_shuffle_settings(cx);
                })),
            labels::SHUFFLE_RECENT_DESCRIPTION,
        ))
        .child(shuffle_switch(
            Switch::new("shuffle-spacing")
                .label(labels::SHUFFLE_SPACING)
                .checked(settings.streak_breaker_enabled)
                .on_click(cx.listener(|app, checked: &bool, _, cx| {
                    app.shuffle.settings.streak_breaker_enabled = *checked;
                    app.commit_shuffle_settings(cx);
                })),
            labels::SHUFFLE_SPACING_DESCRIPTION,
        ))
}

fn lyrics_settings(app: &Desktop, cx: &Context<Desktop>) -> gpui::Div {
    card(labels::LYRICS).child(shuffle_switch(
        Switch::new("simulate-word-lyrics")
            .label(labels::SIMULATE_WORD_LYRICS)
            .checked(app.simulate_word_lyrics)
            .on_click(cx.listener(|app, checked: &bool, window, cx| {
                app.set_simulate_word_lyrics(*checked, window, cx);
            })),
        labels::SIMULATE_WORD_LYRICS_DESCRIPTION,
    ))
}

fn discovery_slider(app: &Desktop) -> gpui::Div {
    let width = app.shuffle.discovery_width.clone();
    div()
        .flex()
        .flex_col()
        .px_2()
        .child(
            div()
                .relative()
                .h_6()
                .flex()
                .child(
                    Slider::new(&app.shuffle.discovery)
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
                ),
        )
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

fn shuffle_switch(switch: Switch, description: &'static str) -> gpui::Div {
    div().flex().flex_col().gap_1().child(switch).child(
        div()
            .text_sm()
            .text_color(rgb(color::MUTED))
            .child(description),
    )
}

fn card(title: &'static str) -> gpui::Div {
    div()
        .flex_none()
        .flex()
        .flex_col()
        .gap_4()
        .rounded_xl()
        .bg(rgb(color::sidebar()))
        .p_5()
        .child(div().text_lg().font_weight(FontWeight::BOLD).child(title))
}
