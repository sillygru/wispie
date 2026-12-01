mod audio;
mod library;
mod settings;
mod stats;
mod view;

mod labels {
    include!(concat!(env!("OUT_DIR"), "/labels.rs"));
}

use std::{
    collections::HashSet,
    path::PathBuf,
    sync::Arc,
    time::{Duration, Instant},
};

use gpui::{
    App, AppContext, Application, Bounds, Context, Entity, FocusHandle, KeyBinding, Menu, MenuItem,
    PathPromptOptions, Render, RenderImage, ScrollHandle, ScrollStrategy, Subscription,
    TitlebarOptions, UniformListScrollHandle, Window, WindowBounds, WindowOptions, actions,
    prelude::*, px, rgb, size,
};
use gpui_component::{
    Root, Theme, ThemeMode,
    input::{InputEvent, InputState},
    slider::{SliderEvent, SliderState, SliderValue},
};
use wispie_core::{LIBRARY_DATA_FILE, Library, LibraryTrack};

use crate::{
    audio::Audio,
    library::{ArtworkSource, Catalog, MusicFolder, TrackArtwork},
    settings::Settings,
    stats::Stats,
};

actions!(
    wispie,
    [TogglePlayback, FocusSearch, OpenFolder, Refresh, Quit]
);

#[derive(Clone, PartialEq, Eq, Default)]
enum Page {
    #[default]
    Library,
    Favorites,
    Playlist(String),
    MusicFolder(PathBuf),
    Folder,
}

enum FolderChange {
    Add(PathBuf),
    Remove(PathBuf),
}

#[derive(Default)]
struct Playback {
    audio: Audio,
    queue: Vec<LibraryTrack>,
    current: Option<usize>,
    error: Option<String>,
    stats: Option<Stats>,
    external_queue: bool,
    scrub_changed: Option<bool>,
}

impl Playback {
    fn current(&self) -> Option<&LibraryTrack> {
        self.current.and_then(|index| self.queue.get(index))
    }

    fn start(&mut self, index: usize, source: &'static str) -> bool {
        let Some(track) = self.queue.get(index) else {
            return false;
        };
        let switched_at = Instant::now();
        match self.audio.play(track) {
            Ok(()) => {
                if let Some(stats) = &mut self.stats {
                    stats.checkpoint(switched_at, true);
                    if !self.external_queue {
                        stats.start(&track.filename, self.audio.duration, source);
                    }
                }
                self.current = Some(index);
                self.error = None;
                self.scrub_changed = None;
                true
            }
            Err(error) => {
                self.error = Some(format!("{} {error}", labels::PLAYBACK_ERROR));
                false
            }
        }
    }

    fn advance(&mut self) {
        if let Some(current) = self.current {
            for index in current + 1..self.queue.len() {
                if self.start(index, "linear") {
                    return;
                }
            }
        }
        if let Some(stats) = &mut self.stats {
            stats.checkpoint(Instant::now(), true);
        }
        self.audio.player = None;
        self.scrub_changed = None;
    }

    fn playing(&self) -> bool {
        self.audio
            .player
            .as_ref()
            .is_some_and(|player| !player.is_paused())
    }
}

struct Desktop {
    focus: FocusHandle,
    search: Entity<InputState>,
    seek: Entity<SliderState>,
    volume: Entity<SliderState>,
    _subscriptions: [Subscription; 7],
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
    expanded_folders: HashSet<PathBuf>,
    sidebar_scroll: ScrollHandle,
    visible: Vec<usize>,
    scroll: UniformListScrollHandle,
    playback: Playback,
    artwork_sources: Vec<ArtworkSource>,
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
        let volume = cx.new(|_| {
            SliderState::new()
                .min(0.0)
                .max(1.0)
                .step(0.01)
                .default_value(playback.audio.volume)
        });

        let subscriptions = [
            cx.subscribe(&search, |this, _, event, cx| {
                if matches!(event, InputEvent::Change) {
                    this.update_visible(cx);
                }
            }),
            cx.subscribe(&seek, |this, _, _, cx| {
                if let Some(changed) = &mut this.playback.scrub_changed {
                    *changed = true;
                    cx.notify();
                }
            }),
            cx.subscribe(&volume, |this, _, event, _| {
                if let SliderEvent::Change(SliderValue::Single(value)) = event {
                    this.playback.audio.set_volume(*value);
                    this.pending_volume = Some(*value);
                }
            }),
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
                if !active && this.playback.scrub_changed.take().is_some() {
                    this.sync_seek(window, cx);
                    cx.notify();
                }
            }),
            cx.on_app_quit(|this, _| {
                this.playback.stats.take();
                std::future::ready(())
            }),
            cx.on_release(|this, _| {
                if (this.pending_volume.is_some() || this.pending_window.is_some())
                    && let Err(error) =
                        Settings::save_controls(this.pending_volume, this.pending_window)
                {
                    eprintln!("{} {error}", labels::SETTINGS_ERROR);
                }
            }),
        ];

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
            page: Page::Library,
            expanded_folders: HashSet::new(),
            sidebar_scroll: ScrollHandle::new(),
            visible: Vec::new(),
            scroll: UniformListScrollHandle::new(),
            playback,
            artwork_sources: Vec::new(),
        };
        desktop.refresh(cx);
        cx.spawn_in(window, async move |this, cx| {
            loop {
                gpui::Timer::after(Duration::from_millis(250)).await;
                if this
                    .update_in(cx, |this, window, cx| this.tick(window, cx))
                    .is_err()
                {
                    break;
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
            Catalog::open(&directory, &settings)
                .map(|catalog| (directory, catalog, change, settings_error))
        });
        cx.spawn(async move |this, cx| {
            let result = load.await;
            let _ = this.update(cx, |this, cx| {
                this.loading_library = false;
                match result {
                    Ok((directory, catalog, change, settings_error)) => {
                        this.saved_directory = Some(directory);
                        this.saved = catalog;
                        this.settings_error = settings_error;
                        this.expanded_folders
                            .retain(|path| this.saved.folders.contains_key(path));
                        if let Some(FolderChange::Add(path)) = change {
                            this.expanded_folders.insert(path.clone());
                            this.page = Page::MusicFolder(path);
                        }
                        let missing = match &this.page {
                            Page::MusicFolder(_) => this.music_folder().is_none(),
                            Page::Playlist(id) => {
                                !this.saved.playlists.iter().any(|list| &list.id == id)
                            }
                            _ => false,
                        };
                        if missing {
                            this.page = Page::Library;
                        }
                    }
                    Err(error) => {
                        this.library_error = Some(format!("{} {error}", labels::LIBRARY_ERROR));
                    }
                }
                this.update_visible(cx);
            });
        })
        .detach();
    }

    fn remove_folder(&mut self, path: PathBuf, cx: &mut Context<Self>) {
        if !self.loading_folder && self.saved.folders.contains_key(&path) {
            self.load_library(Some(FolderChange::Remove(path)), cx);
        }
    }

    fn set_favorite(&mut self, track_index: usize, favorite: bool, cx: &mut Context<Self>) {
        if self.loading_library {
            return;
        }
        let Some(directory) = self.saved_directory.clone() else {
            return;
        };
        let filename = self.saved.tracks[track_index].filename.clone();
        let written_filename = filename.clone();
        self.loading_library = true;
        self.library_error = None;
        cx.notify();
        let write = cx.background_spawn(async move {
            Library::open_local(&directory)?.set_favorite(&written_filename, favorite)
        });
        cx.spawn(async move |this, cx| {
            let result = write.await;
            let _ = this.update(cx, |this, cx| {
                this.loading_library = false;
                match result {
                    Ok(()) if favorite => {
                        this.saved.favorites.insert(filename);
                    }
                    Ok(()) => {
                        this.saved.favorites.remove(&filename);
                    }
                    Err(error) => {
                        this.library_error = Some(format!("{} {error}", labels::FAVORITE_ERROR));
                    }
                }
                this.update_visible(cx);
            });
        })
        .detach();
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
        let query = self.search.read(cx).value().to_lowercase();
        let tokens: Vec<_> = query.split_whitespace().collect();
        self.visible = match &self.page {
            Page::Library => catalog.all_tracks.clone(),
            Page::Folder if self.folder.is_none() => Vec::new(),
            Page::Folder => catalog.all_tracks.clone(),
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
        }
        .into_iter()
        .filter(|index| catalog.matches(*index, &tokens))
        .collect();
        self.scroll.scroll_to_item(0, ScrollStrategy::Top);
        cx.notify();
    }

    fn navigate(&mut self, page: Page, window: &mut Window, cx: &mut Context<Self>) {
        if let Page::MusicFolder(path) = &page
            && self
                .saved
                .folders
                .get(path)
                .is_some_and(|folder| !folder.children.is_empty())
        {
            self.expanded_folders.insert(path.clone());
        }
        self.page = page;
        self.search
            .update(cx, |search, cx| search.set_value("", window, cx));
        self.update_visible(cx);
    }

    fn toggle_folder(&mut self, path: &std::path::Path, cx: &mut Context<Self>) {
        if !self.expanded_folders.remove(path) {
            self.expanded_folders.insert(path.to_path_buf());
        }
        cx.notify();
    }

    fn play_visible(&mut self, index: usize, window: &mut Window, cx: &mut Context<Self>) {
        self.focus.focus(window);
        let catalog = self.catalog();
        let queue = self
            .visible
            .iter()
            .map(|&index| catalog.tracks[index].clone())
            .collect();
        let previous = std::mem::replace(&mut self.playback.queue, queue);
        let external =
            std::mem::replace(&mut self.playback.external_queue, self.page == Page::Folder);
        if !self.playback.start(index, "manual") {
            self.playback.queue = previous;
            self.playback.external_queue = external;
        }
        self.tick(window, cx);
        cx.notify();
    }

    fn toggle(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if let Some(player) = &self.playback.audio.player {
            let now = Instant::now();
            if player.is_paused() {
                player.play();
                if let Some(stats) = &mut self.playback.stats {
                    stats.resume(now);
                }
            } else {
                player.pause();
                if let Some(stats) = &mut self.playback.stats {
                    stats.checkpoint(now, false);
                }
            }
        } else if !self.visible.is_empty() {
            self.play_visible(0, window, cx);
        }
        cx.notify();
    }

    fn previous(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if let Some(index) = self.playback.current.and_then(|index| index.checked_sub(1)) {
            self.playback.start(index, "manual");
            self.tick(window, cx);
            cx.notify();
        }
    }

    fn next(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if let Some(index) = self.playback.current {
            self.playback.start(index + 1, "manual");
            self.tick(window, cx);
            cx.notify();
        }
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
        let Some(player) = &self.playback.audio.player else {
            return;
        };
        if player.empty() {
            self.playback.advance();
        } else if player.is_paused() {
            return;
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
                (audio.position().as_secs_f32() / duration.as_secs_f32()).clamp(0.0, 1.0)
            });
        self.seek
            .update(cx, |seek, cx| seek.set_value(fraction, window, cx));
    }

    fn now_playing_artwork(
        &mut self,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> Option<Arc<RenderImage>> {
        let current = self.playback.current;
        let tracks = match current {
            Some(index) => [
                self.playback.queue.get(index),
                self.playback.queue.get(index + 1),
                index
                    .checked_sub(1)
                    .and_then(|index| self.playback.queue.get(index)),
            ],
            None => [
                self.visible
                    .first()
                    .and_then(|&index| self.catalog().tracks.get(index)),
                None,
                None,
            ],
        };
        let sources: Vec<_> = tracks
            .into_iter()
            .flatten()
            .map(TrackArtwork::source)
            .collect();
        for source in self
            .artwork_sources
            .iter()
            .filter(|source| !sources.contains(source))
        {
            if let Some(Some(image)) = window.get_asset::<TrackArtwork>(source, cx) {
                cx.drop_image(image, Some(window));
            }
            cx.remove_asset::<TrackArtwork>(source);
        }
        self.artwork_sources = sources;
        let (selected, nearby) = self.artwork_sources.split_first()?;
        let artwork = window.use_asset::<TrackArtwork>(selected, cx).flatten();
        for source in nearby {
            window.use_asset::<TrackArtwork>(source, cx);
        }
        current.and(artwork)
    }

    fn can_seek(&self) -> bool {
        self.playback.audio.player.is_some()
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
        if let (Some(target), Some(player)) = (target, &self.playback.audio.player) {
            self.playback.error = player
                .try_seek(target)
                .err()
                .map(|_| labels::SEEK_ERROR.to_owned());
        }
        self.sync_seek(window, cx);
        cx.notify();
    }
}

impl Render for Desktop {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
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

fn main() {
    let mut args = std::env::args_os().skip(1);
    let folder = match args.next().as_deref().and_then(|arg| arg.to_str()) {
        Some("--check-library") => {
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
    Application::new().run(move |cx: &mut App| {
        gpui_component::init(cx);
        Theme::change(ThemeMode::Dark, None, cx);
        let colors = &mut Theme::global_mut(cx).colors;
        colors.primary = rgb(view::color::APRICOT).into();
        colors.primary_foreground = rgb(view::color::INK).into();
        colors.primary_hover = rgb(view::color::APRICOT).into();
        colors.primary_active = rgb(view::color::APRICOT).into();
        colors.accent = rgb(view::color::SELECTED).into();
        colors.accent_foreground = rgb(view::color::TEXT).into();

        cx.on_action(|_: &Quit, cx| cx.quit());
        cx.set_menus(vec![Menu {
            name: labels::APP_NAME.into(),
            items: vec![
                MenuItem::action(labels::OPEN_FOLDER, OpenFolder),
                MenuItem::action(labels::RELOAD, Refresh),
                MenuItem::separator(),
                MenuItem::action(labels::QUIT, Quit),
            ],
        }]);
        cx.bind_keys([
            KeyBinding::new("space", TogglePlayback, Some("WispiePlayer && !Input")),
            KeyBinding::new("secondary-f", FocusSearch, None),
            KeyBinding::new("secondary-o", OpenFolder, None),
            KeyBinding::new("secondary-r", Refresh, None),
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
                    ..Default::default()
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
