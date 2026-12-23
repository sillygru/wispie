//! Carrying edited tags into the library and queue, and looking tags up online.

use std::{path::PathBuf, sync::Arc, time::Duration};

use gpui::{AppContext, Context};
use serde_json::Value;
use wispie_core::{
    Library, LibraryTrack,
    lyrics_online::choice_path,
    song_edit::{
        MetadataMatch, MetadataProvider, MetadataRequest, SongEdit, SongEditError, search_metadata,
    },
};

use crate::{
    Desktop, Page,
    http::{Http, describe, http},
    labels,
    library::local_path,
    lyrics_search::UNIFIED_API,
    settings::support_directory,
};

const ITUNES: &str = "https://itunes.apple.com";
const DEEZER: &str = "https://api.deezer.com";
const REQUEST_TIMEOUT: Duration = Duration::from_secs(8);
const COVER_TIMEOUT: Duration = Duration::from_secs(20);
const MAX_COVER_BYTES: usize = 20 * 1024 * 1024;

pub type EditResult = Result<LibraryTrack, SongEditError>;

/// Tracks matching a title and artist. Blocks, so call it from a network worker.
pub fn search(title: &str, artist: &str) -> Result<Vec<MetadataMatch>, String> {
    search_metadata(title, artist, &fetch)
}

fn fetch(request: &MetadataRequest) -> Result<Option<Value>, String> {
    let Http { runtime, client } = http()?;
    let base = match request.provider {
        MetadataProvider::MusicUtils => UNIFIED_API,
        MetadataProvider::Itunes => ITUNES,
        MetadataProvider::Deezer => DEEZER,
    };
    let call = client
        .get(format!("{base}{}", request.path))
        .timeout(REQUEST_TIMEOUT)
        .header("Accept", "application/json")
        .query(&request.params);
    runtime.block_on(async {
        let response = call.send().await.map_err(describe)?;
        if response.status() == reqwest::StatusCode::NOT_FOUND {
            return Ok(None);
        }
        let body = response
            .error_for_status()
            .map_err(describe)?
            .bytes()
            .await
            .map_err(describe)?;
        serde_json::from_slice(&body)
            .map(Some)
            .map_err(|error| error.to_string())
    })
}

/// Downloads a cover. Blocks, so call it from a network worker.
pub fn download_cover(url: &str) -> Result<Vec<u8>, String> {
    let Http { runtime, client } = http()?;
    let call = client.get(url).timeout(COVER_TIMEOUT);
    runtime.block_on(async {
        let mut response = call
            .send()
            .await
            .and_then(reqwest::Response::error_for_status)
            .map_err(describe)?;
        let mut body = Vec::new();
        while let Some(chunk) = response.chunk().await.map_err(describe)? {
            if body.len() + chunk.len() > MAX_COVER_BYTES {
                return Err(labels::METADATA_COVER_ERROR.to_owned());
            }
            body.extend_from_slice(&chunk);
        }
        Ok(body)
    })
}

impl Desktop {
    /// Writes an edit to the song's file. `None` while the library is busy with something else.
    /// The edit still finishes when the receiver is gone; its error then shows on the page.
    pub fn edit_song(
        &mut self,
        track: LibraryTrack,
        path: PathBuf,
        edit: SongEdit,
        cx: &mut Context<Self>,
    ) -> Option<tokio::sync::oneshot::Receiver<EditResult>> {
        if !self.can_edit_library() {
            return None;
        }
        let directory = self.saved_directory.clone()?;
        let others: Vec<LibraryTrack> = self
            .saved
            .tracks
            .iter()
            .filter(|other| local_path(&other.path).as_ref() != Some(&path))
            .cloned()
            .collect();
        self.loading_library = true;
        self.library_error = None;
        cx.notify();

        let before = track.clone();
        let write = cx.background_spawn(async move {
            let stem = path.file_stem().and_then(|stem| stem.to_str());
            if stem != Some(edit.stem.trim()) {
                let extension = path.extension().and_then(|extension| extension.to_str());
                let renamed = extension.map_or_else(
                    || edit.stem.trim().to_owned(),
                    |extension| format!("{}.{extension}", edit.stem.trim()),
                );
                // Songs browsed from a folder are not in the database the core checks, and two
                // files sharing a name also share the data a rename would take along.
                if others
                    .iter()
                    .any(|other| other.filename == renamed || other.filename == track.filename)
                {
                    return Err(SongEditError::FilenameTaken);
                }
            }
            let updated = Library::open_local(&directory)?.edit_song(&track, &path, &edit)?;
            if updated.filename != track.filename
                && let Some(support) = support_directory()
            {
                let _ = std::fs::rename(
                    choice_path(&support, &track.filename),
                    choice_path(&support, &updated.filename),
                );
            }
            Ok(updated)
        });
        let (sender, receiver) = tokio::sync::oneshot::channel();
        cx.spawn(async move |this, cx| {
            let result = write.await;
            let _ = this.update(cx, |this, cx| {
                this.loading_library = false;
                if let Ok(updated) = &result {
                    this.song_edited(&before, updated, cx);
                }
                if let Err(Err(SongEditError::Failed(error))) = sender.send(result) {
                    this.library_error = Some(format!("{} {error}", labels::METADATA_SAVE_ERROR));
                }
                cx.notify();
            });
        })
        .detach();
        Some(receiver)
    }

    fn song_edited(
        &mut self,
        before: &LibraryTrack,
        updated: &LibraryTrack,
        cx: &mut Context<Self>,
    ) {
        let playback = &mut self.playback;
        if playback.queue.iter().any(|track| track.path == before.path) {
            playback.queue = playback
                .queue
                .iter()
                .map(|track| {
                    if track.path == before.path {
                        updated.clone()
                    } else {
                        track.clone()
                    }
                })
                .collect::<Arc<[_]>>();
        }
        if before.filename != updated.filename {
            if let Some(origin) = playback.track_origins.remove(&before.filename) {
                playback
                    .track_origins
                    .insert(updated.filename.clone(), origin);
            }
            if let Some(stats) = &mut playback.stats {
                stats.rename(&before.filename, &updated.filename);
            }
            // The selection holds paths, and this one is gone.
            self.clear_selection(cx);
            self.remember_queue_edit(cx);
        }
        self.checkpoint(cx);
        self.sync_changed(cx);
        self.load_library(None, cx);
        if self.page == Page::Folder
            && let Some((path, _)) = &self.folder
        {
            self.scan_folder(path.clone(), cx);
        }
    }
}
