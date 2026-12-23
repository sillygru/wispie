// Release builds are GUI apps, so Windows opens no console whose closing would kill the player.
#![cfg_attr(all(windows, not(debug_assertions)), windows_subsystem = "windows")]

mod app_icon;
mod artwork;
mod audio;
mod fades;
mod history;
mod http;
mod icons;
mod library;
mod lyrics;
mod lyrics_search;
mod merges;
mod secrets;
mod selection;
mod settings;
mod shuffle;
mod song_actions;
mod song_editor;
mod stats;
mod sync;
mod theme;
mod transitions;
mod view;

mod labels {
    include!(concat!(env!("OUT_DIR"), "/labels.rs"));
}

use std::{
    collections::{HashMap, HashSet},
    path::PathBuf,
    sync::Arc,
    time::{Duration, Instant},
};

use gpui::{
    App, AppContext, Application, Bounds, Context, Entity, FocusHandle, KeyBinding, Menu, MenuItem,
    PathPromptOptions, Render, ScrollHandle, ScrollStrategy, Subscription, Task, TitlebarOptions,
    UniformListScrollHandle, Window, WindowBounds, WindowOptions, actions, point, prelude::*, px,
    rgb, size,
};
use gpui_component::{
    Root, Theme, ThemeMode,
    input::{InputEvent, InputState},
    slider::{SliderEvent, SliderState, SliderValue},
};
use wispie_core::{
    InsightsRange, LIBRARY_DATA_FILE, Library, LibraryFilter, LibrarySearchHit, LibraryTrack,
    SearchFilter,
    playback_session::{RestoredQueue, queue_local_track, restore_local_queue, save_local_queue},
    prune_cover_thumbnails,
};

use crate::{
    artwork::Artwork,
    audio::Audio,
    history::History,
    library::{Catalog, MusicFolder, local_path},
    lyrics::{FindLyrics, LyricsLayout, LyricsLoaded, LyricsPane, LyricsTimed, SeekLyric},
    merges::Merges,
    selection::Selection,
    settings::{PlaylistPlace, Repeat, Settings, TrackSort},
    shuffle::Shuffle,
    stats::{ListenStart, Stats},
    sync::Sync,
    transitions::TransitionControls,
    view::SettingsTab,
};

/// Ranked rows per top list on the stats page.
const TOP_COUNT: usize = 10;

actions!(
    wispie,
    [
        TogglePlayback,
        FocusSearch,
        OpenFolder,
        OpenSettings,
        Refresh,
        CloseLyrics,
        NextTrack,
        PreviousTrack,
        CycleRepeat,
        SelectAll,
        Quit
    ]
);

#[derive(Clone, PartialEq, Eq, Default)]
enum Page {
    #[default]
    Home,
    /// Every song in the library.
    Library,
    Albums,
    Artists,
    /// An album by its catalog key.
    Album(String),
    /// An artist by its catalog key.
    Artist(String),
    Favorites,
    Settings,
    /// Listening history summarised by the core.
    Stats,
    /// Every listen, newest first.
    History,
    /// Songs grouped as versions of one another, and suggestions for more.
    Merged,
    Playlist(String),
    MusicFolder(PathBuf),
    Folder,
}

/// What fills the lower half of the now-playing sidebar.
#[derive(Clone, Copy, PartialEq, Eq, Default)]
enum PanelTab {
    #[default]
    Lyrics,
    Queue,
}

/// Where each part of the now-playing card is between the lyrics layout (0) and the
/// up-next layout (1). The pill trails the cover slightly so the switch reads as the
/// card leading and the control following.
#[derive(Clone, Copy, PartialEq)]
struct PanelMorph {
    cover: f32,
    pill: f32,
}

impl PanelMorph {
    fn at(value: f32) -> Self {
        Self {
            cover: value,
            pill: value,
        }
    }

    /// `t` is linear time through the morph.
    fn toward(from: Self, target: f32, t: f32) -> Self {
        use theme::motion::emphasized;
        let window = |start: f32, end: f32| ((t - start) / (end - start)).clamp(0.0, 1.0);
        let step = |from: f32, eased: f32| from + (target - from) * eased;
        Self {
            cover: step(from.cover, emphasized(t)),
            pill: step(from.pill, emphasized(window(0.04, 0.82))),
        }
    }
}

enum FolderChange {
    Add(PathBuf),
    Remove(PathBuf),
}

/// Why playback moved to a track: the play source, how the new listen began
/// and how the one before it ended. Strings are the `playevent` values.
#[derive(Clone, Copy)]
struct Transition {
    source: &'static str,
    entry: &'static str,
    exit: Option<&'static str>,
}

impl Transition {
    const fn manual(entry: &'static str, exit: Option<&'static str>) -> Self {
        Self {
            source: "manual",
            entry,
            exit,
        }
    }
}

#[derive(Default)]
struct Playback {
    audio: Audio,
    queue: Arc<[LibraryTrack]>,
    /// Surface the live queue was started from.
    queue_origin: Option<&'static str>,
    /// Tracks added from elsewhere (play next, a click that keeps the queue),
    /// with where they came from, until they play.
    track_origins: HashMap<String, &'static str>,
    /// The current track came back from the last session and has not played.
    restored: bool,
    resume_position: Duration,
    current: Option<usize>,
    error: Option<String>,
    stats: Option<Stats>,
    external_queue: bool,
    smart_shuffle: bool,
    scrub_changed: Option<bool>,
    repeat: Repeat,
    /// Length of the ease in when playback picks up part way through a track.
    resume_fade: Duration,
    /// When the silence after a finished track is over.
    gap_until: Option<Instant>,
}

impl Playback {
    fn current(&self) -> Option<&LibraryTrack> {
        self.current.and_then(|index| self.queue.get(index))
    }

    fn restore(&mut self, saved: RestoredQueue) {
        self.restored = true;
        self.queue = saved.tracks.into();
        self.smart_shuffle = saved.smart_shuffle;
        self.current = Some(saved.index);
        self.audio.duration = self.saved_duration();
        self.resume_position = self
            .audio
            .duration
            .map_or(saved.position, |duration| saved.position.min(duration));
    }

    fn position(&self) -> Duration {
        if self.audio.player.is_some() {
            self.audio.position()
        } else {
            self.resume_position
        }
    }

    /// Starts a new queue from `origin`, forgetting per-track origins.
    fn begin_queue(&mut self, origin: &'static str) {
        self.queue_origin = Some(origin);
        self.track_origins.clear();
        self.restored = false;
    }

    fn start(&mut self, index: usize, how: Transition, position: Duration) -> bool {
        let ended_at = self.audio.player.is_some().then(|| self.position());
        let Some(track) = self.queue.get(index) else {
            return false;
        };
        let switched_at = Instant::now();
        match self.audio.play(track, position, self.resume_fade) {
            Ok(seek_failed) => {
                let restoring = std::mem::take(&mut self.restored) && self.current == Some(index);
                let origin = self
                    .track_origins
                    .remove(&track.filename)
                    .or(self.queue_origin);
                if let Some(stats) = &mut self.stats {
                    stats.finish(switched_at, how.exit, ended_at);
                    if !self.external_queue {
                        stats.start(
                            &track.filename,
                            self.audio.duration,
                            ListenStart {
                                source: how.source,
                                origin,
                                entry: if restoring { "restore" } else { how.entry },
                                position,
                            },
                        );
                    }
                }
                self.current = Some(index);
                self.error = seek_failed.then(|| labels::SEEK_ERROR.to_owned());
                self.resume_position = Duration::ZERO;
                self.scrub_changed = None;
                self.gap_until = None;
                true
            }
            Err(error) => {
                self.error = Some(format!("{} {error}", labels::PLAYBACK_ERROR));
                false
            }
        }
    }

    /// The tracks to try once the current one has played out, in order.
    fn following(&self) -> Vec<usize> {
        let Some(current) = self.current else {
            return Vec::new();
        };
        match self.repeat {
            Repeat::Off => (current + 1..self.queue.len()).collect(),
            Repeat::All => (current + 1..self.queue.len()).chain(0..=current).collect(),
            Repeat::One => vec![current],
        }
    }

    /// Where a press of next leads; repeating one track does not hold it there.
    fn next_index(&self) -> Option<usize> {
        let next = self.current? + 1;
        if next < self.queue.len() {
            Some(next)
        } else {
            (self.repeat == Repeat::All).then_some(0)
        }
    }

    fn advance(&mut self) {
        let how = Transition {
            source: if self.smart_shuffle {
                "shuffle"
            } else {
                "linear"
            },
            entry: if self.repeat == Repeat::One {
                "repeat"
            } else {
                "auto"
            },
            exit: Some("complete"),
        };
        if self
            .following()
            .into_iter()
            .any(|index| self.start(index, how, Duration::ZERO))
        {
            return;
        }
        self.finish_listen();
        self.unload();
    }

    /// Records that the current track was heard to its end.
    fn finish_listen(&mut self) {
        if let Some(stats) = &mut self.stats {
            stats.finish(Instant::now(), Some("complete"), None);
        }
    }

    fn unload(&mut self) {
        self.audio.unload();
        self.gap_until = None;
        self.scrub_changed = None;
    }

    /// Ends playback after the current track, ready to carry on from the next one.
    fn park(&mut self) {
        self.finish_listen();
        self.unload();
        self.resume_position = Duration::ZERO;
        if let Some(next) = self.next_index() {
            self.current = Some(next);
            self.audio.duration = self.saved_duration();
        }
    }

    /// The current track's length from the library, before its file is opened.
    fn saved_duration(&self) -> Option<Duration> {
        let ms = self.current()?.duration_ms?;
        u64::try_from(ms).ok().map(Duration::from_millis)
    }

    fn playing(&self) -> bool {
        self.audio.playing()
    }
}

struct Desktop {
    focus: FocusHandle,
    search: Entity<InputState>,
    seek: Entity<SliderState>,
    volume: Entity<SliderState>,
    _subscriptions: Vec<Subscription>,
    saved: Catalog,
    folder: Option<(PathBuf, Catalog)>,
    saved_directory: Option<PathBuf>,
    loading_library: bool,
    loading_folder: bool,
    library_error: Option<String>,
    folder_error: Option<String>,
    settings_error: Option<String>,
    pending_volume: Option<f32>,
    pending_window: Option<(bool, f64, f64)>,
    page: Page,
    /// Pages left by navigating, for the top bar's back button.
    history: Vec<Page>,
    home_scroll: ScrollHandle,
    grid_scroll: UniformListScrollHandle,
    /// Bumped on every navigation so the new page plays its entrance.
    page_epoch: usize,
    /// The cover card under the pointer, so its play button can animate in.
    hovered_card: Option<gpui::ElementId>,
    /// The card the pointer last left, with an epoch that replays its fade out.
    card_leaving: Option<(gpui::ElementId, usize)>,
    card_hover_epoch: usize,
    /// Presses of previous and next, so each one replays its nudge.
    skip_pulse: [usize; 2],
    /// The track whose heart was last pressed, and how many presses so far, to replay its pop.
    favorite_pop: Option<(String, usize)>,
    /// The popover menu on screen, if any.
    menu: Option<view::OpenMenu>,
    menu_epoch: usize,
    expanded_folders: HashSet<PathBuf>,
    sidebar_scroll: ScrollHandle,
    visible: Vec<LibrarySearchHit>,
    search_scope: Vec<usize>,
    search_members: Arc<[bool]>,
    search_filter: SearchFilter,
    search_task: Option<Task<()>>,
    sort_task: Option<Task<()>>,
    scroll: UniformListScrollHandle,
    past_queue_scroll: UniformListScrollHandle,
    listens_scroll: UniformListScrollHandle,
    merges_scroll: UniformListScrollHandle,
    merges: Merges,
    selection: Selection,
    library_filter: LibraryFilter,
    playback: Playback,
    shuffle: Shuffle,
    transitions: TransitionControls,
    history_log: History,
    artwork: Artwork,
    theme: theme::Theme,
    lyrics: Entity<LyricsPane>,
    lyrics_frame_pending: bool,
    /// Sleeps until the lyrics next change, so a plain line costs no frames while it is sung.
    lyrics_wake: Option<Task<()>>,
    /// Saves of picked lyrics and their timing, one after another.
    lyrics_write: Option<Task<()>>,
    lyrics_open: bool,
    panel_tab: PanelTab,
    simulate_word_lyrics: bool,
    /// Where the panel card was when the last tab switch started, and when it started.
    panel_morph: Option<(PanelMorph, Instant)>,
    sidebar_hidden: HashSet<String>,
    home_hidden: HashSet<String>,
    sidebar_folders: bool,
    track_sort: TrackSort,
    panel_override: Option<bool>,
    queue_scroll: UniformListScrollHandle,
    settings_scroll: ScrollHandle,
    settings_tab: SettingsTab,
    sync: Sync,
    sync_form: view::SyncForm,
    stats_scroll: ScrollHandle,
    stats_range: InsightsRange,
    stats_top: view::TopList,
    /// Drawn as its own cached view so per-frame redraws elsewhere skip the whole page.
    stats_view: Option<Entity<view::StatsView>>,
    /// The summary on screen and the range it covers; it stays up while another range loads.
    insights: Option<(InsightsRange, Result<Arc<view::StatsModel>, String>)>,
    /// Ranges already summarised since the page opened, so switching back is instant.
    insights_cache: [Option<Arc<view::StatsModel>>; InsightsRange::ALL.len()],
    insights_task: Option<Task<()>>,
    insights_prefetch: Option<Task<()>>,
    insights_generation: u64,
    playlists_refresh: Option<Task<()>>,
    restore_pending: bool,
    seek_needs_sync: bool,
    checkpoint_at: Option<Instant>,
    checkpoint_write: Option<Task<()>>,
    audible_volume: f32,
}

impl Desktop {
    fn new(window: &mut Window, cx: &mut Context<Self>, settings: &Settings) -> Self {
        let focus = cx.focus_handle();
        focus.focus(window);
        let search = cx.new(|cx| InputState::new(window, cx).placeholder(labels::SEARCH));
        let seek = cx.new(|_| SliderState::new().min(0.0).max(1.0).step(0.001));
        let mut playback = Playback::default();
        match Stats::new(settings, window.is_window_active()) {
            Ok(stats) => playback.stats = Some(stats),
            Err(error) => eprintln!("{} {error}", labels::STATS_ERROR),
        }
        if let Some(volume) = settings.volume() {
            playback.audio.set_volume(volume);
        }
        let audible_volume = if playback.audio.volume > 0.0 {
            playback.audio.volume
        } else {
            Audio::default().volume
        };
        let volume = cx.new(|_| {
            SliderState::new()
                .min(0.0)
                .max(1.0)
                .step(0.01)
                .default_value(playback.audio.volume)
        });

        let simulate_word_lyrics = settings.simulate_word_lyrics();
        let lyrics = cx.new(|_| LyricsPane::new(simulate_word_lyrics));
        let shuffle = Shuffle::new(settings.smart_shuffle(), cx);
        let transitions = TransitionControls::new(settings.transitions(), cx);
        transitions.apply(&mut playback);
        playback.repeat = settings.repeat();
        let mut subscriptions = vec![
            cx.subscribe(&search, |this, _, event, cx| {
                if matches!(event, InputEvent::Change) {
                    this.search_changed(cx);
                }
            }),
            cx.subscribe(&seek, |this, _, _, cx| {
                if let Some(changed) = &mut this.playback.scrub_changed {
                    *changed = true;
                    cx.notify();
                }
            }),
            cx.subscribe(&volume, |this, _, event, cx| {
                if let SliderEvent::Change(SliderValue::Single(value)) = event {
                    this.set_volume(*value, cx);
                    cx.notify();
                }
            }),
            cx.subscribe_in(
                &shuffle.discovery,
                window,
                |this, slider, event, window, cx| {
                    if let SliderEvent::Change(SliderValue::Single(step)) = event {
                        // GPUI rounds the value but leaves the thumb at the raw pointer position.
                        slider.update(cx, |slider, cx| slider.set_value(*step, window, cx));
                        this.change_shuffle_discovery(*step, cx);
                    }
                },
            ),
            cx.subscribe_in(&lyrics, window, |this, _, event: &SeekLyric, window, cx| {
                this.seek_to(event.0, window, cx);
            }),
            // The controls around the lyrics depend on whether there are any, and timed ones.
            cx.subscribe(&lyrics, |_, _, _: &LyricsLoaded, cx| cx.notify()),
            cx.subscribe_in(&lyrics, window, |this, _, _: &FindLyrics, window, cx| {
                this.find_playing_lyrics(window, cx);
            }),
            cx.subscribe_in(
                &lyrics,
                window,
                |this, _, event: &LyricsTimed, window, cx| {
                    this.save_lyrics_offset(event, cx);
                    this.sync_lyrics(true, cx);
                    this.queue_lyrics_frame(window, cx);
                },
            ),
            cx.observe_window_bounds(window, |this, window, _| {
                let size = window.window_bounds().get_bounds().size;
                let maximized = window.is_maximized() || window.is_fullscreen();
                this.pending_window = Some((maximized, size.width.into(), size.height.into()));
            }),
            cx.observe_window_activation(window, |this, window, cx| {
                let active = window.is_window_active();
                if let Some(stats) = &mut this.playback.stats {
                    stats.set_foreground(active);
                }
                if active {
                    this.refresh_playlists(cx);
                    this.sync_on_focus(cx);
                }
                if !active && this.playback.scrub_changed.take().is_some() {
                    this.sync_seek(window, cx);
                    cx.notify();
                }
            }),
            cx.on_app_quit(|this, cx| {
                this.playback.stats.take();
                let write = this.finish_checkpoint(cx);
                let lyrics = this.lyrics_write.take();
                async move {
                    if let Some(lyrics) = lyrics {
                        lyrics.await;
                    }
                    if let Some(write) = write {
                        write.await;
                    }
                }
            }),
            cx.on_release(|this, cx| {
                if let Some(write) = this.finish_checkpoint(cx) {
                    cx.background_executor().block(write);
                }
                if let Some(write) = this.lyrics_write.take() {
                    cx.background_executor().block(write);
                }
                if let Some(directory) = &this.saved_directory {
                    this.history_log.flush(directory);
                }
                if this.transitions.pending_save.is_some()
                    && let Err(error) = Settings::save_transitions(this.transitions.values)
                {
                    eprintln!("{} {error}", labels::SETTINGS_ERROR);
                }
                if (this.pending_volume.is_some() || this.pending_window.is_some())
                    && let Err(error) =
                        Settings::save_controls(this.pending_volume, this.pending_window)
                {
                    eprintln!("{} {error}", labels::SETTINGS_ERROR);
                }
                if this.shuffle.pending_save.is_some()
                    && let Err(error) = Settings::save_smart_shuffle(this.shuffle.settings)
                {
                    eprintln!("{} {error}", labels::SETTINGS_ERROR);
                }
            }),
        ];
        subscriptions.extend(transitions.subscribe(window, cx));

        let mut desktop = Self {
            focus,
            search,
            seek,
            volume,
            _subscriptions: subscriptions,
            saved: Catalog::default(),
            folder: None,
            saved_directory: None,
            loading_library: false,
            loading_folder: false,
            library_error: None,
            folder_error: None,
            settings_error: None,
            pending_volume: None,
            pending_window: None,
            page: Page::Home,
            history: Vec::new(),
            home_scroll: ScrollHandle::new(),
            grid_scroll: UniformListScrollHandle::new(),
            page_epoch: 0,
            hovered_card: None,
            card_leaving: None,
            card_hover_epoch: 0,
            skip_pulse: [0; 2],
            favorite_pop: None,
            menu: None,
            menu_epoch: 0,
            expanded_folders: HashSet::new(),
            sidebar_scroll: ScrollHandle::new(),
            visible: Vec::new(),
            search_scope: Vec::new(),
            search_members: Arc::default(),
            search_filter: SearchFilter::default(),
            search_task: None,
            sort_task: None,
            scroll: UniformListScrollHandle::new(),
            past_queue_scroll: UniformListScrollHandle::new(),
            listens_scroll: UniformListScrollHandle::new(),
            merges_scroll: UniformListScrollHandle::new(),
            merges: Merges::default(),
            selection: Selection::default(),
            library_filter: settings.library_filter(),
            playback,
            shuffle,
            transitions,
            history_log: History::new(settings),
            artwork: Artwork::default(),
            theme: theme::Theme::default(),
            lyrics,
            lyrics_frame_pending: false,
            lyrics_wake: None,
            lyrics_write: None,
            lyrics_open: false,
            panel_tab: PanelTab::default(),
            simulate_word_lyrics,
            panel_morph: None,
            sidebar_hidden: settings.hidden_playlists(PlaylistPlace::Sidebar),
            home_hidden: settings.hidden_playlists(PlaylistPlace::Home),
            sidebar_folders: settings.sidebar_music_folders(),
            track_sort: settings.track_sort(),
            panel_override: None,
            queue_scroll: UniformListScrollHandle::new(),
            settings_scroll: ScrollHandle::new(),
            settings_tab: SettingsTab::default(),
            sync: Sync::new(settings, window, cx),
            sync_form: view::SyncForm::new(settings, window, cx),
            stats_scroll: ScrollHandle::new(),
            stats_range: InsightsRange::default(),
            stats_top: view::TopList::default(),
            stats_view: None,
            insights: None,
            insights_cache: Default::default(),
            insights_task: None,
            insights_prefetch: None,
            insights_generation: 0,
            playlists_refresh: None,
            restore_pending: true,
            seek_needs_sync: false,
            checkpoint_at: None,
            checkpoint_write: None,
            audible_volume,
        };
        desktop.refresh(cx);
        desktop.start_sync(cx);
        if let Some(cache) = artwork::cache_directory() {
            cx.background_spawn(async move { prune_cover_thumbnails(&cache) })
                .detach();
        }
        cx.spawn_in(window, async move |this, cx| {
            let mut wait = transitions::TICK;
            loop {
                gpui::Timer::after(wait).await;
                let update = this.update_in(cx, |this, window, cx| {
                    this.tick(window, cx);
                    this.wake_lyrics(window, cx);
                    this.next_tick()
                });
                match update {
                    Ok(next) => wait = next,
                    Err(_) => break,
                }
            }
        })
        .detach();
        desktop
    }

    fn refresh(&mut self, cx: &mut Context<Self>) {
        if !self.loading_folder {
            self.load_library(None, cx);
        }
    }

    fn load_library(&mut self, change: Option<FolderChange>, cx: &mut Context<Self>) {
        if self.loading_library {
            return;
        }
        self.loading_library = true;
        self.library_error = None;
        cx.notify();
        let directory = self.saved_directory.clone();
        let restore_pending = self.restore_pending;
        let load = cx.background_spawn(async move {
            if let Some(change) = &change {
                match change {
                    FolderChange::Add(path) => Settings::add_music_folder(path),
                    FolderChange::Remove(path) => Settings::remove_music_folder(path),
                }
                .map_err(|error| format!("{} {error}", labels::SETTINGS_ERROR))?;
            }
            let (settings, settings_error) = match Settings::load() {
                Ok(settings) => (settings, None),
                Err(error) => (
                    Settings::default(),
                    Some(format!("{} {error}", labels::SETTINGS_ERROR)),
                ),
            };
            let directory = directory.map_or_else(library::library_directory, Ok)?;
            let catalog = Catalog::open(&directory, &settings)?;
            let restore = if restore_pending {
                restore_local_queue(&directory, &catalog.tracks, |path| {
                    local_path(path).is_some_and(|path| path.is_file())
                })
            } else {
                Ok(None)
            };
            let filter = settings.library_filter();
            Ok::<_, String>((directory, catalog, change, filter, settings_error, restore))
        });
        cx.spawn(async move |this, cx| {
            let result = load.await;
            let _ = this.update(cx, |this, cx| {
                this.loading_library = false;
                match result {
                    Ok((directory, catalog, change, filter, settings_error, restore)) => {
                        this.library_filter = filter;
                        this.restore_pending = false;
                        this.artwork.invalidate = true;
                        this.lyrics.update(cx, |lyrics, cx| lyrics.invalidate(cx));
                        if this.playback.current.is_none() {
                            match restore {
                                Ok(Some(saved)) => {
                                    this.history_log.current = saved.snapshot_id.clone();
                                    this.playback.restore(saved);
                                    this.seek_needs_sync = true;
                                }
                                Ok(None) => {}
                                Err(error) => {
                                    this.playback.error =
                                        Some(format!("{} {error}", labels::QUEUE_RESTORE_ERROR));
                                }
                            }
                        }
                        this.saved_directory = Some(directory);
                        this.saved = catalog;
                        this.settings_error = settings_error;
                        this.expanded_folders
                            .retain(|path| this.saved.folders.contains_key(path));
                        if let Some(FolderChange::Add(path)) = change {
                            this.expanded_folders.insert(path.clone());
                            if this.page != Page::Settings {
                                this.page = Page::MusicFolder(path);
                            }
                        }
                        let missing = |app: &Self, page: &Page| match page {
                            Page::MusicFolder(path) => !app.saved.folders.contains_key(path),
                            Page::Playlist(id) => {
                                !app.saved.playlists.iter().any(|list| &list.id == id)
                            }
                            Page::Album(key) => app.saved.album(key).is_none(),
                            Page::Artist(key) => app.saved.artist(key).is_none(),
                            _ => false,
                        };
                        if missing(this, &this.page) {
                            this.page = Page::Home;
                        }
                        if this.page == Page::Stats {
                            this.load_insights(cx);
                        }
                        if this.page == Page::Merged {
                            this.load_merges(cx);
                        }
                        let history = std::mem::take(&mut this.history);
                        this.history = history
                            .into_iter()
                            .filter(|page| !missing(this, page))
                            .collect();
                    }
                    Err(error) => {
                        this.library_error = Some(format!("{} {error}", labels::LIBRARY_ERROR));
                    }
                }
                this.update_visible(cx);
                // Mixes are drawn from the library just loaded.
                this.refresh_playlists(cx);
            });
        })
        .detach();
    }

    fn remove_folder(&mut self, path: PathBuf, cx: &mut Context<Self>) {
        if !self.loading_folder && self.saved.folders.contains_key(&path) {
            self.load_library(Some(FolderChange::Remove(path)), cx);
        }
    }

    fn open_folder(&mut self, cx: &mut Context<Self>) {
        if self.loading_folder || self.loading_library {
            return;
        }
        self.loading_folder = true;
        let selection = cx.prompt_for_paths(PathPromptOptions {
            files: false,
            directories: true,
            multiple: false,
            prompt: Some(labels::OPEN_FOLDER.into()),
        });
        cx.spawn(async move |this, cx| {
            let selected = selection
                .await
                .map_err(|error| error.to_string())
                .and_then(|result| {
                    result
                        .map(|paths| paths.and_then(|paths| paths.into_iter().next()))
                        .map_err(|error| error.to_string())
                });
            let _ = this.update(cx, |this, cx| {
                this.loading_folder = false;
                match selected {
                    Ok(Some(path)) => this.load_library(Some(FolderChange::Add(path)), cx),
                    Ok(None) => {}
                    Err(error) => this.report_folder_error(error, cx),
                }
            });
        })
        .detach();
    }

    fn scan_folder(&mut self, path: PathBuf, cx: &mut Context<Self>) {
        self.loading_folder = true;
        self.folder_error = None;
        self.page = Page::Folder;
        self.update_visible(cx);
        let load = cx
            .background_spawn(async move { Catalog::folder(&path).map(|catalog| (path, catalog)) });
        cx.spawn(async move |this, cx| {
            let result = load.await;
            let _ = this.update(cx, |this, cx| {
                this.loading_folder = false;
                match result {
                    Ok(folder) => this.folder = Some(folder),
                    Err(error) => this.report_folder_error(error, cx),
                }
                this.update_visible(cx);
            });
        })
        .detach();
    }

    fn report_folder_error(&mut self, error: String, cx: &mut Context<Self>) {
        self.page = Page::Folder;
        self.folder_error = Some(format!("{} {error}", labels::FOLDER_ERROR));
        self.update_visible(cx);
    }

    fn catalog(&self) -> &Catalog {
        if self.page == Page::Folder
            && let Some((_, catalog)) = &self.folder
        {
            return catalog;
        }
        &self.saved
    }

    fn music_folder(&self) -> Option<&MusicFolder> {
        let Page::MusicFolder(path) = &self.page else {
            return None;
        };
        self.saved.folders.get(path)
    }

    fn update_visible(&mut self, cx: &mut Context<Self>) {
        let catalog = self.catalog();
        self.search_scope = match &self.page {
            Page::Library => catalog.all_tracks.clone(),
            Page::Home
            | Page::Albums
            | Page::Artists
            | Page::Settings
            | Page::Stats
            | Page::History
            | Page::Merged => Vec::new(),
            Page::Album(key) => catalog
                .album(key)
                .map(|album| album.tracks.clone())
                .unwrap_or_default(),
            Page::Artist(key) => catalog
                .artist(key)
                .map(|artist| artist.tracks.clone())
                .unwrap_or_default(),
            Page::Folder if self.folder.is_none() => Vec::new(),
            Page::Folder => catalog
                .all_tracks
                .iter()
                .copied()
                .filter(|&index| !self.saved.hidden.contains(&catalog.tracks[index].filename))
                .collect(),
            Page::MusicFolder(_) => self
                .music_folder()
                .map(|folder| folder.tracks.clone())
                .unwrap_or_default(),
            Page::Favorites => catalog
                .all_tracks
                .iter()
                .copied()
                .filter(|&index| catalog.is_favorite(index))
                .collect(),
            Page::Playlist(id) => catalog
                .playlists
                .iter()
                .find(|playlist| &playlist.id == id)
                .map(|playlist| playlist.tracks.clone())
                .unwrap_or_default(),
        };
        let mut members = vec![false; self.catalog().tracks.len()];
        for &index in &self.search_scope {
            members[index] = true;
        }
        self.search_members = members.into();
        self.prune_selection();
        self.visible.clear();
        self.sort_task = None;
        if self.page_sorts() && self.search_scope.len() > 1 {
            self.sort_scope(cx);
        } else {
            self.search_visible(cx);
        }
    }

    /// Playlists and albums keep their own order; every other song list follows the sort.
    fn page_sorts(&self) -> bool {
        !matches!(self.page, Page::Playlist(_) | Page::Album(_))
    }

    fn sort_scope(&mut self, cx: &mut Context<Self>) {
        let scope = self.search_scope.clone();
        let catalog = self.catalog();
        let tracks: Vec<LibraryTrack> = scope
            .iter()
            .map(|&index| catalog.tracks[index].clone())
            .collect();
        let directory = self.saved_directory.clone();
        let familiarity = 1.0 - self.shuffle.settings.discovery_level;
        let (order, reverse) = self.track_sort.core_order();
        let sorted = cx.background_spawn(async move {
            shuffle::open_library(directory)?.sort_tracks(&tracks, order, familiarity)
        });
        self.search_task = None;
        self.sort_task = Some(cx.spawn(async move |this, cx| {
            let result = sorted.await;
            let _ = this.update(cx, |this, cx| {
                this.sort_task = None;
                match result {
                    Ok(mut positions) => {
                        if reverse {
                            positions.reverse();
                        }
                        this.search_scope = positions.into_iter().map(|at| scope[at]).collect();
                    }
                    Err(error) => eprintln!("{} {error}", labels::SORT_ERROR),
                }
                this.search_visible(cx);
            });
        }));
        cx.notify();
    }

    fn search_visible(&mut self, cx: &mut Context<Self>) {
        self.search_task = None;
        let query = self.search.read(cx).value();
        if query.trim().is_empty() || self.search_scope.is_empty() {
            self.visible.clear();
            self.visible.extend(
                self.search_scope
                    .iter()
                    .copied()
                    .map(LibrarySearchHit::from),
            );
            self.scroll.scroll_to_item(0, ScrollStrategy::Top);
            cx.notify();
            return;
        }

        let search = self.catalog().search.clone();
        let members = self.search_members.clone();
        let filter = self.search_filter;
        let results = cx
            .background_spawn(async move { search.search(&query, filter, |index| members[index]) });
        self.search_task = Some(cx.spawn(async move |entity, cx| {
            let results = results.await;
            let _ = entity.update(cx, |this, cx| {
                this.visible = results;
                this.search_task = None;
                this.scroll.scroll_to_item(0, ScrollStrategy::Top);
                cx.notify();
            });
        }));
        cx.notify();
    }

    /// Typing on Home searches songs; the grids filter themselves while they render.
    fn search_changed(&mut self, cx: &mut Context<Self>) {
        if self.page == Page::Home && !self.search.read(cx).value().trim().is_empty() {
            self.history.push(Page::Home);
            self.page = Page::Library;
            self.page_epoch = self.page_epoch.wrapping_add(1);
            self.update_visible(cx);
            return;
        }
        if matches!(self.page, Page::Albums | Page::Artists) {
            self.grid_scroll.scroll_to_item(0, ScrollStrategy::Top);
            cx.notify();
            return;
        }
        self.search_visible(cx);
    }

    fn back(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if let Some(page) = self.history.pop() {
            self.show_page(page, window, cx);
        }
    }

    fn navigate(&mut self, page: Page, window: &mut Window, cx: &mut Context<Self>) {
        if page != self.page {
            let left = std::mem::replace(&mut self.page, page.clone());
            self.history.push(left);
            // Long enough to retrace a browse, short enough to never matter for memory.
            if self.history.len() > 64 {
                self.history.remove(0);
            }
        }
        self.show_page(page, window, cx);
    }

    fn show_page(&mut self, page: Page, window: &mut Window, cx: &mut Context<Self>) {
        if let Page::MusicFolder(path) = &page
            && self
                .saved
                .folders
                .get(path)
                .is_some_and(|folder| !folder.children.is_empty())
        {
            self.expanded_folders.insert(path.clone());
        }
        if page == Page::History {
            self.listens_scroll.scroll_to_item(0, ScrollStrategy::Top);
            self.load_listens(cx);
        }
        if page == Page::Merged {
            self.merges_scroll.scroll_to_item(0, ScrollStrategy::Top);
            self.load_merges(cx);
        }
        if page == Page::Stats {
            self.stats_scroll.set_offset(point(px(0.0), px(0.0)));
            self.load_insights(cx);
        }
        self.selection = Selection::default();
        self.page = page;
        self.page_epoch = self.page_epoch.wrapping_add(1);
        self.home_scroll.set_offset(point(px(0.0), px(0.0)));
        self.grid_scroll.scroll_to_item(0, ScrollStrategy::Top);
        if self.lyrics_open {
            self.lyrics_open = false;
            self.show_lyrics(window, cx);
        }
        self.search
            .update(cx, |search, cx| search.set_value("", window, cx));
        self.update_visible(cx);
    }

    fn set_stats_range(&mut self, range: InsightsRange, cx: &mut Context<Self>) {
        if range == self.stats_range {
            return;
        }
        self.stats_range = range;
        if let Some(model) = self.insights_cache[range as usize].clone() {
            self.insights = Some((range, Ok(model)));
            self.insights_task = None;
            cx.notify();
        } else {
            self.request_insights(range, cx);
        }
    }

    /// Forgets every summarised range and reads the play log again for the one on screen.
    fn load_insights(&mut self, cx: &mut Context<Self>) {
        self.insights_generation = self.insights_generation.wrapping_add(1);
        self.insights_cache = Default::default();
        self.insights_prefetch = None;
        self.request_insights(self.stats_range, cx);
    }

    /// Summarises one range off the main thread; a newer request drops the older one.
    fn request_insights(&mut self, range: InsightsRange, cx: &mut Context<Self>) {
        let Some(directory) = self.saved_directory.clone() else {
            return;
        };
        let tracks = self.saved.tracks.clone();
        let favorites = self.saved.favorites.clone();
        let generation = self.insights_generation;
        let load = cx.background_spawn(async move {
            Library::open_local(&directory)?
                .listening_insights(&tracks, &favorites, range, TOP_COUNT)
        });
        self.insights_task = Some(cx.spawn(async move |this, cx| {
            let result = load.await;
            let _ = this.update(cx, |this, cx| {
                this.insights_task = None;
                if generation != this.insights_generation {
                    return;
                }
                let result = result
                    .map(|insights| {
                        let model = Arc::new(view::StatsModel::new(this, insights));
                        this.insights_cache[range as usize] = Some(model.clone());
                        model
                    })
                    .map_err(|error| format!("{} {error}", labels::INSIGHTS_ERROR));
                if this.stats_range == range {
                    this.insights = Some((range, result));
                }
                this.prefetch_insights(cx);
                cx.notify();
            });
        }));
        cx.notify();
    }

    /// Summarises the ranges not yet seen in one background pass, so the range tabs never wait.
    fn prefetch_insights(&mut self, cx: &mut Context<Self>) {
        if self.insights_prefetch.is_some() {
            return;
        }
        let missing: Vec<InsightsRange> = InsightsRange::ALL
            .into_iter()
            .filter(|range| self.insights_cache[*range as usize].is_none())
            .collect();
        let Some(directory) = self.saved_directory.clone() else {
            return;
        };
        if missing.is_empty() {
            return;
        }
        let tracks = self.saved.tracks.clone();
        let favorites = self.saved.favorites.clone();
        let generation = self.insights_generation;
        let load = cx.background_spawn(async move {
            let Ok(library) = Library::open_local(&directory) else {
                return Vec::new();
            };
            missing
                .into_iter()
                .filter_map(|range| {
                    library
                        .listening_insights(&tracks, &favorites, range, TOP_COUNT)
                        .ok()
                        .map(|insights| (range, insights))
                })
                .collect::<Vec<_>>()
        });
        self.insights_prefetch = Some(cx.spawn(async move |this, cx| {
            let results = load.await;
            let _ = this.update(cx, |this, cx| {
                this.insights_prefetch = None;
                if generation != this.insights_generation {
                    return;
                }
                for (range, insights) in results {
                    let model = Arc::new(view::StatsModel::new(this, insights));
                    if this.stats_range == range
                        && !matches!(&this.insights, Some((shown, Ok(_))) if *shown == range)
                    {
                        this.insights = Some((range, Ok(model.clone())));
                        this.insights_task = None;
                        cx.notify();
                    }
                    this.insights_cache[range as usize] = Some(model);
                }
            });
        }));
    }

    /// Plays the stats page's top tracks, starting from the one clicked.
    fn play_top_tracks(
        &mut self,
        filenames: &[String],
        start: &str,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        let queue: Vec<LibraryTrack> = filenames
            .iter()
            .filter_map(|name| {
                self.saved
                    .tracks
                    .iter()
                    .find(|track| &track.filename == name)
            })
            .cloned()
            .collect();
        let index = queue
            .iter()
            .position(|track| track.filename == start)
            .unwrap_or(0);
        self.play_tracks(queue.into(), index, false, window, cx);
    }

    fn toggle_folder(&mut self, path: &std::path::Path, cx: &mut Context<Self>) {
        if !self.expanded_folders.remove(path) {
            self.expanded_folders.insert(path.to_path_buf());
        }
        cx.notify();
    }

    /// Clicking a track keeps the live queue: it plays next and the rest still follows.
    fn play_visible(&mut self, index: usize, window: &mut Window, cx: &mut Context<Self>) {
        let Some(hit) = self.visible.get(index) else {
            return;
        };
        let track = self.catalog().tracks[hit.index].clone();
        let external = self.page == Page::Folder;
        if self.playback.current.is_some() && self.playback.external_queue == external {
            self.play_within_queue(track, window, cx);
        } else {
            self.play_visible_queue(index, window, cx);
        }
    }

    /// Plays one library track, keeping a library queue going after it.
    fn play_library_track(
        &mut self,
        track: LibraryTrack,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        if self.playback.current.is_some() && !self.playback.external_queue {
            self.play_within_queue(track, window, cx);
        } else {
            self.play_tracks([track].into(), 0, false, window, cx);
        }
    }

    fn play_within_queue(
        &mut self,
        track: LibraryTrack,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        let Some(current) = self.playback.current else {
            return;
        };
        self.shuffle.starting = None;
        self.focus.focus(window);
        if self.playback.queue[current].path == track.path {
            self.restart(window, cx);
            return;
        }
        let origin = self.play_origin(cx);
        self.playback
            .track_origins
            .insert(track.filename.clone(), origin);
        let queue = queue_local_track(
            &self.playback.queue,
            Some(current),
            track,
            true,
            &self.saved.merged,
        );
        let previous = std::mem::replace(&mut self.playback.queue, queue.into());
        let how = Transition::manual("tap", Some("replace"));
        if self.play_at(current + 1, Duration::ZERO, how, window, cx) {
            self.shuffle.reordering = None;
            self.remember_queue_edit(cx);
        } else {
            self.playback.queue = previous;
        }
    }

    /// Replaces the queue with the tracks on screen, in order, starting at `index`.
    fn play_visible_queue(&mut self, index: usize, window: &mut Window, cx: &mut Context<Self>) {
        let catalog = self.catalog();
        let queue: Arc<[LibraryTrack]> = self
            .visible
            .iter()
            .map(|hit| catalog.tracks[hit.index].clone())
            .collect();
        let external = self.page == Page::Folder;
        self.play_tracks(queue, index, external, window, cx);
    }

    /// Library tracks by catalog index, as a new queue in order.
    fn play_library(&mut self, tracks: &[usize], window: &mut Window, cx: &mut Context<Self>) {
        let queue: Arc<[LibraryTrack]> = tracks
            .iter()
            .map(|&index| self.saved.tracks[index].clone())
            .collect();
        self.play_tracks(queue, 0, false, window, cx);
    }

    fn shuffle_library(&mut self, tracks: &[usize], window: &mut Window, cx: &mut Context<Self>) {
        let tracks = tracks
            .iter()
            .map(|&index| self.saved.tracks[index].clone())
            .collect();
        self.shuffle_tracks(tracks, false, window, cx);
    }

    fn play_tracks(
        &mut self,
        queue: Arc<[LibraryTrack]>,
        index: usize,
        external: bool,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        let origin = self.play_origin(cx);
        let playlist = self.page_playlist();
        self.play_queue(queue, index, external, origin, playlist, window, cx);
    }

    /// `playlist` names the playlist the queue comes from, for the queue history.
    #[allow(clippy::too_many_arguments)]
    fn play_queue(
        &mut self,
        queue: Arc<[LibraryTrack]>,
        index: usize,
        external: bool,
        origin: &'static str,
        playlist: Option<String>,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        if queue.is_empty() {
            return;
        }
        self.shuffle.starting = None;
        self.focus.focus(window);
        let previous = std::mem::replace(&mut self.playback.queue, queue);
        let external = std::mem::replace(&mut self.playback.external_queue, external);
        let previous_origin = self.playback.queue_origin;
        self.playback.begin_queue(origin);
        let how = Transition::manual("tap", Some("replace"));
        if self.playback.start(index, how, Duration::ZERO) {
            self.shuffle.reordering = None;
            self.playback.smart_shuffle = false;
            self.queue_scroll.scroll_to_item(0, ScrollStrategy::Top);
            self.remember_queue(playlist, cx);
            self.checkpoint(cx);
        } else {
            self.playback.queue = previous;
            self.playback.external_queue = external;
            self.playback.queue_origin = previous_origin;
        }
        self.tick(window, cx);
        cx.notify();
    }

    /// The surface a click plays from, for the taste model.
    fn play_origin(&self, cx: &App) -> &'static str {
        if !self.search.read(cx).value().trim().is_empty() {
            return "search";
        }
        match self.page {
            Page::Favorites | Page::Playlist(_) => "playlist",
            Page::MusicFolder(_) | Page::Folder => "folder",
            Page::Home
            | Page::Library
            | Page::Albums
            | Page::Artists
            | Page::Album(_)
            | Page::Artist(_)
            | Page::Settings
            | Page::Stats
            | Page::Merged => "library",
            Page::History => "history",
        }
    }

    fn toggle(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if self.playback.audio.player.is_some() {
            if self.playback.playing() {
                self.pause(cx);
            } else {
                self.resume(cx);
            }
        } else if let Some(index) = self.playback.current {
            let position = self.playback.resume_position;
            self.play_at(index, position, Transition::manual("tap", None), window, cx);
        } else if !self.visible.is_empty() {
            self.play_visible_queue(0, window, cx);
        }
        cx.notify();
    }

    /// Plays the current track from its start, resuming it if paused.
    fn restart(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        let Some(index) = self.playback.current else {
            return;
        };
        if self.playback.audio.player.is_none() {
            let how = Transition::manual("tap", Some("replace"));
            self.play_at(index, Duration::ZERO, how, window, cx);
            return;
        }
        self.seek_to(Duration::ZERO, window, cx);
        if !self.playback.playing() {
            self.toggle(window, cx);
        }
    }

    fn previous(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        // Past the opening seconds, previous rewinds the track like a media player does.
        const RESTART_AFTER: Duration = Duration::from_secs(3);
        let Some(current) = self.playback.current else {
            return;
        };
        match current.checked_sub(1) {
            Some(index) if self.playback.position() < RESTART_AFTER => {
                let how = Transition::manual("previous", Some("previous"));
                self.play_at(index, Duration::ZERO, how, window, cx);
            }
            _ => self.restart(window, cx),
        }
    }

    fn next(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if let Some(index) = self.playback.next_index() {
            let how = Transition::manual("next", Some("next"));
            self.play_at(index, Duration::ZERO, how, window, cx);
        }
    }

    fn play_at(
        &mut self,
        index: usize,
        position: Duration,
        how: Transition,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> bool {
        self.shuffle.starting = None;
        let started = self.playback.start(index, how, position);
        if started {
            self.queue_scroll.scroll_to_item(0, ScrollStrategy::Top);
            self.checkpoint(cx);
            if self.lyrics_visible(window) {
                self.sync_lyrics(true, cx);
            }
        }
        self.tick(window, cx);
        cx.notify();
        started
    }

    fn checkpoint(&mut self, cx: &App) {
        let Some(directory) = self.saved_directory.clone() else {
            return;
        };
        let index = self.playback.current.unwrap_or_default();
        let previous = self.checkpoint_write.take();
        let queue = self.playback.queue.clone();
        let position = self.playback.position();
        let smart_shuffle = self.playback.smart_shuffle;
        let snapshot = self.history_log.current.clone();
        self.checkpoint_at = Some(Instant::now());
        self.checkpoint_write = Some(cx.background_executor().spawn(async move {
            if let Some(previous) = previous {
                previous.await;
            }
            if let Err(error) = save_local_queue(
                &directory,
                &queue,
                index,
                position,
                smart_shuffle,
                snapshot.as_deref(),
            ) {
                eprintln!("{} {error}", labels::QUEUE_SAVE_ERROR);
            }
        }));
    }

    fn finish_checkpoint(&mut self, cx: &App) -> Option<Task<()>> {
        if self.checkpoint_at.is_some() && self.playback.playing() {
            self.checkpoint(cx);
        }
        self.checkpoint_at = None;
        self.checkpoint_write.take()
    }

    fn set_volume(&mut self, value: f32, cx: &mut Context<Self>) {
        if value > 0.0 {
            self.audible_volume = value;
        }
        self.playback.audio.set_volume(value);
        self.pending_volume = Some(value);
        self.volume_changed(value, cx);
    }

    fn toggle_mute(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        let volume = if self.playback.audio.volume > 0.0 {
            0.0
        } else {
            self.audible_volume
        };
        self.set_volume(volume, cx);
        self.volume
            .update(cx, |slider, cx| slider.set_value(volume, window, cx));
        cx.notify();
    }

    /// Returns how long the lyrics can wait before the next sync, if they need one.
    fn sync_lyrics(&mut self, jump: bool, cx: &mut Context<Self>) -> Option<Duration> {
        // Whatever the last sync scheduled is stale once the lyrics are synced again.
        self.lyrics_wake = None;
        let track = self.playback.current();
        let library = self.saved_directory.clone();
        let scrub = self.scrub_target(cx);
        let position = scrub.unwrap_or_else(|| self.playback.position());
        let playing = scrub.is_none() && self.playback.playing();
        self.lyrics.update(cx, |lyrics, cx| {
            lyrics.sync(
                track,
                library,
                position,
                playing,
                jump || scrub.is_some(),
                cx,
            )
        })
    }

    /// Lyrics are drawn either full screen or in the sidebar's lyrics tab.
    fn lyrics_visible(&self, window: &Window) -> bool {
        self.lyrics_open
            || (self.panel_tab == PanelTab::Lyrics && view::panel_visible(self, window))
    }

    fn queue_lyrics_frame(&mut self, window: &Window, cx: &Context<Self>) {
        if self.lyrics_frame_pending || self.lyrics_wake.is_some() || !self.lyrics_visible(window) {
            return;
        }
        self.lyrics_frame_pending = true;
        let desktop = cx.weak_entity();
        window.on_next_frame(move |window, cx| {
            let _ = desktop.update(cx, |app, cx| {
                app.lyrics_frame_pending = false;
                if app.lyrics_visible(window) {
                    let wait = app.sync_lyrics(false, cx);
                    app.schedule_lyrics(wait, window, cx);
                }
            });
        });
    }

    fn schedule_lyrics(&mut self, wait: Option<Duration>, window: &Window, cx: &Context<Self>) {
        match wait {
            None => {}
            Some(wait) if wait.is_zero() => self.queue_lyrics_frame(window, cx),
            Some(wait) => {
                self.lyrics_wake = Some(cx.spawn_in(window, async move |this, cx| {
                    gpui::Timer::after(wait).await;
                    let _ = this.update_in(cx, |this, window, cx| {
                        this.lyrics_wake = None;
                        this.queue_lyrics_frame(window, cx);
                    });
                }));
            }
        }
    }

    /// Syncs on the next frame even if a wake is pending, for changes the lyrics cannot predict.
    fn wake_lyrics(&mut self, window: &Window, cx: &Context<Self>) {
        self.lyrics_wake = None;
        self.queue_lyrics_frame(window, cx);
    }

    fn toggle_lyrics(&mut self, window: &Window, cx: &mut Context<Self>) {
        self.lyrics_open = !self.lyrics_open;
        self.show_lyrics(window, cx);
    }

    fn set_panel_tab(&mut self, tab: PanelTab, window: &Window, cx: &mut Context<Self>) {
        if tab != self.panel_tab {
            let now = Instant::now();
            self.panel_morph = Some((self.panel_morph_state(now).0, now));
        }
        self.panel_tab = tab;
        self.show_lyrics(window, cx);
    }

    /// The card's parts now, and whether they are still moving.
    fn panel_morph_state(&self, now: Instant) -> (PanelMorph, bool) {
        let target = match self.panel_tab {
            PanelTab::Lyrics => 0.0,
            PanelTab::Queue => 1.0,
        };
        let Some((from, start)) = self.panel_morph else {
            return (PanelMorph::at(target), false);
        };
        let elapsed = now.saturating_duration_since(start).as_secs_f32();
        let t = elapsed / theme::motion::MORPH.as_secs_f32();
        if t >= 1.0 {
            return (PanelMorph::at(target), false);
        }
        (PanelMorph::toward(from, target, t), true)
    }

    fn set_playlist_shown(
        &mut self,
        place: PlaylistPlace,
        id: &str,
        shown: bool,
        cx: &mut Context<Self>,
    ) {
        let hidden = match place {
            PlaylistPlace::Sidebar => &mut self.sidebar_hidden,
            PlaylistPlace::Home => &mut self.home_hidden,
        };
        if shown {
            hidden.remove(id);
        } else {
            hidden.insert(id.to_owned());
        }
        self.settings_error = Settings::save_hidden_playlists(place, hidden)
            .err()
            .map(|error| format!("{} {error}", labels::SETTINGS_ERROR));
        cx.notify();
    }

    fn set_sidebar_folders(&mut self, shown: bool, cx: &mut Context<Self>) {
        self.sidebar_folders = shown;
        self.settings_error = Settings::save_sidebar_music_folders(shown)
            .err()
            .map(|error| format!("{} {error}", labels::SETTINGS_ERROR));
        cx.notify();
    }

    fn set_track_sort(&mut self, sort: TrackSort, cx: &mut Context<Self>) {
        self.track_sort = sort;
        self.settings_error = Settings::save_track_sort(sort)
            .err()
            .map(|error| format!("{} {error}", labels::SETTINGS_ERROR));
        // The old order stays up until the new one lands, rather than blanking the list.
        let shown = std::mem::take(&mut self.visible);
        self.update_visible(cx);
        if self.sort_task.is_some() {
            self.visible = shown;
        }
    }

    /// Applies on the next library load, which this starts.
    fn set_library_filter(&mut self, filter: LibraryFilter, cx: &mut Context<Self>) {
        if !self.can_edit_library() || filter == self.library_filter {
            return;
        }
        match Settings::save_library_filter(filter) {
            Ok(()) => {
                self.library_filter = filter;
                self.refresh(cx);
            }
            Err(error) => {
                self.settings_error = Some(format!("{} {error}", labels::SETTINGS_ERROR));
                cx.notify();
            }
        }
    }

    fn toggle_panel(&mut self, window: &Window, cx: &mut Context<Self>) {
        let visible = !view::panel_visible(self, window);
        self.panel_override = Some(visible);
        self.show_lyrics(window, cx);
    }

    // Moves the one lyrics pane to wherever it is now drawn and starts it from the playhead.
    fn show_lyrics(&mut self, window: &Window, cx: &mut Context<Self>) {
        let layout = if self.lyrics_open {
            LyricsLayout::Stage
        } else {
            LyricsLayout::Panel
        };
        self.lyrics
            .update(cx, |lyrics, cx| lyrics.set_layout(layout, cx));
        if self.lyrics_visible(window) {
            self.sync_lyrics(true, cx);
            self.queue_lyrics_frame(window, cx);
        }
        cx.notify();
    }

    fn set_simulate_word_lyrics(&mut self, enabled: bool, window: &Window, cx: &mut Context<Self>) {
        self.simulate_word_lyrics = enabled;
        self.settings_error = Settings::save_simulate_word_lyrics(enabled)
            .err()
            .map(|error| format!("{} {error}", labels::SETTINGS_ERROR));
        self.lyrics
            .update(cx, |lyrics, cx| lyrics.set_simulate_words(enabled, cx));
        self.show_lyrics(window, cx);
    }

    fn tick(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if self.pending_volume.is_some() || self.pending_window.is_some() {
            let volume = self.pending_volume.take();
            let bounds = self.pending_window.take();
            self.settings_error = Settings::save_controls(volume, bounds)
                .err()
                .map(|error| format!("{} {error}", labels::SETTINGS_ERROR));
            cx.notify();
        }
        if std::mem::take(&mut self.seek_needs_sync) {
            self.sync_seek(window, cx);
        }
        self.check_sleep_timer(cx);
        if !self.playback.playing() {
            return;
        }
        if self.playback.audio.ended() {
            if !self.track_ended(cx) {
                return;
            }
            self.queue_scroll.scroll_to_item(0, ScrollStrategy::Top);
            self.checkpoint(cx);
        } else if self
            .checkpoint_at
            .is_none_or(|saved| saved.elapsed() >= Duration::from_secs(10))
        {
            self.checkpoint(cx);
        }

        if self.playback.scrub_changed.is_none() {
            self.sync_seek(window, cx);
        }
        cx.notify();
    }

    fn sync_seek(&self, window: &mut Window, cx: &mut Context<Self>) {
        let audio = &self.playback.audio;
        let fraction = audio
            .duration
            .filter(|duration| !duration.is_zero())
            .map_or(0.0, |duration| {
                (self.playback.position().as_secs_f32() / duration.as_secs_f32()).clamp(0.0, 1.0)
            });
        self.seek
            .update(cx, |seek, cx| seek.set_value(fraction, window, cx));
    }

    fn can_seek(&self) -> bool {
        self.playback.current.is_some()
            && self
                .playback
                .audio
                .duration
                .is_some_and(|duration| !duration.is_zero())
    }

    fn begin_scrub(&mut self) {
        if self.can_seek() {
            self.playback.scrub_changed.get_or_insert(false);
        }
    }

    fn scrub_target(&self, cx: &App) -> Option<Duration> {
        let SliderValue::Single(fraction) = self.seek.read(cx).value() else {
            return None;
        };
        let duration = self.playback.audio.duration?;
        (self.playback.scrub_changed == Some(true) && fraction.is_finite())
            .then(|| duration.mul_f32(fraction.clamp(0.0, 1.0)))
    }

    fn finish_scrub(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        let target = self.scrub_target(cx);
        if self.playback.scrub_changed.take().is_none() {
            return;
        }
        if let Some(target) = target {
            self.seek_to(target, window, cx);
        } else {
            self.sync_seek(window, cx);
            cx.notify();
        }
    }

    fn seek_to(&mut self, target: Duration, window: &mut Window, cx: &mut Context<Self>) {
        if !self.can_seek() {
            return;
        }
        let target = self
            .playback
            .audio
            .duration
            .map_or(target, |duration| target.min(duration));
        if self.playback.audio.ended()
            && let Some(index) = self.playback.current
        {
            // A track that has run out, as during a gap, has to be opened again to move in it.
            let how = Transition::manual("tap", None);
            self.play_at(index, target, how, window, cx);
            return;
        }
        if let Some(player) = &self.playback.audio.player {
            let from = self.playback.audio.position();
            self.playback.error = player
                .try_seek(target)
                .err()
                .map(|_| labels::SEEK_ERROR.to_owned());
            if self.playback.error.is_none()
                && let Some(stats) = &mut self.playback.stats
            {
                stats.seek(from, target);
            }
        } else {
            self.playback.resume_position = target;
        }
        if self.playback.error.is_none() {
            self.checkpoint(cx);
        }
        self.sync_seek(window, cx);
        if self.lyrics_visible(window) {
            self.sync_lyrics(true, cx);
        }
        cx.notify();
    }
}

impl Render for Desktop {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        self.queue_lyrics_frame(window, cx);
        view::render(self, window, cx)
    }
}

fn check_library() -> Result<(), String> {
    let directory = library::library_directory()?;
    let catalog = Catalog::open(&directory, &Settings::load()?)?;
    println!("{}", directory.join(LIBRARY_DATA_FILE).display());
    println!("{}: {}", labels::TRACK, catalog.all_tracks.len());
    let favorites = catalog
        .all_tracks
        .iter()
        .filter(|&&index| catalog.is_favorite(index));
    println!("{}: {}", labels::FAVORITES, favorites.count());
    println!("{}: {}", labels::PLAYLISTS, catalog.playlists.len());
    Ok(())
}

/// Shows command-line output in the calling terminal, which GUI apps do not join by themselves.
#[cfg(windows)]
fn attach_terminal() {
    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn AttachConsole(process_id: u32) -> i32;
    }
    const ATTACH_PARENT_PROCESS: u32 = u32::MAX;
    // SAFETY: takes no pointers, and failing only means there is no terminal to join.
    unsafe { AttachConsole(ATTACH_PARENT_PROCESS) };
}

#[cfg(not(windows))]
fn attach_terminal() {}

fn main() {
    let mut args = std::env::args_os().skip(1);
    let folder = match args.next().as_deref().and_then(|arg| arg.to_str()) {
        Some("--version") => {
            attach_terminal();
            println!("{} {}", labels::APP_NAME, labels::APP_VERSION);
            return;
        }
        Some("--check-library") => {
            attach_terminal();
            if let Err(error) = check_library() {
                eprintln!("{} {error}", labels::LIBRARY_ERROR);
                std::process::exit(1);
            }
            return;
        }
        Some("--folder") => args.next().map(PathBuf::from),
        _ => None,
    };
    let settings = Settings::load().unwrap_or_default();
    Application::new()
        .with_assets(icons::DesktopAssets)
        .run(move |cx: &mut App| {
            app_icon::install_dock_icon();
            gpui_component::init(cx);
            Theme::change(ThemeMode::Dark, None, cx);
            let colors = &mut Theme::global_mut(cx).colors;
            colors.accent_foreground = rgb(view::color::TEXT).into();
            colors.popover_foreground = rgb(view::color::TEXT).into();
            colors.muted_foreground = rgb(view::color::MUTED).into();
            colors.slider_thumb = rgb(view::color::TEXT).into();
            Theme::global_mut(cx).radius = px(view::MENU_RADIUS);

            cx.on_action(|_: &Quit, cx| cx.quit());
            cx.set_menus(vec![Menu {
                name: labels::APP_NAME.into(),
                items: vec![
                    MenuItem::action(labels::OPEN_FOLDER, OpenFolder),
                    MenuItem::action(labels::RELOAD, Refresh),
                    MenuItem::action(labels::SETTINGS, OpenSettings),
                    MenuItem::separator(),
                    MenuItem::action(labels::QUIT, Quit),
                ],
            }]);
            cx.bind_keys([
                KeyBinding::new("space", TogglePlayback, Some("WispiePlayer && !Input")),
                KeyBinding::new("escape", CloseLyrics, Some("WispiePlayer && !Input")),
                KeyBinding::new("secondary-right", NextTrack, Some("WispiePlayer && !Input")),
                KeyBinding::new(
                    "secondary-left",
                    PreviousTrack,
                    Some("WispiePlayer && !Input"),
                ),
                KeyBinding::new("secondary-t", CycleRepeat, Some("WispiePlayer && !Input")),
                KeyBinding::new("secondary-a", SelectAll, Some("WispiePlayer && !Input")),
                KeyBinding::new("secondary-f", FocusSearch, None),
                KeyBinding::new("secondary-o", OpenFolder, None),
                KeyBinding::new("secondary-r", Refresh, None),
                KeyBinding::new("secondary-,", OpenSettings, None),
                KeyBinding::new("secondary-q", Quit, None),
            ]);
            cx.on_window_closed(|cx| cx.quit()).detach();

            let (width, height) = settings.window_size().unwrap_or((1180.0, 760.0));
            let minimum = size(px(780.0), px(560.0));
            let bounds = Bounds::centered(
                None,
                size(px(width).max(minimum.width), px(height).max(minimum.height)),
                cx,
            );
            let bounds = if settings.maximized() {
                WindowBounds::Maximized(bounds)
            } else {
                WindowBounds::Windowed(bounds)
            };
            let result = cx.open_window(
                WindowOptions {
                    app_id: Some(settings::APP_ID.into()),
                    titlebar: Some(TitlebarOptions {
                        title: Some(labels::APP_NAME.into()),
                        appears_transparent: cfg!(target_os = "macos"),
                        traffic_light_position: cfg!(target_os = "macos")
                            .then(|| point(px(20.0), px(20.0))),
                    }),
                    window_bounds: Some(bounds),
                    window_min_size: Some(minimum),
                    ..Default::default()
                },
                |window, cx| {
                    let app = cx.new(|cx| {
                        let mut app = Desktop::new(window, cx, &settings);
                        if let Some(folder) = folder {
                            app.scan_folder(folder, cx);
                        }
                        app
                    });
                    cx.new(|cx| Root::new(app, window, cx))
                },
            );
            if let Err(error) = result {
                eprintln!("{error}");
                cx.quit();
            } else {
                cx.activate(true);
            }
        });
}
