//! Past queues and past listens, read from and written to the shared library.

use std::{
    collections::HashMap,
    path::Path,
    sync::{Arc, Mutex, PoisonError},
    time::SystemTime,
};

use gpui::{Context, Task, Window};
use wispie_core::{
    Library, LibraryTrack, LocalMoment, PastListen, QueueSnapshot,
    playback_session::follow_with_tracks,
};

use crate::{
    Desktop, Page, labels,
    library::{Catalog, title},
    settings::Settings,
};

/// Listens shown on the history page.
const LISTENS: usize = 1000;

type Write = Box<dyn FnOnce(&mut Library) -> Result<(), String> + Send>;

/// Stores filenames under a queue's id and the playlist it came from.
type QueueWrite = fn(&mut Library, &str, Option<&str>, &[String]) -> Result<(), String>;

/// Changes not yet in the database, oldest first. Whoever holds the lock applies them all, so
/// they land in order and a read behind them always sees them.
type Pending = Arc<Mutex<Vec<Write>>>;

pub struct PastQueue {
    pub id: String,
    pub title: String,
    pub count: usize,
    pub started: LocalMoment,
    playlist: Option<String>,
    filenames: Vec<String>,
}

/// One line of the history page.
pub enum HistoryRow {
    Day(LocalMoment),
    Listen {
        listen: PastListen,
        /// Missing when the song has left the library.
        track: Option<Box<LibraryTrack>>,
    },
}

#[derive(Default)]
pub struct History {
    /// Prefixes queue ids, which keeps them unique across synced devices.
    device: String,
    /// The history entry the live queue is saved under.
    pub current: Option<String>,
    /// The playlist the live queue was started from.
    playlist: Option<String>,
    pending: Pending,
    /// The queue panel shows past queues instead of what is up next.
    pub shown: bool,
    pub queues: Vec<PastQueue>,
    loading_queues: Option<Task<()>>,
    /// `None` until the first read.
    pub listens: Option<Vec<HistoryRow>>,
    loading_listens: Option<Task<()>>,
}

impl History {
    pub fn new(settings: &Settings) -> Self {
        Self {
            device: settings.ensure_device_id().unwrap_or_default(),
            ..Self::default()
        }
    }

    fn new_id(&self) -> String {
        let micros = SystemTime::now()
            .duration_since(SystemTime::UNIX_EPOCH)
            .unwrap_or_default()
            .as_micros();
        format!("{}-{micros}", self.device)
    }

    /// Applies what is pending here and now, for when the app closes.
    pub fn flush(&self, directory: &Path) {
        if let Err(error) = apply(directory, &self.pending) {
            eprintln!("{} {error}", labels::HISTORY_SAVE_ERROR);
        }
    }
}

fn apply(directory: &Path, pending: &Pending) -> Result<(), String> {
    let mut pending = pending.lock().unwrap_or_else(PoisonError::into_inner);
    if pending.is_empty() {
        return Ok(());
    }
    let mut library = Library::open_local(directory)?;
    pending
        .drain(..)
        .map(|write| write(&mut library))
        .fold(Ok(()), Result::and)
}

fn by_filename(catalog: &Catalog) -> HashMap<&str, &LibraryTrack> {
    catalog
        .all_tracks
        .iter()
        .map(|&index| &catalog.tracks[index])
        .map(|track| (track.filename.as_str(), track))
        .collect()
}

/// Names each queue after itself, its playlist, or its first track. Queues with nothing left in
/// the library are dropped.
fn past_queues(catalog: &Catalog, snapshots: Vec<QueueSnapshot>) -> Vec<PastQueue> {
    let tracks = by_filename(catalog);
    snapshots
        .into_iter()
        .filter_map(|snapshot| {
            let mut found = snapshot
                .filenames
                .iter()
                .filter_map(|name| tracks.get(name.as_str()));
            let first = found.next()?;
            let count = 1 + found.count();
            let playlist = snapshot.playlist.as_ref().and_then(|id| {
                let playlist = catalog.playlists.iter().find(|list| &list.id == id)?;
                Some(playlist.name.clone())
            });
            Some(PastQueue {
                id: snapshot.id,
                title: snapshot
                    .name
                    .or(playlist)
                    .unwrap_or_else(|| title(first).to_owned()),
                count,
                started: snapshot.started,
                playlist: snapshot.playlist,
                filenames: snapshot.filenames,
            })
        })
        .collect()
}

fn history_rows(catalog: &Catalog, listens: Vec<PastListen>) -> Vec<HistoryRow> {
    let tracks = by_filename(catalog);
    let mut rows = Vec::with_capacity(listens.len());
    let mut day = None;
    for listen in listens {
        if day.as_ref() != Some(&listen.at.date) {
            day = Some(listen.at.date.clone());
            rows.push(HistoryRow::Day(listen.at.clone()));
        }
        let track = tracks
            .get(listen.filename.as_str())
            .map(|&track| Box::new(track.clone()));
        rows.push(HistoryRow::Listen { listen, track });
    }
    rows
}

impl Desktop {
    /// The playlist a queue started from this page belongs to.
    pub fn page_playlist(&self) -> Option<String> {
        match &self.page {
            Page::Playlist(id) => Some(id.clone()),
            _ => None,
        }
    }

    /// Saves the live queue as a new entry; call it when a queue starts.
    pub fn remember_queue(&mut self, playlist: Option<String>, cx: &mut Context<Self>) {
        // A browsed folder's files are not in the library, so its queue could not be reopened.
        let kept = !self.playback.external_queue && !self.history_log.device.is_empty();
        self.history_log.current = kept.then(|| self.history_log.new_id());
        self.history_log.playlist = playlist;
        self.write_queue(Library::save_queue, cx);
    }

    /// Keeps the live queue's entry in step after an edit.
    pub fn remember_queue_edit(&mut self, cx: &mut Context<Self>) {
        self.write_queue(Library::update_queue, cx);
    }

    fn write_queue(&mut self, write: QueueWrite, cx: &mut Context<Self>) {
        let Some(id) = self.history_log.current.clone() else {
            return;
        };
        let playlist = self.history_log.playlist.clone();
        let queue = self.playback.queue.clone();
        self.write_history(
            move |library| {
                let filenames: Vec<_> = queue.iter().map(|track| track.filename.clone()).collect();
                write(library, &id, playlist.as_deref(), &filenames)
            },
            cx,
        );
    }

    fn write_history(
        &mut self,
        write: impl FnOnce(&mut Library) -> Result<(), String> + Send + 'static,
        cx: &mut Context<Self>,
    ) {
        let Some(directory) = self.saved_directory.clone() else {
            return;
        };
        let pending = self.history_log.pending.clone();
        pending
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .push(Box::new(write));
        if self.history_log.shown {
            self.load_queues(cx);
            return;
        }
        cx.background_executor()
            .spawn(async move {
                if let Err(error) = apply(&directory, &pending) {
                    eprintln!("{} {error}", labels::HISTORY_SAVE_ERROR);
                }
            })
            .detach();
    }

    pub fn toggle_queue_history(&mut self, cx: &mut Context<Self>) {
        self.history_log.shown = !self.history_log.shown;
        if self.history_log.shown {
            self.load_queues(cx);
        }
        cx.notify();
    }

    pub fn load_queues(&mut self, cx: &mut Context<Self>) {
        let Some(directory) = self.saved_directory.clone() else {
            return;
        };
        let pending = self.history_log.pending.clone();
        let read = cx.background_executor().spawn(async move {
            apply(&directory, &pending)?;
            Library::open_local(&directory)?.queue_history()
        });
        self.history_log.loading_queues = Some(cx.spawn(async move |this, cx| {
            let result = read.await;
            let _ = this.update(cx, |this, cx| {
                this.history_log.loading_queues = None;
                match result {
                    Ok(queues) => this.history_log.queues = past_queues(&this.saved, queues),
                    Err(error) => this.history_failed(error),
                }
                cx.notify();
            });
        }));
    }

    pub fn load_listens(&mut self, cx: &mut Context<Self>) {
        let Some(directory) = self.saved_directory.clone() else {
            return;
        };
        let read = cx
            .background_executor()
            .spawn(async move { Library::open_local(&directory)?.play_history(LISTENS) });
        self.history_log.loading_listens = Some(cx.spawn(async move |this, cx| {
            let result = read.await;
            let _ = this.update(cx, |this, cx| {
                this.history_log.loading_listens = None;
                match result {
                    Ok(listens) => {
                        this.history_log.listens = Some(history_rows(&this.saved, listens));
                    }
                    Err(error) => this.history_failed(error),
                }
                cx.notify();
            });
        }));
    }

    fn history_failed(&mut self, error: String) {
        self.library_error = Some(format!("{} {error}", labels::HISTORY_ERROR));
    }

    /// What is left of a past queue, with the playlist it came from.
    fn past_queue(&self, id: &str) -> Option<(Vec<LibraryTrack>, Option<String>)> {
        let queue = self
            .history_log
            .queues
            .iter()
            .find(|queue| queue.id == id)?;
        let tracks = by_filename(&self.saved);
        let tracks: Vec<_> = queue
            .filenames
            .iter()
            .filter_map(|name| tracks.get(name.as_str()))
            .map(|&track| track.clone())
            .collect();
        (!tracks.is_empty()).then(|| (tracks, queue.playlist.clone()))
    }

    pub fn play_past_queue(&mut self, id: &str, window: &mut Window, cx: &mut Context<Self>) {
        if let Some((tracks, playlist)) = self.past_queue(id) {
            self.history_log.shown = false;
            self.play_queue(tracks.into(), 0, false, "history", playlist, window, cx);
        }
    }

    /// Puts a past queue in place of what is up next.
    pub fn follow_with_past_queue(
        &mut self,
        id: &str,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        if self.playback.current.is_none() || self.playback.external_queue {
            self.play_past_queue(id, window, cx);
            return;
        }
        if let Some((tracks, _)) = self.past_queue(id) {
            self.history_log.shown = false;
            let queue = follow_with_tracks(&self.playback.queue, self.playback.current, &tracks);
            self.edit_upcoming(Some(queue), cx);
        }
    }

    pub fn delete_past_queue(&mut self, id: String, cx: &mut Context<Self>) {
        self.history_log.queues.retain(|queue| queue.id != id);
        self.write_history(move |library| library.delete_queue(&id), cx);
        cx.notify();
    }

    pub fn clear_past_queues(&mut self, cx: &mut Context<Self>) {
        self.history_log.queues.clear();
        self.write_history(Library::clear_queue_history, cx);
        cx.notify();
    }
}
