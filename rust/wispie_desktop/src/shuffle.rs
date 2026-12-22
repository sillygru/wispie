use std::{cell::Cell, path::PathBuf, rc::Rc, sync::Arc, time::Duration};

use gpui::{AppContext, Context, Entity, Pixels, Task, Timer, Window};
use gpui_component::slider::SliderState;
use wispie_core::{Library, LibraryTrack, SmartShuffleSettings};

use crate::{Desktop, Page, Settings, Transition, labels, library::library_directory};

pub const DISCOVERY_DIVISIONS: u8 = 10;

pub struct Shuffle {
    pub settings: SmartShuffleSettings,
    pub discovery: Entity<SliderState>,
    pub discovery_width: Rc<Cell<Pixels>>,
    pub pending_save: Option<Task<()>>,
    pub starting: Option<Task<()>>,
    pub reordering: Option<Task<()>>,
}

impl Shuffle {
    pub fn new(settings: SmartShuffleSettings, cx: &mut Context<Desktop>) -> Self {
        let divisions = f64::from(DISCOVERY_DIVISIONS);
        Self {
            settings,
            discovery: cx.new(|_| {
                SliderState::new()
                    .min(0.0)
                    .max(f32::from(DISCOVERY_DIVISIONS))
                    .step(1.0)
                    .default_value((settings.discovery_level * divisions).round() as f32)
            }),
            discovery_width: Rc::default(),
            pending_save: None,
            starting: None,
            reordering: None,
        }
    }
}

impl Desktop {
    pub fn shuffle_visible(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        let catalog = self.catalog();
        let tracks: Vec<_> = self
            .visible
            .iter()
            .map(|hit| catalog.tracks[hit.index].clone())
            .collect();
        let external = self.page == Page::Folder;
        self.shuffle_tracks(tracks, external, window, cx);
    }

    /// Smart-shuffles a collection from anywhere, such as a card's button on Home.
    pub fn shuffle_tracks(
        &mut self,
        tracks: Vec<wispie_core::LibraryTrack>,
        external: bool,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        if tracks.is_empty() || self.shuffle.starting.is_some() {
            return;
        }
        self.focus.focus(window);
        let settings = self.shuffle.settings;
        let directory = self.saved_directory.clone();
        let catalog = self.saved.tracks.clone();
        let queue = self.playback.queue.clone();
        let current = self.playback.current;
        let order = cx.background_spawn(async move {
            let library = open_library(directory)?;
            let order = library.smart_queue(&tracks, &catalog, &queue, current, settings)?;
            Ok::<_, String>(
                order
                    .into_iter()
                    .map(|index| tracks[index].clone())
                    .collect(),
            )
        });
        self.shuffle.starting = Some(cx.spawn_in(window, async move |this, cx| {
            let result = order.await;
            let _ = this.update_in(cx, |this, window, cx| {
                this.shuffle.starting = None;
                match result {
                    Ok(queue) => this.start_smart_queue(queue, external, window, cx),
                    Err(error) => {
                        this.playback.error = Some(format!("{} {error}", labels::SHUFFLE_ERROR))
                    }
                }
                if this.shuffle.settings != settings {
                    this.reshuffle_upcoming(cx);
                }
                cx.notify();
            });
        }));
        cx.notify();
    }

    fn start_smart_queue(
        &mut self,
        queue: Arc<[LibraryTrack]>,
        external: bool,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        let previous = std::mem::replace(&mut self.playback.queue, queue);
        let previous_external = std::mem::replace(&mut self.playback.external_queue, external);
        let previous_origin = self.playback.queue_origin;
        self.playback.begin_queue("mix");
        let how = Transition {
            source: "shuffle",
            entry: "auto",
            exit: Some("replace"),
        };
        let started = (0..self.playback.queue.len())
            .any(|index| self.playback.start(index, how, Duration::ZERO));
        if started {
            self.shuffle.reordering = None;
            self.playback.smart_shuffle = true;
            self.queue_scroll
                .scroll_to_item(0, gpui::ScrollStrategy::Top);
            let playlist = self.page_playlist();
            self.remember_queue(playlist, cx);
            self.checkpoint(cx);
            self.sync_lyrics(true, cx);
        } else {
            self.playback.queue = previous;
            self.playback.external_queue = previous_external;
            self.playback.queue_origin = previous_origin;
        }
        self.tick(window, cx);
    }

    pub fn change_shuffle_discovery(&mut self, step: f32, cx: &mut Context<Self>) {
        let value = f64::from(step) / f64::from(DISCOVERY_DIVISIONS);
        if self.shuffle.settings.discovery_level == value {
            return;
        }
        self.shuffle.settings.discovery_level = value;
        self.shuffle.pending_save = Some(cx.spawn(async move |this, cx| {
            Timer::after(Duration::from_millis(220)).await;
            let _ = this.update(cx, |this, cx| this.commit_shuffle_settings(cx));
        }));
        cx.notify();
    }

    pub fn commit_shuffle_settings(&mut self, cx: &mut Context<Self>) {
        self.shuffle.pending_save = None;
        self.settings_error = Settings::save_smart_shuffle(self.shuffle.settings)
            .err()
            .map(|error| format!("{} {error}", labels::SETTINGS_ERROR));
        if self.shuffle.starting.is_none() {
            self.reshuffle_upcoming(cx);
        }
        cx.notify();
    }

    /// Smart-shuffles what is up next, whatever order it was queued in.
    pub fn shuffle_upcoming(&mut self, cx: &mut Context<Self>) {
        self.playback.smart_shuffle = true;
        self.reshuffle_upcoming(cx);
        cx.notify();
    }

    fn reshuffle_upcoming(&mut self, cx: &mut Context<Self>) {
        let Some(current) = self
            .playback
            .current
            .filter(|_| self.playback.smart_shuffle)
        else {
            return;
        };
        let start = current + 1;
        if self.playback.queue.len().saturating_sub(start) < 2 {
            return;
        }
        let directory = self.saved_directory.clone();
        let catalog = self.saved.tracks.clone();
        let queue = self.playback.queue.clone();
        let original = queue.clone();
        let settings = self.shuffle.settings;
        let order = cx.background_spawn(async move {
            open_library(directory)?.smart_queue(
                &queue[start..],
                &catalog,
                &queue,
                Some(current),
                settings,
            )
        });
        self.shuffle.reordering = Some(cx.spawn(async move |this, cx| {
            let result = order.await;
            let _ = this.update(cx, |this, cx| {
                this.shuffle.reordering = None;
                if !Arc::ptr_eq(&original, &this.playback.queue) {
                    return;
                }
                match result {
                    Ok(indices) => {
                        let prefix = this
                            .playback
                            .current
                            .map_or(start, |index| start.max(index + 1));
                        this.playback.queue = original[..prefix]
                            .iter()
                            .chain(
                                indices
                                    .into_iter()
                                    .map(|index| index + start)
                                    .filter(|&index| index >= prefix)
                                    .map(|index| &original[index]),
                            )
                            .cloned()
                            .collect();
                        this.remember_queue_edit(cx);
                        this.checkpoint(cx);
                    }
                    Err(error) => {
                        this.playback.error = Some(format!("{} {error}", labels::SHUFFLE_ERROR))
                    }
                }
                cx.notify();
            });
        }));
    }
}

pub(crate) fn open_library(directory: Option<PathBuf>) -> Result<Library, String> {
    Library::open_local(&directory.map_or_else(library_directory, Ok)?)
}
