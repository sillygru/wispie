//! Encrypted sync between devices: when it runs, and what the rest of the app is told.
//! The protocol rules live in `wispie_core`; the network side is in the modules below.

mod account;
mod api;
mod engine;

use std::{
    sync::Arc,
    time::{Duration, Instant},
};

use gpui::{AnyWindowHandle, AppContext, Context, Task, Timer, Window};
use wispie_core::{
    CurrentQueue, Library, LibraryTrack, playback_session::RestoredQueue, sync_workflow::Mode,
};

use account::Account;
pub use account::{DEFAULT_SERVER, SignIn, check_credentials, check_password, saved_server};
use api::{Api, ApiError};
pub use engine::Preferences;
use engine::{Engine, Outcome, Progress, SyncError};

use crate::{
    Desktop, Transition, http::worker, labels, library::local_path, secrets::Secrets,
    settings::Settings,
};

/// Lets the window and the library come up first.
const START_DELAY: Duration = Duration::from_secs(5);
const PERIOD: Duration = Duration::from_secs(60 * 60);
/// Edits come in bursts, so one upload waits for the burst to end.
const SETTLE: Duration = Duration::from_secs(5 * 60);
/// How often a run's progress is drawn.
const FRAME: Duration = Duration::from_millis(100);

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Stage {
    Loading,
    SignedOut,
    /// Signed in, but how this device joins the cloud is not decided yet.
    Joining,
    /// Another device replaced the cloud data.
    Paused,
    Ready,
}

/// What the cloud and this device hold, for the settings page.
#[derive(Clone, Copy, Default)]
pub struct Overview {
    pub used: u64,
    pub quota: u64,
    /// Nothing was ever uploaded, so there is nothing to join.
    pub cloud_empty: bool,
    pub plays_here: i64,
    pub plays_elsewhere: i64,
}

pub struct Sync {
    account: Option<Arc<Account>>,
    loading: bool,
    pub preferences: Preferences,
    pub overview: Option<Overview>,
    pub progress: Option<Progress>,
    pub error: Option<String>,
    /// A run that was asked for while another one was going, and whether by hand.
    queued: Option<bool>,
    running: Option<Task<()>>,
    settling: Option<Task<()>>,
    last_run: Option<Instant>,
    /// The cloud queue as it was taken over here, which is not worth uploading again.
    adopted: Option<CurrentQueue>,
    /// An account change in progress, which a run must not overlap.
    pub busy: bool,
    /// Shown once after signing up, never stored.
    pub recovery_key: Option<String>,
    pub password_changed: bool,
    secrets: Secrets,
    window: AnyWindowHandle,
}

impl Sync {
    pub fn new(settings: &Settings, window: &Window, cx: &gpui::App) -> Self {
        engine::restore_clock(settings);
        Self {
            account: None,
            loading: true,
            preferences: Preferences::read(settings),
            overview: None,
            progress: None,
            error: None,
            queued: None,
            running: None,
            settling: None,
            last_run: None,
            adopted: None,
            busy: false,
            recovery_key: None,
            password_changed: false,
            secrets: Secrets::new(cx),
            window: window.window_handle(),
        }
    }

    pub fn stage(&self) -> Stage {
        match &self.account {
            None if self.loading => Stage::Loading,
            None => Stage::SignedOut,
            Some(_) if self.preferences.paused => Stage::Paused,
            Some(_) if !self.preferences.ready => Stage::Joining,
            Some(_) => Stage::Ready,
        }
    }

    pub fn username(&self) -> &str {
        self.account
            .as_ref()
            .map_or("", |account| &account.username)
    }

    pub fn server(&self) -> &str {
        self.account.as_ref().map_or("", |account| &account.server)
    }

    pub fn running(&self) -> bool {
        self.running.is_some()
    }

    pub fn queued(&self) -> bool {
        self.queued.is_some()
    }

    /// Whether accounts and data can be changed now.
    pub fn idle(&self) -> bool {
        self.running.is_none() && !self.busy
    }

    fn automatic(&self) -> bool {
        self.stage() == Stage::Ready && self.preferences.automatic
    }
}

/// What a server says about itself, in one line.
pub fn describe_server(address: String) -> impl Future<Output = Result<String, String>> {
    worker(move || {
        let info = Api::new(&address, None, None)
            .and_then(|api| api.info())
            .map_err(|error| error.message)?;
        let line = if info.registration_open {
            labels::SYNC_SERVER_INFO
        } else {
            labels::SYNC_SERVER_INFO_CLOSED
        };
        Ok(line
            .replace("{name}", &info.name)
            .replace("{version}", &info.version.to_string()))
    })
}

impl Desktop {
    pub fn start_sync(&mut self, cx: &mut Context<Self>) {
        let secrets = self.sync.secrets.clone();
        cx.spawn(async move |this, cx| {
            let loaded =
                worker(move || Account::load(&secrets).map_err(|error| error.message)).await;
            let _ = this.update(cx, |this, cx| {
                this.sync.loading = false;
                // Signing in may have been quicker than a locked keychain.
                if this.sync.account.is_none() {
                    match loaded {
                        Ok(account) => this.sync.account = account.map(Arc::new),
                        Err(error) => this.sync.error = Some(error),
                    }
                }
                this.load_sync_overview(cx);
                cx.notify();
            });
            Timer::after(START_DELAY).await;
            loop {
                let Ok(()) = this.update(cx, |this, cx| this.sync_quietly(cx)) else {
                    return;
                };
                Timer::after(PERIOD).await;
            }
        })
        .detach();
    }

    fn sync_quietly(&mut self, cx: &mut Context<Self>) {
        if self.sync.automatic() {
            self.run_sync(Mode::Sync, false, cx);
        }
    }

    /// Catches up when the window comes back after a while.
    pub fn sync_on_focus(&mut self, cx: &mut Context<Self>) {
        if self
            .sync
            .last_run
            .is_some_and(|last| last.elapsed() >= PERIOD)
        {
            self.sync_quietly(cx);
        }
    }

    /// Something that syncs was changed here.
    pub fn sync_changed(&mut self, cx: &mut Context<Self>) {
        if !self.sync.automatic() {
            return;
        }
        self.sync.settling = Some(cx.spawn(async move |this, cx| {
            Timer::after(SETTLE).await;
            let _ = this.update(cx, |this, cx| {
                this.sync.settling = None;
                this.sync_quietly(cx);
            });
        }));
    }

    /// Runs one sync. One asked for meanwhile follows it.
    pub fn run_sync(&mut self, mode: Mode, manual: bool, cx: &mut Context<Self>) {
        let Some(account) = self.sync.account.clone() else {
            return;
        };
        if !self.sync.idle() {
            if matches!(mode, Mode::Sync) {
                self.sync.queued = Some(manual || self.sync.queued == Some(true));
            }
            cx.notify();
            return;
        }
        let Some(directory) = self.saved_directory.clone() else {
            return;
        };
        self.sync.settling = None;
        self.sync.error = None;
        self.sync.last_run = Some(Instant::now());
        let queue = self.queue_to_share();
        let (sender, mut progress) = tokio::sync::watch::channel(None);
        let run = worker(move || {
            Ok((|| {
                let device_id = Settings::load()?.ensure_device_id()?;
                if let Some(queue) = queue {
                    Library::open_local(&directory)?.save_current_queue(&queue)?;
                }
                Engine {
                    account: &account,
                    directory,
                    device_id,
                    manual,
                    report: &|progress| {
                        let _ = sender.send(Some(progress));
                    },
                }
                .run(mode)
            })())
        });
        let run = cx.background_spawn(run);
        let drawing = cx.spawn(async move |this, cx| {
            while progress.changed().await.is_ok() {
                let latest = *progress.borrow_and_update();
                let shown = this.update(cx, |this, cx| {
                    this.sync.progress = latest;
                    cx.notify();
                });
                if shown.is_err() {
                    return;
                }
                Timer::after(FRAME).await;
            }
        });
        self.sync.running = Some(cx.spawn(async move |this, cx| {
            let result = run.await.unwrap_or_else(|error| Err(error.into()));
            drop(drawing);
            // Reloading would be refused while something else reads the library.
            while this
                .read_with(cx, |this, _| this.loading_library)
                .unwrap_or(false)
            {
                Timer::after(FRAME).await;
            }
            let Ok(window) = this.read_with(cx, |this, _| this.sync.window) else {
                return;
            };
            let _ = window.update(cx, |_, window, cx| {
                this.update(cx, |this, cx| this.sync_finished(result, window, cx))
            });
        }));
        cx.notify();
    }

    fn sync_finished(
        &mut self,
        result: Result<Outcome, SyncError>,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        self.sync.running = None;
        self.sync.progress = None;
        let settings = Settings::load();
        if let Ok(settings) = &settings {
            self.sync.preferences = Preferences::read(settings);
        }
        match result {
            Ok(outcome) => {
                if let Ok(settings) = &settings {
                    self.adopt_transitions(settings.transitions(), window, cx);
                }
                if let Some(queue) = outcome.queue {
                    self.adopt_queue(queue, window, cx);
                }
                if outcome.changed {
                    self.refresh(cx);
                }
            }
            // The page explains this one by itself.
            Err(SyncError::EpochChanged) => {}
            Err(SyncError::Api(error)) => {
                self.sync.error = Some(error.message);
                // Records are merged one page at a time, so some may be in already.
                self.refresh(cx);
            }
        }
        self.load_sync_overview(cx);
        if let Some(manual) = self.sync.queued.take()
            && self.sync.error.is_none()
        {
            self.run_sync(Mode::Sync, manual, cx);
        }
        cx.notify();
    }

    /// The live queue, unless it is still the one that was restored.
    fn queue_to_share(&self) -> Option<CurrentQueue> {
        let playback = &self.playback;
        let current = playback.current?;
        if self.checkpoint_at.is_none() || playback.external_queue {
            return None;
        }
        let queue = shared_queue(
            &playback.queue,
            current,
            playback.position().as_millis() as u64,
        );
        (self.sync.adopted.as_ref() != Some(&queue)).then_some(queue)
    }

    /// Swaps in the queue of another device, playing on if something was playing.
    fn adopt_queue(&mut self, queue: CurrentQueue, window: &mut Window, cx: &mut Context<Self>) {
        let tracks: Vec<_> = {
            let known: std::collections::HashMap<_, _> = self
                .saved
                .tracks
                .iter()
                .filter(|track| local_path(&track.path).is_some())
                .map(|track| (track.filename.as_str(), track))
                .collect();
            queue
                .filenames
                .iter()
                .filter_map(|name| known.get(name.as_str()).map(|&track| track.clone()))
                .collect()
        };
        if tracks.is_empty() {
            return;
        }
        let found = tracks
            .iter()
            .position(|track| Some(&track.filename) == queue.current.as_ref());
        let index = found.unwrap_or_default();
        let position = found.map_or(Duration::ZERO, |_| Duration::from_millis(queue.position_ms));
        self.sync.adopted = Some(shared_queue(&tracks, index, position.as_millis() as u64));
        self.shuffle.starting = None;
        self.shuffle.reordering = None;
        let playing = self.playback.playing();
        if let Some(stats) = &mut self.playback.stats {
            let position = self.playback.audio.position();
            stats.finish(Instant::now(), Some("stop"), Some(position));
        }
        self.playback.unload();
        self.playback.external_queue = false;
        self.playback.restore(RestoredQueue {
            tracks,
            index,
            position,
            smart_shuffle: false,
            snapshot_id: None,
        });
        self.history_log.current = None;
        if playing {
            let how = Transition::manual("jump", None);
            self.play_at(index, self.playback.resume_position, how, window, cx);
        }
        self.seek_needs_sync = true;
        self.checkpoint(cx);
        self.sync_lyrics(true, cx);
    }

    fn load_sync_overview(&mut self, cx: &mut Context<Self>) {
        let Some(account) = self.sync.account.clone() else {
            return;
        };
        let directory = self.saved_directory.clone();
        cx.spawn(async move |this, cx| {
            let loaded = {
                let account = account.clone();
                worker(move || {
                    let cloud = account.api.state().map_err(|error| error.message)?;
                    let directory = directory.map_or_else(crate::library::library_directory, Ok)?;
                    let device_id = Settings::load()?.ensure_device_id()?;
                    let (here, elsewhere) =
                        Library::open_local(&directory)?.play_counts(&device_id)?;
                    Ok(Overview {
                        used: cloud.usage.max(0) as u64,
                        quota: cloud.quota.max(0) as u64,
                        cloud_empty: cloud.head == 0 && cloud.snapshot.is_none(),
                        plays_here: here,
                        plays_elsewhere: elsewhere,
                    })
                })
                .await
            };
            let _ = this.update(cx, |this, cx| {
                let current = this.sync.account.as_ref();
                if !current.is_some_and(|current| Arc::ptr_eq(current, &account)) {
                    return;
                }
                match loaded {
                    Ok(overview) => this.sync.overview = Some(overview),
                    // Without this, the page could not say how to go on.
                    Err(error) if this.sync.stage() == Stage::Joining => {
                        this.sync.error = Some(error);
                    }
                    Err(_) => {}
                }
                cx.notify();
            });
        })
        .detach();
    }

    pub fn set_automatic_sync(&mut self, enabled: bool, cx: &mut Context<Self>) {
        self.save_sync_preference(Preferences::save_automatic(enabled), cx);
        if enabled {
            self.sync_quietly(cx);
        } else {
            self.sync.settling = None;
        }
    }

    pub fn set_prefer_cloud_queue(&mut self, prefer: bool, cx: &mut Context<Self>) {
        self.save_sync_preference(Preferences::save_prefer_cloud_queue(prefer), cx);
    }

    pub fn set_sync_category(&mut self, category: &str, enabled: bool, cx: &mut Context<Self>) {
        self.save_sync_preference(Preferences::save_category(category, enabled), cx);
        if enabled {
            self.sync_quietly(cx);
        }
    }

    fn save_sync_preference(&mut self, saved: Result<(), String>, cx: &mut Context<Self>) {
        self.settings_error = saved
            .and_then(|()| Settings::load())
            .map(|settings| self.sync.preferences = Preferences::read(&settings))
            .err()
            .map(|error| format!("{} {error}", labels::SETTINGS_ERROR));
        cx.notify();
    }

    /// Signs in; `done` hears why it did not work.
    pub fn sign_in_to_sync(
        &mut self,
        mode: SignIn,
        server: String,
        username: String,
        password: String,
        done: impl FnOnce(Option<String>, &mut Context<Self>) + 'static,
        cx: &mut Context<Self>,
    ) {
        if !self.sync.idle() {
            return;
        }
        let creating = matches!(mode, SignIn::Create);
        let secrets = self.sync.secrets.clone();
        self.change_account(
            move || {
                let (account, recovery) =
                    Account::sign_in(mode, &server, &username, &password, &secrets)?;
                // Whatever an earlier account left behind says nothing about this one.
                Preferences::forget_engine()?;
                Ok((account, recovery))
            },
            move |this, result, cx| {
                let error = match result {
                    Ok((account, recovery)) => {
                        this.sync.account = Some(Arc::new(account));
                        this.sync.recovery_key = recovery;
                        this.sync.overview = None;
                        this.sync.error = None;
                        this.load_sync_overview(cx);
                        None
                    }
                    Err(error) if error.status == 409 && creating => {
                        Some(labels::SYNC_USERNAME_TAKEN.to_owned())
                    }
                    Err(error) => Some(error.message),
                };
                done(error, cx);
            },
            cx,
        );
    }

    pub fn log_out_of_sync(&mut self, cx: &mut Context<Self>) -> bool {
        self.leave_account(|account| account.log_out(), |_, _| {}, cx)
    }

    pub fn delete_sync_account(
        &mut self,
        password: String,
        done: impl FnOnce(Option<String>, &mut Context<Self>) + 'static,
        cx: &mut Context<Self>,
    ) {
        self.leave_account(move |account| account.delete(&password), done, cx);
    }

    fn leave_account(
        &mut self,
        leave: impl FnOnce(&Account) -> Result<(), ApiError> + Send + 'static,
        done: impl FnOnce(Option<String>, &mut Context<Self>) + 'static,
        cx: &mut Context<Self>,
    ) -> bool {
        let Some(account) = self.sync.account.clone().filter(|_| self.sync.idle()) else {
            return false;
        };
        self.change_account(
            move || {
                leave(&account)?;
                Ok(Preferences::forget_engine()?)
            },
            |this, result, cx| {
                let error = result.err().map(|error| error.message);
                if error.is_none() {
                    this.sync.account = None;
                    this.sync.overview = None;
                    this.sync.error = None;
                    this.sync.queued = None;
                    this.sync.settling = None;
                } else {
                    this.sync.error.clone_from(&error);
                }
                done(error, cx);
            },
            cx,
        );
        true
    }

    pub fn change_sync_password(
        &mut self,
        current: String,
        next: String,
        done: impl FnOnce(Option<String>, &mut Context<Self>) + 'static,
        cx: &mut Context<Self>,
    ) {
        let Some(account) = self.sync.account.clone().filter(|_| self.sync.idle()) else {
            return;
        };
        self.change_account(
            move || account.change_password(&current, &next),
            |this, result, cx| {
                this.sync.password_changed = result.is_ok();
                done(result.err().map(|error| error.message), cx);
            },
            cx,
        );
    }

    pub fn replace_recovery_key(
        &mut self,
        password: String,
        done: impl FnOnce(Option<String>, &mut Context<Self>) + 'static,
        cx: &mut Context<Self>,
    ) {
        let Some(account) = self.sync.account.clone().filter(|_| self.sync.idle()) else {
            return;
        };
        self.change_account(
            move || account.replace_recovery_key(&password),
            |this, result, cx| {
                let error = match result {
                    Ok(key) => {
                        this.sync.recovery_key = Some(key);
                        None
                    }
                    Err(error) => Some(error.message),
                };
                done(error, cx);
            },
            cx,
        );
    }

    fn change_account<T: Send + 'static>(
        &mut self,
        change: impl FnOnce() -> Result<T, ApiError> + Send + 'static,
        apply: impl FnOnce(&mut Self, Result<T, ApiError>, &mut Context<Self>) + 'static,
        cx: &mut Context<Self>,
    ) {
        self.sync.busy = true;
        cx.notify();
        cx.spawn(async move |this, cx| {
            let result = worker(move || Ok(change()))
                .await
                .unwrap_or_else(|error| Err(error.into()));
            let _ = this.update(cx, |this, cx| {
                this.sync.busy = false;
                if let Ok(settings) = Settings::load() {
                    this.sync.preferences = Preferences::read(&settings);
                }
                apply(this, result, cx);
                cx.notify();
            });
        })
        .detach();
    }
}

fn shared_queue(tracks: &[LibraryTrack], index: usize, position_ms: u64) -> CurrentQueue {
    CurrentQueue {
        filenames: tracks.iter().map(|track| track.filename.clone()).collect(),
        current: tracks.get(index).map(|track| track.filename.clone()),
        position_ms,
    }
}
