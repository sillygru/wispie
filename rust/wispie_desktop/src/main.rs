mod audio;
mod library;
mod settings;
mod view;

mod labels {
    include!(concat!(env!("OUT_DIR"), "/labels.rs"));
}

use std::{path::PathBuf, time::Duration};

use gpui::{
    App, AppContext, Application, Bounds, Context, Entity, FocusHandle, KeyBinding, Menu, MenuItem,
    PathPromptOptions, Render, ScrollStrategy, Subscription, TitlebarOptions,
    UniformListScrollHandle, Window, WindowBounds, WindowOptions, actions, prelude::*, px, rgb,
    size,
};
use gpui_component::{
    Root, Theme, ThemeMode,
    input::{InputEvent, InputState},
    slider::{SliderEvent, SliderState, SliderValue},
};
use wispie_core::{LIBRARY_DATA_FILE, Library, LibraryTrack};

use crate::{
    audio::Audio,
    library::{Catalog, MusicFolder},
    settings::Settings,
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

#[derive(Default)]
struct Playback {
    audio: Audio,
    queue: Vec<LibraryTrack>,
    current: Option<usize>,
    error: Option<String>,
}

impl Playback {
    fn current(&self) -> Option<&LibraryTrack> {
        self.current.and_then(|index| self.queue.get(index))
    }

    fn start(&mut self, index: usize) -> bool {
        let Some(track) = self.queue.get(index) else {
            return false;
        };
        match self.audio.play(track) {
            Ok(()) => {
                self.current = Some(index);
                self.error = None;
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
                if self.start(index) {
                    return;
                }
            }
        }
        self.audio.player = None;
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
    _subscriptions: [Subscription; 5],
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
    visible: Vec<usize>,
    scroll: UniformListScrollHandle,
    playback: Playback,
}

impl Desktop {
    fn new(window: &mut Window, cx: &mut Context<Self>, settings: &Settings) -> Self {
        let focus = cx.focus_handle();
        focus.focus(window);
        let search = cx.new(|cx| InputState::new(window, cx).placeholder(labels::SEARCH));
        let seek = cx.new(|_| SliderState::new().min(0.0).max(1.0).step(0.001));
        let mut playback = Playback::default();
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
            cx.subscribe_in(&seek, window, |this, _, event, _, cx| {
                let SliderEvent::Change(SliderValue::Single(fraction)) = event else {
                    return;
                };
                if let (Some(player), Some(duration)) =
                    (&this.playback.audio.player, this.playback.audio.duration)
                {
                    let error = player.try_seek(duration.mul_f32(*fraction)).err();
                    this.playback.error = error.map(|_| labels::SEEK_ERROR.to_owned());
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
            visible: Vec::new(),
            scroll: UniformListScrollHandle::new(),
            playback,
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

    fn load_library(&mut self, add_folder: Option<PathBuf>, cx: &mut Context<Self>) {
        if self.loading_library {
            return;
        }
        self.loading_library = true;
        self.library_error = None;
        cx.notify();
        let directory = self.saved_directory.clone();
        let load = cx.background_spawn(async move {
            if let Some(path) = add_folder.as_ref() {
                Settings::add_music_folder(path)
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
                .map(|catalog| (directory, catalog, add_folder, settings_error))
        });
        cx.spawn(async move |this, cx| {
            let result = load.await;
            let _ = this.update(cx, |this, cx| {
                this.loading_library = false;
                match result {
                    Ok((directory, catalog, add_folder, settings_error)) => {
                        this.saved_directory = Some(directory);
                        this.saved = catalog;
                        this.settings_error = settings_error;
                        if let Some(path) = add_folder {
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

    fn set_favorite(&mut self, track_index: usize, favorite: bool, cx: &mut Context<Self>) {
        if self.loading_library {
            return;
        }
        let Some(directory) = self.saved_directory.clone() else {
            return;
        };
        let filename = self.saved.tracks[track_index].filename.clone();
        self.loading_library = true;
        self.library_error = None;
        cx.notify();
        let write = cx.background_spawn(async move {
            Library::open_local(&directory)?.set_favorite(&filename, favorite)
        });
        cx.spawn(async move |this, cx| {
            let result = write.await;
            let _ = this.update(cx, |this, cx| {
                this.loading_library = false;
                match result {
                    Ok(()) => match this.saved.favorites.binary_search(&track_index) {
                        Ok(index) if !favorite => {
                            this.saved.favorites.remove(index);
                        }
                        Err(index) if favorite => {
                            this.saved.favorites.insert(index, track_index);
                        }
                        _ => {}
                    },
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
                    Ok(Some(path)) => this.load_library(Some(path), cx),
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
        self.saved
            .folders
            .iter()
            .find(|folder| &folder.path == path)
    }

    fn update_visible(&mut self, cx: &mut Context<Self>) {
        let catalog = self.catalog();
        let query = self.search.read(cx).value().to_lowercase();
        let tokens: Vec<_> = query.split_whitespace().collect();
        self.visible = match &self.page {
            Page::Library => (0..catalog.tracks.len()).collect(),
            Page::Folder if self.folder.is_none() => Vec::new(),
            Page::Folder => (0..catalog.tracks.len()).collect(),
            Page::MusicFolder(_) => self
                .music_folder()
                .map(|folder| folder.tracks.clone())
                .unwrap_or_default(),
            Page::Favorites => catalog.favorites.clone(),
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
        self.page = page;
        self.search
            .update(cx, |search, cx| search.set_value("", window, cx));
        self.update_visible(cx);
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
        if !self.playback.start(index) {
            self.playback.queue = previous;
        }
        self.tick(window, cx);
        cx.notify();
    }

    fn toggle(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if let Some(player) = &self.playback.audio.player {
            if player.is_paused() {
                player.play();
            } else {
                player.pause();
            }
        } else if !self.visible.is_empty() {
            self.play_visible(0, window, cx);
        }
        cx.notify();
    }

    fn previous(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if let Some(index) = self.playback.current.and_then(|index| index.checked_sub(1)) {
            self.playback.start(index);
            self.tick(window, cx);
            cx.notify();
        }
    }

    fn next(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if let Some(index) = self.playback.current {
            self.playback.start(index + 1);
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

        let audio = &self.playback.audio;
        let fraction = audio.duration.map_or(0.0, |duration| {
            (audio.position().as_secs_f32() / duration.as_secs_f32()).clamp(0.0, 1.0)
        });
        if fraction.is_finite() {
            self.seek
                .update(cx, |seek, cx| seek.set_value(fraction, window, cx));
        }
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
    println!("{}: {}", labels::TRACK, catalog.tracks.len());
    println!("{}: {}", labels::FAVORITES, catalog.favorites.len());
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
