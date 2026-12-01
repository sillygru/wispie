use std::{sync::Arc, time::Duration};

use gpui::{
    Context, FontWeight, HighlightStyle, ListAlignment, ListOffset, ListState, Render, StyledText,
    Task, Window, div, list, prelude::*, px, rgb,
};
use gpui_component::scroll::ScrollableElement;
use wispie_core::lyrics_track::{LyricCursor, TrackLyrics, read_sidecar};

use crate::{icons::Glyph, labels, library::local_path, view};

pub struct LyricsPane {
    source: Option<String>,
    lyrics: Option<Arc<TrackLyrics>>,
    active: Option<LyricCursor>,
    list: ListState,
    _load: Option<Task<()>>,
    position: Duration,
}

impl LyricsPane {
    pub fn new() -> Self {
        Self {
            source: None,
            lyrics: None,
            active: None,
            list: ListState::new(0, ListAlignment::Top, px(120.0)).measure_all(),
            _load: None,
            position: Duration::ZERO,
        }
    }

    pub fn invalidate(&mut self, cx: &mut Context<Self>) {
        self.source = None;
        self.lyrics = None;
        self.active = None;
        self._load = None;
        self.list.reset(0);
        cx.notify();
    }

    pub fn sync(&mut self, source: Option<&str>, position: Duration, cx: &mut Context<Self>) {
        self.position = position;
        if self.source.as_deref() != source {
            self.invalidate(cx);
            self.source = source.map(str::to_owned);
            if let Some(source) = source.map(str::to_owned) {
                let read = cx.background_spawn(async move {
                    local_path(&source)
                        .map_or_else(TrackLyrics::default, |path| read_sidecar(&path))
                });
                self._load = Some(cx.spawn(async move |entity, cx| {
                    let lyrics = read.await;
                    let _ = entity.update(cx, |pane, cx| {
                        pane.list.reset(lyrics.lines.len());
                        pane.lyrics = Some(Arc::new(lyrics));
                        pane.update_cursor(cx);
                        cx.notify();
                    });
                }));
            }
        }
        self.update_cursor(cx);
    }

    fn update_cursor(&mut self, cx: &mut Context<Self>) {
        let micros = self.position.as_micros().min(i64::MAX as u128) as i64;
        let active = self
            .lyrics
            .as_ref()
            .and_then(|lyrics| lyrics.cursor(micros));
        if active == self.active {
            return;
        }
        let line = active.map(|cursor| cursor.line);
        let previous = self.active.map(|cursor| cursor.line);
        if line != previous {
            match (line, previous) {
                (Some(line), Some(previous)) if line.abs_diff(previous) <= 1 => {
                    self.list.scroll_to_reveal_item(line);
                }
                (line, _) => self.list.scroll_to(ListOffset {
                    item_ix: line.unwrap_or_default().saturating_sub(1),
                    offset_in_item: px(0.0),
                }),
            }
        }
        self.active = active;
        cx.notify();
    }
}

impl Render for LyricsPane {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        let lyrics = match &self.lyrics {
            Some(lyrics) if !lyrics.lines.is_empty() => lyrics.clone(),
            _ => {
                let label = match (&self.source, &self.lyrics) {
                    (None, _) => labels::PICK_TRACK,
                    (_, None) => labels::LYRICS_LOADING,
                    _ => labels::LYRICS_UNAVAILABLE,
                };
                return div()
                    .size_full()
                    .child(view::panel_empty(Glyph::Lyrics, label));
            }
        };
        let active = self.active;
        let timed = lyrics
            .lines
            .first()
            .is_some_and(|line| line.start_us.is_some());
        div()
            .size_full()
            .relative()
            .child(
                list(self.list.clone(), move |index, _, _| {
                    let line = &lyrics.lines[index];
                    let selected = active.is_some_and(|cursor| cursor.line == index);
                    let mut text = StyledText::new(line.text.clone());
                    if let Some(word) = active
                        .filter(|cursor| cursor.line == index)
                        .and_then(|cursor| cursor.word)
                        .and_then(|index| line.words.get(index))
                    {
                        text = text.with_highlights([(
                            word.text_range.clone(),
                            HighlightStyle {
                                color: Some(rgb(view::color::APRICOT).into()),
                                ..Default::default()
                            },
                        )]);
                    }
                    div()
                        .w_full()
                        .min_w_0()
                        .px_3()
                        .py_2()
                        .rounded_lg()
                        .text_lg()
                        .line_height(gpui::relative(1.34))
                        .font_weight(FontWeight::SEMIBOLD)
                        .text_color(rgb(if timed {
                            view::color::MUTED
                        } else {
                            view::color::TEXT
                        }))
                        .when(selected, |line| {
                            line.bg(rgb(view::color::WARM_SURFACE))
                                .text_color(rgb(view::color::TEXT))
                        })
                        .child(text)
                        .into_any_element()
                })
                .size_full()
                .pr_2(),
            )
            .vertical_scrollbar(&self.list)
    }
}
