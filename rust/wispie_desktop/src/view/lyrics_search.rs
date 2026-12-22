//! The dialog that finds lyrics online, and the buttons that act on the lyrics on screen.

use std::time::Duration;

use gpui::{
    App, AppContext, Context, Entity, FontWeight, IntoElement, Render, SharedString, Subscription,
    Task, WeakEntity, Window, div, prelude::*, px, rgb,
};
use gpui_component::{
    WindowExt,
    checkbox::Checkbox,
    input::{Input, InputEvent, InputState},
};
use wispie_core::{
    LibraryTrack,
    lyrics_online::{LyricsSearch, LyricsSync, OnlineLyrics, choice_path, clean_tag, rank},
    lyrics_track::from_choice,
};

use super::{
    CAPTION_SIZE, Desktop, Glyph, color, icon_button, labels, meta_line, pill_button, time_label,
};
use crate::{library::title, lyrics_search, settings::support_directory};

const WIDTH: f32 = 780.0;
const EDGE: f32 = 32.0;
const LIST_SHARE: f32 = 0.44;
/// Everything in the dialog but its results, plus the margins around it.
const CHROME: f32 = 330.0;
const MIN_RESULTS: f32 = 200.0;
const MAX_RESULTS: f32 = 440.0;

/// Find and timing buttons for the lyrics on screen.
pub(super) fn controls(app: &Desktop, cx: &Context<Desktop>) -> Vec<gpui::AnyElement> {
    if app.playback.current().is_none() {
        return Vec::new();
    }
    let lyrics = app.lyrics.read(cx);
    let timing = lyrics.timing();
    let mut controls = Vec::new();
    if lyrics.timed() {
        controls.push(
            icon_button("lyrics-timing", Glyph::Timer, labels::LYRICS_TIMING)
                .when(timing, |button| button.text_color(rgb(color::accent())))
                .on_click(cx.listener(|app, _, _, cx| {
                    app.lyrics.update(cx, |lyrics, cx| lyrics.toggle_timing(cx));
                    cx.notify();
                }))
                .into_any_element(),
        );
    }
    controls.push(
        icon_button("lyrics-find", Glyph::Search, labels::FIND_LYRICS)
            .on_click(cx.listener(|app, _, window, cx| app.find_playing_lyrics(window, cx)))
            .into_any_element(),
    );
    controls
}

struct PreviewLine {
    at: Option<SharedString>,
    text: SharedString,
}

pub(crate) struct LyricsSearchView {
    app: WeakEntity<Desktop>,
    track: LibraryTrack,
    title: Entity<InputState>,
    artist: Entity<InputState>,
    /// What the shown results were found for.
    searched: LyricsSearch,
    results: Vec<OnlineLyrics>,
    selected: usize,
    preview: Vec<PreviewLine>,
    prefer_plain: bool,
    /// Lyrics were picked for this track before, so there is something to go back from.
    chosen: bool,
    error: Option<String>,
    searching: Option<Task<()>>,
    _subscriptions: [Subscription; 2],
}

impl LyricsSearchView {
    pub fn open(app: WeakEntity<Desktop>, track: LibraryTrack, window: &mut Window, cx: &mut App) {
        let view = cx.new(|cx| Self::new(app, track, window, cx));
        window.open_dialog(cx, move |dialog, window, _| {
            dialog
                .title(labels::FIND_LYRICS)
                .w(px(
                    WIDTH.min(f32::from(window.viewport_size().width) - EDGE * 2.0)
                ))
                .bg(rgb(color::surface()))
                .border_0()
                .child(view.clone())
        });
    }

    fn new(
        app: WeakEntity<Desktop>,
        track: LibraryTrack,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> Self {
        let mut field = |label, value: &str| {
            let value = clean_tag(value).to_owned();
            cx.new(|cx| {
                InputState::new(window, cx)
                    .placeholder(label)
                    .default_value(value)
            })
        };
        let name = field(labels::TRACK_TITLE, title(&track));
        let artist = field(labels::TRACK_ARTIST, &track.artist);
        let submit = |this: &mut Self, _, event: &InputEvent, cx: &mut Context<Self>| {
            if matches!(event, InputEvent::PressEnter { .. }) {
                this.search(cx);
            }
        };
        let subscriptions = [cx.subscribe(&name, submit), cx.subscribe(&artist, submit)];
        name.update(cx, |input, cx| input.focus(window, cx));
        let chosen = support_directory()
            .is_some_and(|support| choice_path(&support, &track.filename).is_file());
        let mut view = Self {
            app,
            track,
            title: name,
            artist,
            searched: LyricsSearch::default(),
            results: Vec::new(),
            selected: 0,
            preview: Vec::new(),
            prefer_plain: false,
            chosen,
            error: None,
            searching: None,
            _subscriptions: subscriptions,
        };
        view.search(cx);
        view
    }

    fn search(&mut self, cx: &mut Context<Self>) {
        self.searched = LyricsSearch {
            title: self.title.read(cx).value().to_string(),
            artist: self.artist.read(cx).value().to_string(),
            album: self.track.album.clone(),
            duration_ms: self.track.duration_ms.filter(|duration| *duration > 0),
        };
        let results = lyrics_search::search(self.searched.clone(), cx);
        // Replacing the task drops the answer to an earlier query.
        self.searching = Some(cx.spawn(async move |this, cx| {
            let results = results.await;
            let _ = this.update(cx, |this, cx| {
                this.searching = None;
                match results {
                    Ok(results) => {
                        this.error = results
                            .is_empty()
                            .then(|| labels::LYRICS_NO_RESULTS.to_owned());
                        this.show(results, cx);
                    }
                    Err(error) => {
                        this.error = Some(labels::LYRICS_SEARCH_FAILED.replace("{error}", &error));
                        this.show(Vec::new(), cx);
                    }
                }
            });
        }));
        cx.notify();
    }

    fn show(&mut self, results: Vec<OnlineLyrics>, cx: &mut Context<Self>) {
        self.results = if self.prefer_plain {
            rank(results, &self.searched, true)
        } else {
            results
        };
        self.select(0, cx);
    }

    fn select(&mut self, index: usize, cx: &mut Context<Self>) {
        self.selected = index;
        self.preview = self
            .results
            .get(index)
            .map(|result| from_choice(&result.choice(self.prefer_plain)).lines)
            .unwrap_or_default()
            .into_iter()
            .map(|line| PreviewLine {
                at: line
                    .start_us
                    .map(|start| time_label(Duration::from_micros(start.max(0) as u64)).into()),
                text: line.text.into(),
            })
            .collect();
        cx.notify();
    }

    fn set_prefer_plain(&mut self, prefer_plain: bool, cx: &mut Context<Self>) {
        self.prefer_plain = prefer_plain;
        let results = std::mem::take(&mut self.results);
        self.results = rank(results, &self.searched, prefer_plain);
        self.select(0, cx);
    }

    /// Saves the selected lyrics, or with `original` drops the ones picked before.
    fn finish(&mut self, original: bool, window: &mut Window, cx: &mut Context<Self>) {
        let choice = if original {
            None
        } else {
            let Some(result) = self.results.get(self.selected) else {
                return;
            };
            Some(result.choice(self.prefer_plain))
        };
        let filename = self.track.filename.clone();
        let _ = self
            .app
            .update(cx, |app, cx| app.choose_lyrics(filename, choice, cx));
        window.close_dialog(cx);
    }

    fn result_row(&self, index: usize, cx: &Context<Self>) -> impl IntoElement + use<> {
        let result = &self.results[index];
        let selected = index == self.selected;
        let sync = result.sync(self.prefer_plain);
        let badge = match sync {
            LyricsSync::Word => labels::LYRICS_BADGE_WORD,
            LyricsSync::Line => labels::LYRICS_BADGE_LINE,
            LyricsSync::Plain => labels::LYRICS_BADGE_PLAIN,
            LyricsSync::Instrumental => labels::LYRICS_BADGE_INSTRUMENTAL,
        };
        let length = result
            .duration_ms
            .map(|ms| time_label(Duration::from_millis(ms as u64)));
        div()
            .id(("lyrics-result", index))
            .w_full()
            .flex_none()
            .px_3()
            .py_2()
            .rounded_lg()
            .flex()
            .flex_col()
            .gap_0p5()
            .cursor_pointer()
            .map(|row| {
                if selected {
                    row.bg(rgb(color::selected()))
                } else {
                    row.hover(|row| row.bg(rgb(color::hover())))
                }
            })
            .child(
                div()
                    .w_full()
                    .truncate()
                    .text_sm()
                    .font_weight(FontWeight::SEMIBOLD)
                    .child(result.title.clone()),
            )
            .child(
                div()
                    .w_full()
                    .truncate()
                    .text_xs()
                    .text_color(rgb(color::MUTED))
                    .child(meta_line(&[&result.artist, &result.album])),
            )
            .child(
                div()
                    .flex()
                    .gap_2()
                    .text_size(px(CAPTION_SIZE))
                    .child(
                        div()
                            .font_weight(FontWeight::BOLD)
                            .text_color(rgb(match sync {
                                LyricsSync::Word | LyricsSync::Line => color::accent_text(),
                                LyricsSync::Plain | LyricsSync::Instrumental => color::DIM,
                            }))
                            .child(badge),
                    )
                    .children(length.map(|length| div().text_color(rgb(color::DIM)).child(length))),
            )
            .on_click(cx.listener(move |this, _, _, cx| this.select(index, cx)))
    }

    fn body(&self, cx: &Context<Self>) -> gpui::Div {
        let note = if self.searching.is_some() {
            Some(labels::LYRICS_SEARCHING.to_owned())
        } else {
            self.error.clone()
        };
        if let Some(note) = note {
            return div()
                .flex()
                .items_center()
                .justify_center()
                .px_8()
                .text_sm()
                .text_center()
                .text_color(rgb(color::MUTED))
                .child(note);
        }
        let instrumental = self
            .results
            .get(self.selected)
            .is_some_and(|result| result.instrumental);
        div()
            .flex()
            .gap_3()
            .child(
                div()
                    .id("lyrics-results")
                    .w(gpui::relative(LIST_SHARE))
                    .flex_none()
                    .h_full()
                    .flex()
                    .flex_col()
                    .gap_1()
                    .overflow_y_scroll()
                    .children((0..self.results.len()).map(|index| self.result_row(index, cx))),
            )
            .child(
                div()
                    // Keyed on the record, so each preview starts from its first line.
                    .id(("lyrics-preview", self.selected))
                    .flex_1()
                    .min_w_0()
                    .h_full()
                    .p_4()
                    .rounded_lg()
                    .bg(rgb(color::canvas()))
                    .overflow_y_scroll()
                    .text_sm()
                    .when(instrumental, |preview| {
                        preview
                            .text_color(rgb(color::MUTED))
                            .child(labels::LYRICS_INSTRUMENTAL)
                    })
                    .children(self.preview.iter().map(|line| {
                        div()
                            .flex()
                            .gap_3()
                            .py_0p5()
                            .children(line.at.clone().map(|at| {
                                div()
                                    .w(px(36.0))
                                    .flex_none()
                                    .text_color(rgb(color::DIM))
                                    .child(at)
                            }))
                            .child(div().flex_1().min_w_0().child(line.text.clone()))
                    })),
            )
    }
}

impl Render for LyricsSearchView {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let height =
            (f32::from(window.viewport_size().height) - CHROME).clamp(MIN_RESULTS, MAX_RESULTS);
        let ready = self.searching.is_none() && !self.results.is_empty();
        let field = |input: &Entity<InputState>| {
            div().flex_1().min_w_0().child(
                Input::new(input)
                    .appearance(false)
                    .rounded_lg()
                    .bg(rgb(color::canvas())),
            )
        };
        div()
            .flex()
            .flex_col()
            .gap_3()
            .child(
                div()
                    .flex()
                    .items_center()
                    .gap_2()
                    .child(field(&self.title))
                    .child(field(&self.artist))
                    .child(
                        pill_button("search-lyrics", Glyph::Search, labels::SEARCH_ACTION, false)
                            .bg(rgb(color::raised()))
                            .on_click(cx.listener(|this, _, _, cx| this.search(cx))),
                    ),
            )
            .child(self.body(cx).w_full().h(px(height)))
            .child(
                div()
                    .flex()
                    .items_center()
                    .gap_2()
                    .child(
                        Checkbox::new("plain-lyrics")
                            .label(labels::LYRICS_PLAIN_TEXT)
                            .checked(self.prefer_plain)
                            .on_click(cx.listener(|this, checked: &bool, _, cx| {
                                this.set_prefer_plain(*checked, cx)
                            })),
                    )
                    .child(div().flex_1())
                    .when(self.chosen, |footer| {
                        footer.child(
                            pill_button(
                                "original-lyrics",
                                Glyph::Refresh,
                                labels::LYRICS_USE_ORIGINAL,
                                false,
                            )
                            .bg(rgb(color::raised()))
                            .on_click(
                                cx.listener(|this, _, window, cx| this.finish(true, window, cx)),
                            ),
                        )
                    })
                    .child(
                        pill_button("use-lyrics", Glyph::Check, labels::LYRICS_USE, true)
                            .when(!ready, |button| button.opacity(0.4))
                            .on_click(cx.listener(move |this, _, window, cx| {
                                if ready {
                                    this.finish(false, window, cx);
                                }
                            })),
                    ),
            )
    }
}
