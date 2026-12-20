//! Listening stats: the core folds the play log, this page draws it.

use std::sync::Arc;

use gpui::{
    AnyElement, AnyView, Context, Entity, FontWeight, IntoElement, Render, RenderImage,
    SharedString, StyleRefinement, Subscription, WeakEntity, Window, div, prelude::*, px, rgb,
};
use gpui_component::{scroll::ScrollableElement, tooltip::Tooltip};
use wispie_core::{InsightsBucket, InsightsRange, InsightsRanked, LibraryTrack, ListeningInsights};

use super::{
    CAPTION_SIZE, DISPLAY_SIZE, Desktop, Glyph, Layout, PAGE_PAD, SECTION_SIZE, artwork, banner,
    color, eyebrow, labels, page_title, panel_empty, portrait,
};
use crate::{Page, artwork::Size, theme::Palette};

/// Below this the hero and its tiles, the rhythm cards and the top list stack.
const WIDE: f32 = 780.0;
const HERO_FIGURE: f32 = 56.0;
const TILE_FIGURE: f32 = 24.0;
const HIGHLIGHT_FIGURE: f32 = 30.0;
const TREND_HEIGHT: f32 = 160.0;
const RHYTHM_HEIGHT: f32 = 120.0;
const BAR_GAP: f32 = 3.0;
const BAR_MIN: f32 = 3.0;
/// Few bars spread over a wide card read as slabs, so a bar stops growing past this.
const BAR_MAX: f32 = 36.0;
const BAR_RADIUS: f32 = 5.0;
/// Most axis labels a chart prints before it starts skipping some.
const AXIS_LABELS: usize = 12;
const RANK_WIDTH: f32 = 28.0;
const TOP_COVER: f32 = 48.0;
const LEAD_COVER: f32 = 72.0;
const METER_HEIGHT: f32 = 4.0;
const SEGMENT_HEIGHT: f32 = 34.0;

/// Which leaderboard the "Your top" block shows.
#[derive(Clone, Copy, PartialEq, Eq, Default)]
pub(crate) enum TopList {
    #[default]
    Tracks,
    Artists,
    Albums,
}

impl TopList {
    const ALL: [Self; 3] = [Self::Tracks, Self::Artists, Self::Albums];

    fn label(self) -> &'static str {
        match self {
            Self::Tracks => labels::STATS_TOP_TRACKS,
            Self::Artists => labels::STATS_TOP_ARTISTS,
            Self::Albums => labels::STATS_TOP_ALBUMS,
        }
    }
}

fn range_label(range: InsightsRange) -> &'static str {
    match range {
        InsightsRange::Week => labels::STATS_RANGE_WEEK,
        InsightsRange::Month => labels::STATS_RANGE_MONTH,
        InsightsRange::Quarter => labels::STATS_RANGE_QUARTER,
        InsightsRange::Year => labels::STATS_RANGE_YEAR,
        InsightsRange::AllTime => labels::STATS_RANGE_ALL_TIME,
    }
}

fn range_title(range: InsightsRange) -> &'static str {
    match range {
        InsightsRange::Week => labels::STATS_RANGE_WEEK_TITLE,
        InsightsRange::Month => labels::STATS_RANGE_MONTH_TITLE,
        InsightsRange::Quarter => labels::STATS_RANGE_QUARTER_TITLE,
        InsightsRange::Year => labels::STATS_RANGE_YEAR_TITLE,
        InsightsRange::AllTime => labels::STATS_RANGE_ALL_TIME_TITLE,
    }
}

/// Everything the page draws for one range, derived once when the summary lands so a
/// scrolling frame only builds elements.
pub(crate) struct StatsModel {
    insights: ListeningInsights,
    trend: Chart,
    hours: Chart,
    weekdays: Chart,
    top: [Vec<TopEntry>; 3],
    top_queue: Arc<[String]>,
}

/// A ranked row resolved against the library: the track whose cover it wears and what it opens.
struct TopEntry {
    track: Option<LibraryTrack>,
    target: Target,
}

impl StatsModel {
    pub(crate) fn new(app: &Desktop, insights: ListeningInsights) -> Self {
        let trend = {
            let points = &insights.trend;
            let values: Vec<i64> = points.iter().map(|point| point.listened_ms).collect();
            let tooltips = points
                .iter()
                .map(|point| {
                    format!(
                        "{} \u{00b7} {} \u{00b7} {}",
                        point.caption,
                        duration_label(point.listened_ms),
                        play_count(point.plays)
                    )
                })
                .collect();
            let axis = points.iter().map(|point| point.label.clone()).collect();
            let peak = points
                .iter()
                .filter(|point| point.listened_ms > 0)
                .max_by_key(|point| point.listened_ms)
                .map(|point| (point.caption.clone(), point.listened_ms));
            Chart::new(
                &values,
                axis,
                tooltips,
                points.len().div_ceil(AXIS_LABELS),
                peak,
            )
        };
        let hours = bucket_chart(&insights.by_hour, &hour_label, 6);
        let weekdays = bucket_chart(
            &insights.by_weekday,
            &|index| WEEKDAYS.get(index).copied().unwrap_or_default().to_owned(),
            1,
        );
        let top = TopList::ALL.map(|list| {
            let rows = match list {
                TopList::Tracks => &insights.top_songs,
                TopList::Artists => &insights.top_artists,
                TopList::Albums => &insights.top_albums,
            };
            rows.iter().map(|row| resolve(app, list, row)).collect()
        });
        let top_queue = insights
            .top_songs
            .iter()
            .filter_map(|row| row.filename.clone())
            .collect();
        Self {
            insights,
            trend,
            hours,
            weekdays,
            top,
            top_queue,
        }
    }
}

fn resolve(app: &Desktop, list: TopList, row: &InsightsRanked) -> TopEntry {
    let saved = &app.saved;
    let (track, target) = match list {
        TopList::Tracks => {
            let track = row.filename.as_ref().and_then(|filename| {
                saved
                    .tracks
                    .iter()
                    .find(|track| &track.filename == filename)
                    .cloned()
            });
            let target = match (&track, &row.filename) {
                (Some(_), Some(filename)) => Target::Track(filename.clone()),
                _ => Target::None,
            };
            (track, target)
        }
        TopList::Artists => match saved.artists.iter().find(|artist| artist.name == row.name) {
            Some(artist) => (
                artist
                    .tracks
                    .first()
                    .map(|&index| saved.tracks[index].clone()),
                Target::Page(Page::Artist(artist.key.clone())),
            ),
            None => (None, Target::None),
        },
        TopList::Albums => {
            let album = saved
                .albums
                .iter()
                .find(|album| {
                    album.title == row.name
                        && row
                            .detail
                            .as_ref()
                            .is_none_or(|artist| &album.artist == artist)
                })
                .or_else(|| saved.albums.iter().find(|album| album.title == row.name));
            match album {
                Some(album) => (
                    album
                        .tracks
                        .first()
                        .map(|&index| saved.tracks[index].clone()),
                    Target::Page(Page::Album(album.key.clone())),
                ),
                None => (None, Target::None),
            }
        }
    };
    TopEntry { track, target }
}

/// The page as its own view. GPUI redraws every uncached view whenever any entity notifies,
/// and the lyrics pane notifies each frame, so the page replays its last paint until an input
/// it reads changes, it is hovered or scrolled, or its bounds move.
pub(crate) struct StatsView {
    desktop: WeakEntity<Desktop>,
    layout: Layout,
    key: Option<StatsKey>,
    _observe: Subscription,
}

/// Every piece of app state the page reads apart from the window size.
#[derive(PartialEq)]
struct StatsKey {
    range: InsightsRange,
    top: TopList,
    shown: Option<(InsightsRange, Result<usize, String>)>,
    loading: bool,
    loading_library: bool,
    palette: Option<Palette>,
    covers_reset: bool,
}

impl StatsKey {
    fn of(app: &Desktop) -> Self {
        Self {
            range: app.stats_range,
            top: app.stats_top,
            shown: app.insights.as_ref().map(|(range, model)| {
                (
                    *range,
                    model
                        .as_ref()
                        .map(|model| Arc::as_ptr(model) as usize)
                        .map_err(Clone::clone),
                )
            }),
            loading: app.insights_task.is_some(),
            loading_library: app.loading_library,
            palette: app.theme.applied(),
            covers_reset: app.artwork.invalidate,
        }
    }
}

impl StatsView {
    fn new(desktop: Entity<Desktop>, layout: Layout, cx: &mut Context<Self>) -> Self {
        let observe = cx.observe(&desktop, |view, desktop, cx| {
            let key = StatsKey::of(desktop.read(cx));
            if view.key.as_ref() != Some(&key) {
                view.key = Some(key);
                cx.notify();
            }
        });
        Self {
            desktop: desktop.downgrade(),
            layout,
            key: None,
            _observe: observe,
        }
    }
}

impl Render for StatsView {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let layout = self.layout;
        let key = &mut self.key;
        self.desktop
            .update(cx, |app, cx| {
                *key = Some(StatsKey::of(app));
                render(app, layout, window, cx)
            })
            .unwrap_or_else(|_| div().into_any_element())
    }
}

/// The stats page element, drawn through its cached view.
pub fn cached(app: &mut Desktop, layout: Layout, cx: &mut Context<Desktop>) -> AnyElement {
    let view = match &app.stats_view {
        Some(view) => {
            // A new width also moves the view's bounds, which already defeats the cache.
            view.update(cx, |view, _| view.layout = layout);
            view.clone()
        }
        None => {
            let desktop = cx.entity();
            let view = cx.new(|cx| StatsView::new(desktop, layout, cx));
            app.stats_view = Some(view.clone());
            view
        }
    };
    AnyView::from(view)
        .cached(
            StyleRefinement::default()
                .flex_1()
                .min_w_0()
                .min_h_0()
                .flex(),
        )
        .into_any_element()
}

fn render(
    app: &mut Desktop,
    layout: Layout,
    window: &mut Window,
    cx: &mut Context<Desktop>,
) -> AnyElement {
    let loading = app.insights_task.is_some();
    let model = match &app.insights {
        Some((_, Ok(model))) => model.clone(),
        Some((_, Err(error))) => {
            return centered(div().max_w(px(520.0)).child(banner(error.clone())));
        }
        None if loading || app.loading_library => {
            return centered(
                div()
                    .h(px(200.0))
                    .child(panel_empty(Glyph::Stats, labels::STATS_LOADING)),
            );
        }
        None => return centered(empty_history()),
    };
    let insights = &model.insights;
    if insights.first_play_ms.is_none() {
        return centered(empty_history());
    }
    // A refresh of the range on screen stays quiet; another range loading dims the old one.
    let stale = loading
        && app
            .insights
            .as_ref()
            .is_some_and(|(shown, _)| *shown != app.stats_range);
    let shown_range = app
        .insights
        .as_ref()
        .map_or(app.stats_range, |(range, _)| *range);
    let wide = layout.content >= WIDE;

    let body = div()
        .w_full()
        .flex()
        .flex_col()
        .gap_10()
        .child(header(app, wide, cx))
        .child(summary(shown_range, insights, wide))
        .child(section(
            labels::STATS_OVER_TIME,
            None,
            trend_card(&model).into_any_element(),
        ))
        .child(section(
            labels::STATS_WHEN,
            None,
            rhythm(&model, wide).into_any_element(),
        ))
        .child(section(
            labels::STATS_TOP,
            Some(top_tabs(app.stats_top, cx).into_any_element()),
            top_list(app, &model, wide, window, cx),
        ))
        .child(section(
            labels::STATS_HIGHLIGHTS,
            None,
            highlights(insights, wide).into_any_element(),
        ))
        .when(stale, |body| body.opacity(0.6));

    // The cached view lays the page out as its own root, so it fills the view's bounds
    // rather than growing to its content, which is what leaves something to scroll.
    div()
        .relative()
        .size_full()
        .child(
            div()
                .id("stats-page")
                .size_full()
                .overflow_y_scroll()
                .track_scroll(&app.stats_scroll)
                .px(px(PAGE_PAD))
                .pt_2()
                .pb_12()
                .child(body),
        )
        .vertical_scrollbar(&app.stats_scroll)
        .into_any_element()
}

fn centered(child: impl IntoElement) -> AnyElement {
    div()
        .size_full()
        .flex()
        .items_center()
        .justify_center()
        .p(px(PAGE_PAD))
        .child(child)
        .into_any_element()
}

fn empty_history() -> gpui::Div {
    div()
        .flex()
        .flex_col()
        .items_center()
        .gap_4()
        .max_w(px(420.0))
        .text_center()
        .child(
            div()
                .size_20()
                .rounded_full()
                .flex()
                .items_center()
                .justify_center()
                .bg(rgb(color::selected()))
                .child(
                    Glyph::Stats
                        .icon()
                        .size(px(34.0))
                        .text_color(rgb(color::accent_text())),
                ),
        )
        .child(
            div()
                .text_size(px(SECTION_SIZE))
                .font_weight(FontWeight::BOLD)
                .child(labels::STATS_EMPTY_TITLE),
        )
        .child(
            div()
                .text_sm()
                .text_color(rgb(color::MUTED))
                .child(labels::STATS_EMPTY),
        )
}

fn header(app: &Desktop, wide: bool, cx: &Context<Desktop>) -> gpui::Div {
    let ranges = segmented(InsightsRange::ALL.into_iter().map(|range| {
        let selected = app.stats_range == range;
        segment(
            SharedString::from(format!("stats-range-{}", range as usize)),
            range_label(range),
            selected,
        )
        .on_click(cx.listener(move |app, _, _, cx| app.set_stats_range(range, cx)))
    }));
    div()
        .flex()
        .flex_wrap()
        .gap_5()
        .when(wide, |header| header.items_end().justify_between())
        .when(!wide, |header| header.flex_col())
        .child(
            div()
                .flex()
                .flex_col()
                .gap_2()
                .child(eyebrow(labels::STATS_EYEBROW))
                .child(page_title(labels::STATS_TITLE, DISPLAY_SIZE)),
        )
        .child(ranges)
}

/// A pill track of mutually exclusive options.
fn segmented(items: impl Iterator<Item = gpui::Stateful<gpui::Div>>) -> gpui::Div {
    div()
        .flex_none()
        .flex()
        .p_1()
        .gap_1()
        .rounded_full()
        .bg(rgb(color::sidebar()))
        .children(items)
}

fn segment(id: SharedString, label: &'static str, selected: bool) -> gpui::Stateful<gpui::Div> {
    div()
        .id(id)
        .h(px(SEGMENT_HEIGHT))
        .px_4()
        .flex()
        .items_center()
        .rounded_full()
        .text_sm()
        .font_weight(FontWeight::SEMIBOLD)
        .map(|segment| {
            if selected {
                segment
                    .bg(rgb(color::accent()))
                    .text_color(rgb(color::ink()))
            } else {
                segment
                    .cursor_pointer()
                    .text_color(rgb(color::MUTED))
                    .hover(|segment| segment.bg(rgb(color::hover())).text_color(rgb(color::TEXT)))
            }
        })
        .child(label)
}

fn section(title: &'static str, actions: Option<AnyElement>, body: AnyElement) -> gpui::Div {
    div()
        .flex()
        .flex_col()
        .gap_4()
        .child(
            div()
                .flex()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap_3()
                .child(
                    div()
                        .text_size(px(SECTION_SIZE))
                        .font_weight(FontWeight::BOLD)
                        .child(title),
                )
                .children(actions),
        )
        .child(body)
}

fn card() -> gpui::Div {
    div().p_6().rounded_2xl().bg(rgb(color::sidebar()))
}

fn caption(text: &str) -> gpui::Div {
    div()
        .text_size(px(CAPTION_SIZE))
        .font_weight(FontWeight::BOLD)
        .child(text.to_uppercase())
}

/// One card for the range at a glance: listening time leads, the counts sit beside it.
fn summary(range: InsightsRange, insights: &ListeningInsights, wide: bool) -> gpui::Div {
    let days = if insights.active_days == 1 {
        labels::STATS_ACTIVE_DAY_ONE.to_owned()
    } else {
        labels::STATS_ACTIVE_DAYS.replace("{count}", &insights.active_days.to_string())
    };
    let pill = trend_line(range, insights).map(|(glyph, text)| {
        div()
            .flex_none()
            .flex()
            .items_center()
            .gap_2()
            .px_3()
            .py_1p5()
            .rounded_full()
            .bg(rgb(color::selected()))
            .text_color(rgb(color::accent_text()))
            .text_sm()
            .font_weight(FontWeight::SEMIBOLD)
            .child(glyph.icon().size(px(14.0)))
            .child(text)
    });
    let lead = div()
        .flex_1()
        .min_w_0()
        .flex()
        .flex_col()
        .gap_3()
        .child(
            div()
                .flex()
                .items_center()
                .gap_2()
                .text_color(rgb(color::MUTED))
                .child(Glyph::Clock.icon().size(px(15.0)))
                .child(caption(labels::STATS_TIME_LISTENED)),
        )
        .child(
            div()
                .text_size(px(HERO_FIGURE))
                .line_height(gpui::relative(1.0))
                .font_weight(FontWeight::EXTRA_BOLD)
                .text_color(rgb(color::accent_text()))
                .child(duration_label(insights.listened_ms)),
        )
        .child(
            div()
                .text_sm()
                .text_color(rgb(color::MUTED))
                .child(format!("{} \u{00b7} {days}", range_title(range))),
        )
        .when_some(pill, |lead, pill| {
            lead.child(div().flex().pt_1().child(pill))
        });

    let starts = insights.plays + insights.skips;
    let skip_rate = percent(insights.skips, starts);
    let figures = [
        (labels::STATS_PLAYS, insights.plays.to_string(), None),
        (
            labels::STATS_SKIPS,
            insights.skips.to_string(),
            (starts > 0)
                .then(|| labels::STATS_SKIP_RATE.replace("{percent}", &skip_rate.to_string())),
        ),
        (
            labels::STATS_TRACKS,
            insights.unique_songs.to_string(),
            None,
        ),
        (
            labels::STATS_STREAK,
            insights.current_streak.to_string(),
            Some(
                labels::STATS_STREAK_BEST.replace("{count}", &insights.longest_streak.to_string()),
            ),
        ),
    ];
    let figure = |(label, value, detail): (&'static str, String, Option<String>)| {
        div()
            .flex_1()
            .min_w_0()
            .px_4()
            .py_3()
            .rounded_xl()
            .bg(rgb(color::surface()))
            .flex()
            .flex_col()
            .gap_1()
            .child(
                div()
                    .truncate()
                    .text_sm()
                    .text_color(rgb(color::MUTED))
                    .child(label),
            )
            .child(
                div()
                    .text_size(px(TILE_FIGURE))
                    .line_height(gpui::relative(1.15))
                    .font_weight(FontWeight::BOLD)
                    .child(value),
            )
            .child(
                div()
                    .truncate()
                    .text_xs()
                    .text_color(rgb(color::DIM))
                    // Keeps the four cells one height whether or not they carry a detail.
                    .child(detail.unwrap_or_else(|| "\u{00a0}".to_owned())),
            )
    };
    let [a, b, c, d] = figures.map(figure);
    let grid = div()
        .flex_1()
        .min_w_0()
        .flex()
        .flex_col()
        .gap_2()
        .child(div().flex().gap_2().child(a).child(b))
        .child(div().flex().gap_2().child(c).child(d));
    card()
        .p_8()
        .flex()
        .gap_8()
        .map(|card| {
            if wide {
                card.items_center()
            } else {
                card.flex_col()
            }
        })
        .child(lead)
        .child(grid)
}

/// How this window compares with the one before it, when there is one to compare.
fn trend_line(range: InsightsRange, insights: &ListeningInsights) -> Option<(Glyph, String)> {
    let change = insights.listened_trend;
    if range == InsightsRange::AllTime || change.previous <= 0 {
        return None;
    }
    let delta = (change.current - change.previous) as f64 / change.previous as f64 * 100.0;
    let amount = delta.abs().round() as i64;
    Some(if amount < 3 {
        (Glyph::ArrowRight, labels::STATS_TREND_SAME.to_owned())
    } else if delta > 0.0 {
        (
            Glyph::ArrowUp,
            labels::STATS_TREND_UP.replace("{percent}", &amount.to_string()),
        )
    } else {
        (
            Glyph::ArrowDown,
            labels::STATS_TREND_DOWN.replace("{percent}", &amount.to_string()),
        )
    })
}

/// One bar of a chart: its height share, hover text and whether it leads.
struct Bar {
    share: f32,
    tooltip: SharedString,
    peak: bool,
}

/// One printed axis label and how many bars it sits under.
struct Tick {
    label: SharedString,
    span: usize,
    peak: bool,
}

/// A bar chart's prepared bars, axis and leading entry (its name and listening time).
struct Chart {
    bars: Vec<Bar>,
    ticks: Vec<Tick>,
    peak: Option<(String, i64)>,
}

impl Chart {
    fn new(
        values: &[i64],
        axis: Vec<String>,
        tooltips: Vec<String>,
        every: usize,
        peak: Option<(String, i64)>,
    ) -> Self {
        let max = values.iter().copied().max().unwrap_or(0);
        let bars: Vec<Bar> = values
            .iter()
            .zip(tooltips)
            .map(|(&value, tooltip)| Bar {
                share: if max > 0 {
                    value as f32 / max as f32
                } else {
                    0.0
                },
                tooltip: tooltip.into(),
                peak: max > 0 && value == max,
            })
            .collect();
        // One label per run of bars, under the run's middle bar, so skipped labels cost no
        // elements on every frame.
        let every = every.max(1);
        let ticks = (0..bars.len())
            .step_by(every)
            .map(|start| {
                let span = every.min(bars.len() - start);
                let middle = start + span / 2;
                Tick {
                    label: axis.get(middle).cloned().unwrap_or_default().into(),
                    span,
                    peak: bars[middle].peak,
                }
            })
            .collect();
        Self { bars, ticks, peak }
    }

    fn render(&self, id: &'static str, height: f32) -> gpui::Div {
        let columns = self.bars.iter().enumerate().map(|(position, bar)| {
            let tooltip = bar.tooltip.clone();
            let fill = div()
                .w_full()
                .max_w(px(BAR_MAX))
                .rounded_t(px(BAR_RADIUS))
                .rounded_b(px(1.0));
            let fill = if bar.share > 0.0 {
                fill.h(px((height * bar.share).max(BAR_MIN)))
                    .bg(rgb(if bar.peak {
                        color::accent()
                    } else {
                        color::selected()
                    }))
            } else {
                fill.h(px(2.0)).bg(rgb(color::surface()))
            };
            div()
                .id((id, position))
                .flex_1()
                .min_w_0()
                .h_full()
                .flex()
                .items_end()
                .justify_center()
                .child(fill)
                .hover(|column| column.opacity(0.8))
                .tooltip(move |window, cx| Tooltip::new(tooltip.clone()).build(window, cx))
        });
        let ticks = self.ticks.iter().map(|tick| {
            let mut label = div()
                .flex_basis(px(0.0))
                .min_w_0()
                .flex()
                .justify_center()
                .text_size(px(CAPTION_SIZE))
                .text_color(rgb(if tick.peak {
                    color::accent_text()
                } else {
                    color::DIM
                }))
                .child(tick.label.clone());
            label.style().flex_grow = Some(tick.span as f32);
            label
        });
        div()
            .flex()
            .flex_col()
            .gap_2()
            .child(
                div()
                    .h(px(height))
                    .flex()
                    .items_end()
                    .gap(px(BAR_GAP))
                    .children(columns),
            )
            .child(div().flex().gap(px(BAR_GAP)).children(ticks))
    }
}

fn bucket_chart(buckets: &[InsightsBucket], name: &dyn Fn(usize) -> String, every: usize) -> Chart {
    let values: Vec<i64> = buckets.iter().map(|bucket| bucket.listened_ms).collect();
    let axis = buckets.iter().map(|bucket| name(bucket.index)).collect();
    let tooltips = buckets
        .iter()
        .map(|bucket| {
            format!(
                "{} \u{00b7} {} \u{00b7} {}",
                name(bucket.index),
                duration_label(bucket.listened_ms),
                play_count(bucket.plays)
            )
        })
        .collect();
    let peak = buckets
        .iter()
        .filter(|bucket| bucket.listened_ms > 0)
        .max_by_key(|bucket| bucket.listened_ms)
        .map(|bucket| (name(bucket.index), bucket.listened_ms));
    Chart::new(&values, axis, tooltips, every, peak)
}

fn trend_card(model: &StatsModel) -> gpui::Div {
    let chart = &model.trend;
    // The summary already gives the total, so this card only names its busiest stretch.
    card()
        .flex()
        .flex_col()
        .gap_6()
        .when_some(chart.peak.as_ref(), |card, (when, listened)| {
            card.child(peak_line(when, *listened))
        })
        .map(|card| {
            if chart.peak.is_none() {
                card.child(no_listening(TREND_HEIGHT))
            } else {
                card.child(chart.render("trend-bar", TREND_HEIGHT))
            }
        })
}

fn peak_line(when: &str, listened: i64) -> gpui::Div {
    div()
        .flex()
        .items_center()
        .gap_2()
        .text_sm()
        .child(div().size(px(8.0)).rounded_full().bg(rgb(color::accent())))
        .child(
            div()
                .text_color(rgb(color::MUTED))
                .child(labels::STATS_PEAK.replace("{when}", when)),
        )
        .child(
            div()
                .font_weight(FontWeight::BOLD)
                .child(duration_label(listened)),
        )
}

fn no_listening(height: f32) -> gpui::Div {
    div()
        .h(px(height))
        .flex()
        .items_center()
        .justify_center()
        .text_sm()
        .text_color(rgb(color::DIM))
        .child(labels::STATS_NO_LISTENING)
}

fn hour_label(hour: usize) -> String {
    match hour {
        0 => labels::STATS_HOUR_AM.replace("{hour}", "12"),
        1..=11 => labels::STATS_HOUR_AM.replace("{hour}", &hour.to_string()),
        12 => labels::STATS_HOUR_PM.replace("{hour}", "12"),
        _ => labels::STATS_HOUR_PM.replace("{hour}", &(hour - 12).to_string()),
    }
}

const WEEKDAYS: [&str; 7] = [
    labels::STATS_MONDAY,
    labels::STATS_TUESDAY,
    labels::STATS_WEDNESDAY,
    labels::STATS_THURSDAY,
    labels::STATS_FRIDAY,
    labels::STATS_SATURDAY,
    labels::STATS_SUNDAY,
];

fn rhythm(model: &StatsModel, wide: bool) -> gpui::Div {
    let card_for = |id: &'static str, title: &'static str, glyph: Glyph, chart: &Chart| {
        card()
            .flex_1()
            .min_w_0()
            .flex()
            .flex_col()
            .gap_5()
            .child(
                div()
                    .flex()
                    .items_center()
                    .gap_3()
                    .child(
                        glyph
                            .icon()
                            .size(px(18.0))
                            .text_color(rgb(color::accent_text())),
                    )
                    .child(
                        div()
                            .flex_1()
                            .min_w_0()
                            .font_weight(FontWeight::SEMIBOLD)
                            .child(title),
                    )
                    .when_some(chart.peak.as_ref(), |row, (when, _)| {
                        row.child(
                            div()
                                .flex_none()
                                .text_sm()
                                .text_color(rgb(color::MUTED))
                                .child(labels::STATS_PEAK.replace("{when}", when)),
                        )
                    }),
            )
            .map(|card| {
                if chart.peak.is_none() {
                    card.child(no_listening(RHYTHM_HEIGHT))
                } else {
                    card.child(chart.render(id, RHYTHM_HEIGHT))
                }
            })
    };
    let hours = card_for(
        "hour-bar",
        labels::STATS_BY_HOUR,
        Glyph::Clock,
        &model.hours,
    );
    let weekdays = card_for(
        "weekday-bar",
        labels::STATS_BY_WEEKDAY,
        Glyph::Calendar,
        &model.weekdays,
    );
    div()
        .flex()
        .gap_3()
        .when(!wide, |row| row.flex_col())
        .child(hours.when(wide, |card| card.flex_grow()))
        .child(weekdays)
}

fn top_tabs(selected: TopList, cx: &Context<Desktop>) -> gpui::Div {
    segmented(TopList::ALL.into_iter().map(|list| {
        segment(
            SharedString::from(format!("stats-top-{}", list as usize)),
            list.label(),
            selected == list,
        )
        .on_click(cx.listener(move |app, _, _, cx| {
            app.stats_top = list;
            cx.notify();
        }))
    }))
}

/// What a ranked row opens when clicked.
#[derive(Clone)]
enum Target {
    Track(String),
    Page(Page),
    None,
}

fn top_list(
    app: &mut Desktop,
    model: &StatsModel,
    wide: bool,
    window: &mut Window,
    cx: &mut Context<Desktop>,
) -> AnyElement {
    let list = app.stats_top;
    let rows: &[InsightsRanked] = match list {
        TopList::Tracks => &model.insights.top_songs,
        TopList::Artists => &model.insights.top_artists,
        TopList::Albums => &model.insights.top_albums,
    };
    if rows.is_empty() {
        return card().child(no_listening(120.0)).into_any_element();
    }
    let lead_plays = rows[0].plays.max(1);
    let mut entries = Vec::with_capacity(rows.len());
    for (position, (row, entry)) in rows.iter().zip(&model.top[list as usize]).enumerate() {
        let size = if position == 0 {
            Size::Card
        } else {
            Size::Thumb
        };
        let cover = entry
            .track
            .as_ref()
            .and_then(|track| app.artwork.sized(track, size, window, cx));
        entries.push(ranked_row(
            list,
            position,
            row,
            cover,
            row.plays as f32 / lead_plays as f32,
            entry.target.clone(),
            model.top_queue.clone(),
            cx,
        ));
    }
    let mut entries = entries.into_iter();
    let lead = entries.next();
    let rest: Vec<_> = entries.collect();
    let columns = if wide && rest.len() > 3 {
        let split = rest.len().div_ceil(2);
        let mut rest = rest;
        let right = rest.split_off(split);
        div()
            .flex()
            .gap_3()
            .child(
                div()
                    .flex_1()
                    .min_w_0()
                    .flex()
                    .flex_col()
                    .gap_1()
                    .children(rest),
            )
            .child(
                div()
                    .flex_1()
                    .min_w_0()
                    .flex()
                    .flex_col()
                    .gap_1()
                    .children(right),
            )
    } else {
        div().flex().flex_col().gap_1().children(rest)
    };
    div()
        .flex()
        .flex_col()
        .gap_3()
        .children(lead)
        .child(columns)
        .into_any_element()
}

#[allow(clippy::too_many_arguments)]
fn ranked_row(
    list: TopList,
    position: usize,
    row: &InsightsRanked,
    cover: Option<Arc<RenderImage>>,
    share: f32,
    target: Target,
    queue: Arc<[String]>,
    cx: &Context<Desktop>,
) -> AnyElement {
    let lead = position == 0;
    let edge = if lead { LEAD_COVER } else { TOP_COVER };
    let placeholder = match list {
        TopList::Tracks => Glyph::Music,
        TopList::Artists => Glyph::Artist,
        TopList::Albums => Glyph::Album,
    };
    let art = match list {
        TopList::Artists => portrait(cover, edge),
        _ => artwork(cover, edge, placeholder),
    };
    let clickable = !matches!(target, Target::None);
    let meter = div()
        .h(px(METER_HEIGHT))
        .w_full()
        .rounded_full()
        .bg(rgb(color::surface()))
        .child(
            div()
                .h_full()
                .w(gpui::relative(share.clamp(0.04, 1.0)))
                .rounded_full()
                .bg(rgb(color::accent())),
        );
    let (text, muted) = (color::TEXT, color::MUTED);
    let detail = row.detail.clone().filter(|detail| !detail.is_empty());
    div()
        .id(SharedString::from(format!("stats-top-row-{position}")))
        .flex()
        .items_center()
        .gap_4()
        .rounded_xl()
        .map(|item| {
            if lead {
                item.p_4().bg(rgb(color::selected()))
            } else {
                item.px_3().py_2()
            }
        })
        .when(clickable, |item| {
            item.cursor_pointer().map(|item| {
                if lead {
                    item.hover(|item| item.opacity(0.9))
                } else {
                    item.hover(|item| item.bg(rgb(color::hover())))
                }
            })
        })
        .child(
            div()
                .w(px(RANK_WIDTH))
                .flex_none()
                .flex()
                .justify_center()
                .text_size(px(if lead { SECTION_SIZE } else { 15.0 }))
                .font_weight(FontWeight::EXTRA_BOLD)
                .text_color(rgb(if lead {
                    color::accent_text()
                } else {
                    color::DIM
                }))
                .child((position + 1).to_string()),
        )
        .child(art)
        .child(
            div()
                .flex_1()
                .min_w_0()
                .flex()
                .flex_col()
                .gap_1()
                .child(
                    div()
                        .truncate()
                        .text_color(rgb(text))
                        .font_weight(if lead {
                            FontWeight::EXTRA_BOLD
                        } else {
                            FontWeight::SEMIBOLD
                        })
                        .when(lead, |name| name.text_size(px(SECTION_SIZE)))
                        .child(row.name.clone()),
                )
                .when_some(detail, |column, detail| {
                    column.child(
                        div()
                            .truncate()
                            .text_sm()
                            .text_color(rgb(muted))
                            .child(detail),
                    )
                })
                .child(div().pt_1().child(meter)),
        )
        .child(
            div()
                .flex_none()
                .flex()
                .flex_col()
                .items_end()
                .gap_0p5()
                .child(
                    div()
                        .text_sm()
                        .font_weight(FontWeight::BOLD)
                        .text_color(rgb(text))
                        .child(play_count(row.plays)),
                )
                .child(
                    div()
                        .text_xs()
                        .text_color(rgb(muted))
                        .child(duration_label(row.listened_ms)),
                ),
        )
        .map(|item| match target {
            Target::Track(filename) => item.on_click(cx.listener(move |app, _, window, cx| {
                app.play_top_tracks(&queue, &filename, window, cx);
            })),
            Target::Page(page) => item.on_click(
                cx.listener(move |app, _, window, cx| app.navigate(page.clone(), window, cx)),
            ),
            Target::None => item,
        })
        .into_any_element()
}

fn highlights(insights: &ListeningInsights, wide: bool) -> gpui::Div {
    let explored = percent(insights.discovered_in_library, insights.library_size);
    let favorites = percent(insights.favorite_plays, insights.plays);
    let starts = (insights.plays + insights.skips).max(1) as i64;
    let average = insights.listened_ms / starts;
    let per_day = insights.listened_ms / insights.active_days.max(1) as i64;
    let tiles = [
        (
            labels::STATS_LIBRARY_EXPLORED,
            format!("{explored}%"),
            labels::STATS_LIBRARY_EXPLORED_DETAIL
                .replace("{count}", &insights.discovered_in_library.to_string())
                .replace("{total}", &insights.library_size.to_string()),
            Some(explored),
        ),
        (
            labels::STATS_FAVORITE_SHARE,
            format!("{favorites}%"),
            labels::STATS_FAVORITE_SHARE_DETAIL
                .replace("{count}", &insights.favorite_plays.to_string()),
            Some(favorites),
        ),
        (
            labels::STATS_AVERAGE_LISTEN,
            duration_label(average),
            labels::STATS_AVERAGE_LISTEN_DETAIL.to_owned(),
            None,
        ),
        (
            labels::STATS_PER_DAY,
            duration_label(per_day),
            labels::STATS_PER_DAY_DETAIL.to_owned(),
            None,
        ),
    ];
    let tile = |(label, value, detail, meter): (&'static str, String, String, Option<usize>)| {
        div()
            .flex_1()
            .min_w_0()
            .p_5()
            .rounded_2xl()
            .bg(rgb(color::sidebar()))
            .flex()
            .flex_col()
            .gap_2()
            .child(
                div()
                    .text_sm()
                    .font_weight(FontWeight::SEMIBOLD)
                    .text_color(rgb(color::MUTED))
                    .child(label),
            )
            .child(
                div()
                    .text_size(px(HIGHLIGHT_FIGURE))
                    .line_height(gpui::relative(1.1))
                    .font_weight(FontWeight::EXTRA_BOLD)
                    .text_color(rgb(color::accent_text()))
                    .child(value),
            )
            .when_some(meter, |tile, share| {
                tile.child(
                    div()
                        .h(px(METER_HEIGHT))
                        .w_full()
                        .rounded_full()
                        .bg(rgb(color::surface()))
                        .child(
                            div()
                                .h_full()
                                .w(gpui::relative((share as f32 / 100.0).clamp(0.0, 1.0)))
                                .rounded_full()
                                .bg(rgb(color::accent())),
                        ),
                )
            })
            .child(div().text_xs().text_color(rgb(color::DIM)).child(detail))
    };
    let [a, b, c, d] = tiles;
    if wide {
        div()
            .flex()
            .gap_3()
            .child(tile(a))
            .child(tile(b))
            .child(tile(c))
            .child(tile(d))
    } else {
        div()
            .flex()
            .flex_col()
            .gap_3()
            .child(div().flex().gap_3().child(tile(a)).child(tile(b)))
            .child(div().flex().gap_3().child(tile(c)).child(tile(d)))
    }
}

fn percent(part: usize, whole: usize) -> usize {
    if whole == 0 {
        0
    } else {
        ((part as f64 / whole as f64) * 100.0).round() as usize
    }
}

fn play_count(count: usize) -> String {
    if count == 1 {
        labels::PLAY_COUNT_ONE.to_owned()
    } else {
        labels::PLAYS_COUNT.replace("{count}", &count.to_string())
    }
}

/// Compact listening time: seconds under a minute, minutes under an hour, then hours.
fn duration_label(millis: i64) -> String {
    let seconds = (millis.max(0) + 500) / 1000;
    if seconds < 60 {
        return labels::DURATION_SECONDS.replace("{seconds}", &seconds.to_string());
    }
    let minutes = (seconds + 30) / 60;
    if minutes < 60 {
        return labels::DURATION_MINUTES.replace("{minutes}", &minutes.to_string());
    }
    let (hours, minutes) = (minutes / 60, minutes % 60);
    if minutes == 0 {
        labels::DURATION_HOURS.replace("{hours}", &hours.to_string())
    } else {
        labels::DURATION_HOURS_MINUTES
            .replace("{hours}", &hours.to_string())
            .replace("{minutes}", &minutes.to_string())
    }
}
