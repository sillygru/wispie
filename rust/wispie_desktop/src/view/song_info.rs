//! The dialog with everything Wispie knows about one song.

use std::time::Duration;

use gpui::{
    AppContext, Context, FontWeight, IntoElement, Render, SharedString, Task, Window, div,
    prelude::*, px, rgb,
};
use gpui_component::WindowExt;
use wispie_core::{Library, LibraryTrack, SongReport};

use super::{Desktop, SECTION_SIZE, color, day_label, file_size, labels, meta_line, time_label};
use crate::library::{local_path, title};

const WIDTH: f32 = 520.0;
const EDGE: f32 = 32.0;
const FACT_LABEL: f32 = 96.0;
/// Shown for a share the listening data cannot tell yet.
const UNKNOWN: &str = "-";

pub(super) struct SongInfoView {
    track: LibraryTrack,
    report: Option<SongReport>,
    error: Option<String>,
    _loading: Task<()>,
}

impl SongInfoView {
    pub fn open(
        app: &Desktop,
        track: LibraryTrack,
        window: &mut Window,
        cx: &mut Context<Desktop>,
    ) {
        let directory = app.saved_directory.clone();
        let library: Vec<String> = app
            .saved
            .all_tracks
            .iter()
            .map(|&index| app.saved.tracks[index].filename.clone())
            .collect();
        let filename = track.filename.clone();
        let path = local_path(&track.path);
        let read = cx.background_spawn(async move {
            let directory = directory.ok_or_else(String::new)?;
            Library::open_local(&directory)?.song_report(
                &filename,
                path.as_deref(),
                library.iter().map(String::as_str),
            )
        });
        let view = cx.new(|cx| Self {
            track,
            report: None,
            error: None,
            _loading: cx.spawn(async move |this, cx| {
                let report = read.await;
                let _ = this.update(cx, |this: &mut Self, cx| {
                    match report {
                        Ok(report) => this.report = Some(report),
                        Err(error) => {
                            this.error = Some(format!("{} {error}", labels::SONG_INFO_ERROR));
                        }
                    }
                    cx.notify();
                });
            }),
        });
        // The dialog opens once this update has finished with the app.
        window.defer(cx, move |window, cx| {
            window.open_dialog(cx, move |dialog, window, _| {
                dialog
                    .title(labels::SONG_INFO)
                    .w(px(
                        WIDTH.min(f32::from(window.viewport_size().width) - EDGE * 2.0)
                    ))
                    .bg(rgb(color::surface()))
                    .border_0()
                    .child(view.clone())
            });
        });
    }

    /// Plays, taste, heard and skipped. Dashes hold the places until the report is in.
    fn figures(&self) -> gpui::Div {
        let report = self.report.as_ref();
        let share = |value: Option<f64>| {
            value.map_or(UNKNOWN.to_owned(), |value| {
                labels::INFO_PERCENT.replace("{value}", &format!("{:.0}", value * 100.0))
            })
        };
        let figures = [
            (
                labels::STATS_PLAYS,
                report.map_or(UNKNOWN.to_owned(), |report| report.plays.to_string()),
            ),
            (labels::INFO_TASTE, share(report.and_then(|r| r.taste))),
            (labels::INFO_HEARD, share(report.and_then(|r| r.heard))),
            (labels::INFO_SKIPPED, share(report.and_then(|r| r.skipped))),
        ];
        div().flex().gap_2().children(figures.map(|(label, value)| {
            div()
                .flex_1()
                .min_w_0()
                .px_3()
                .py_3()
                .rounded_lg()
                .bg(rgb(color::canvas()))
                .flex()
                .flex_col()
                .gap_1()
                .child(
                    div()
                        .text_size(px(SECTION_SIZE))
                        .font_weight(FontWeight::BOLD)
                        .child(value),
                )
                .child(
                    div()
                        .truncate()
                        .text_xs()
                        .text_color(rgb(color::MUTED))
                        .child(label),
                )
        }))
    }

    fn facts(&self) -> Vec<(&'static str, SharedString)> {
        let track = &self.track;
        let path = local_path(&track.path);
        let mut facts = Vec::new();
        if let Some(report) = &self.report {
            facts.push((
                labels::SORT_LAST_PLAYED,
                report
                    .last_played
                    .as_ref()
                    .map_or(labels::INFO_NEVER.to_owned(), |at| {
                        meta_line(&[day_label(at), &at.time])
                    }),
            ));
            if let Some(at) = &report.added {
                facts.push((labels::INFO_ADDED, day_label(at).to_owned()));
            }
        }
        if let Some(ms) = track.duration_ms.and_then(|ms| u64::try_from(ms).ok()) {
            facts.push((labels::INFO_LENGTH, time_label(Duration::from_millis(ms))));
        }
        let extension = path
            .as_ref()
            .and_then(|path| path.extension())
            .map(|extension| extension.to_string_lossy().to_uppercase())
            .unwrap_or_default();
        let rates = self.report.as_ref();
        let sample_rate = rates
            .and_then(|report| report.sample_rate)
            .map(|hz| labels::SAMPLE_RATE.replace("{rate}", &(f64::from(hz) / 1000.0).to_string()))
            .unwrap_or_default();
        let bitrate = rates
            .and_then(|report| report.bitrate)
            .map(|kbps| labels::BITRATE.replace("{rate}", &kbps.to_string()))
            .unwrap_or_default();
        facts.push((
            labels::INFO_FORMAT,
            meta_line(&[&extension, &sample_rate, &bitrate]),
        ));
        if let Some(size) = rates.and_then(|report| report.file_size) {
            facts.push((labels::INFO_SIZE, file_size(size)));
        }
        facts.push((labels::INFO_GENRE, track.genres.join(", ")));
        facts.push((
            labels::INFO_LYRICS,
            if track.has_lyrics {
                labels::INFO_LYRICS_AVAILABLE
            } else {
                labels::INFO_LYRICS_NONE
            }
            .to_owned(),
        ));
        facts.push((
            labels::INFO_PATH,
            path.map_or(track.path.clone(), |path| path.display().to_string()),
        ));
        facts
            .into_iter()
            .filter(|(_, value)| !value.is_empty())
            .map(|(label, value)| (label, value.into()))
            .collect()
    }
}

impl Render for SongInfoView {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        let track = &self.track;
        let rank = self.report.as_ref().and_then(|report| report.rank);
        div()
            .flex()
            .flex_col()
            .gap_4()
            .child(
                div()
                    .flex()
                    .flex_col()
                    .gap_0p5()
                    .child(
                        div()
                            .text_size(px(SECTION_SIZE))
                            .font_weight(FontWeight::BOLD)
                            .child(title(track).to_owned()),
                    )
                    .child(
                        div()
                            .text_sm()
                            .text_color(rgb(color::MUTED))
                            .child(meta_line(&[&track.artist, &track.album])),
                    )
                    .children(rank.map(|rank| {
                        div()
                            .text_sm()
                            .font_weight(FontWeight::SEMIBOLD)
                            .text_color(rgb(color::accent_text()))
                            .child(labels::INFO_RANK.replace("{rank}", &rank.to_string()))
                    })),
            )
            .child(self.figures())
            .child(div().flex().flex_col().gap_2().text_sm().children(
                self.facts().into_iter().map(|(label, value)| {
                    div()
                        .flex()
                        .gap_3()
                        .child(
                            div()
                                .w(px(FACT_LABEL))
                                .flex_none()
                                .text_color(rgb(color::MUTED))
                                .child(label),
                        )
                        .child(div().flex_1().min_w_0().child(value))
                }),
            ))
            .children(
                self.error
                    .clone()
                    .map(|error| div().text_sm().text_color(rgb(color::DANGER)).child(error)),
            )
    }
}
