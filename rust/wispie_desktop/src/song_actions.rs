use std::{
    collections::HashMap,
    path::{Path, PathBuf},
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};

use gpui::{AppContext, Context, ScrollStrategy, Window};
use wispie_core::{
    Library, LibraryList, LibraryTrack, MixLabel, MixRequest, Recommendation,
    playback_session::{
        RestoredQueue, clear_local_upcoming, jump_local_track, move_local_track,
        move_local_track_to_top, queue_local_track, remove_local_track,
    },
};

use crate::{Desktop, Transition, labels, library::local_path};

impl Desktop {
    pub fn queue_track(
        &mut self,
        track: LibraryTrack,
        play_next: bool,
        external: bool,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        self.shuffle.starting = None;
        self.shuffle.reordering = None;
        let origin = if play_next {
            "play_next"
        } else {
            "add_to_queue"
        };
        self.playback
            .track_origins
            .insert(track.filename.clone(), origin);
        let queue = queue_local_track(
            &self.playback.queue,
            self.playback.current,
            track,
            play_next,
            &self.saved.merged,
        );
        let previous = std::mem::replace(&mut self.playback.queue, queue.into());
        if self.playback.current.is_none() {
            let previous_external = std::mem::replace(&mut self.playback.external_queue, external);
            let how = Transition::manual("tap", None);
            self.play_at(0, Duration::ZERO, how, window, cx);
            if self.playback.current.is_none() {
                self.playback.queue = previous;
                self.playback.external_queue = previous_external;
            } else {
                self.remember_queue(None, cx);
            }
        } else {
            self.queue_scroll.scroll_to_item(0, ScrollStrategy::Top);
            self.remember_queue_edit(cx);
            self.checkpoint(cx);
            cx.notify();
        }
    }

    pub fn move_queue_track(&mut self, from: usize, to: usize, cx: &mut Context<Self>) {
        // Dropping onto a lower row lands the track below it, onto a higher row above it.
        let to = if from < to { to + 1 } else { to };
        let queue = move_local_track(&self.playback.queue, self.playback.current, from, to);
        self.edit_upcoming(queue, cx);
    }

    pub fn move_queue_track_to_top(&mut self, index: usize, cx: &mut Context<Self>) {
        let queue = move_local_track_to_top(&self.playback.queue, self.playback.current, index);
        self.edit_upcoming(queue, cx);
    }

    /// Plays a queued track now; the tracks it skipped stay upcoming.
    pub fn jump_to_queue_track(
        &mut self,
        index: usize,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        let Some((queue, target)) =
            jump_local_track(&self.playback.queue, self.playback.current, index)
        else {
            return;
        };
        let previous = std::mem::replace(&mut self.playback.queue, queue.into());
        let how = Transition::manual("jump", Some("jump"));
        if self.play_at(target, Duration::ZERO, how, window, cx) {
            self.shuffle.reordering = None;
            self.remember_queue_edit(cx);
        } else {
            self.playback.queue = previous;
            cx.notify();
        }
    }

    pub fn clear_upcoming(&mut self, cx: &mut Context<Self>) {
        let queue = clear_local_upcoming(&self.playback.queue, self.playback.current);
        self.edit_upcoming(queue, cx);
    }

    pub fn remove_queue_track(&mut self, index: usize, cx: &mut Context<Self>) {
        let queue = remove_local_track(&self.playback.queue, self.playback.current, index);
        self.edit_upcoming(queue, cx);
    }

    pub fn edit_upcoming(&mut self, queue: Option<Vec<LibraryTrack>>, cx: &mut Context<Self>) {
        let Some(queue) = queue else {
            return;
        };
        self.shuffle.starting = None;
        self.shuffle.reordering = None;
        self.playback.queue = queue.into();
        self.remember_queue_edit(cx);
        self.checkpoint(cx);
        cx.notify();
    }

    pub fn update_song_list(
        &mut self,
        list: LibraryList,
        filename: String,
        present: bool,
        cx: &mut Context<Self>,
    ) -> bool {
        let written_filename = filename.clone();
        let error = match list {
            LibraryList::Favorites => labels::FAVORITE_ERROR,
            _ => labels::SONG_ACTION_ERROR,
        };
        self.write_library(
            error,
            move |library| match list {
                LibraryList::Favorites => library.set_favorite(&written_filename, present),
                _ => library.set_list_item(list, &written_filename, present),
            },
            move |app, (), _| {
                let names = match list {
                    LibraryList::Favorites => &mut app.saved.favorites,
                    LibraryList::SuggestLess => &mut app.saved.suggest_less,
                    LibraryList::Hidden => &mut app.saved.hidden,
                };
                if present {
                    names.insert(filename.clone());
                } else {
                    names.remove(&filename);
                }
                if present && matches!(list, LibraryList::Hidden) {
                    app.saved.remove_track(&filename);
                }
            },
            cx,
        )
    }

    pub fn add_to_playlist(&mut self, id: String, filename: String, cx: &mut Context<Self>) {
        self.write_library(
            labels::SONG_ACTION_ERROR,
            move |library| {
                library.add_to_playlist(&id, &filename)?;
                library.playlists()
            },
            |app, playlists, _| app.saved.set_playlists(playlists),
            cx,
        );
    }

    pub fn remove_from_playlist(&mut self, id: String, filename: String, cx: &mut Context<Self>) {
        self.write_library(
            labels::SONG_ACTION_ERROR,
            move |library| {
                library.remove_from_playlist(&id, &filename)?;
                library.playlists()
            },
            |app, playlists, _| app.saved.set_playlists(playlists),
            cx,
        );
    }

    pub fn rename_playlist(&mut self, id: String, name: String, cx: &mut Context<Self>) -> bool {
        self.write_library(
            labels::PLAYLIST_ERROR,
            move |library| {
                library.rename_playlist(&id, &name)?;
                library.playlists()
            },
            |app, playlists, _| app.saved.set_playlists(playlists),
            cx,
        )
    }

    pub fn delete_playlist(&mut self, id: String, cx: &mut Context<Self>) -> bool {
        let page = crate::Page::Playlist(id.clone());
        self.write_library(
            labels::PLAYLIST_ERROR,
            move |library| {
                library.delete_playlist(&id)?;
                library.playlists()
            },
            move |app, playlists, _| {
                app.saved.set_playlists(playlists);
                app.history.retain(|visited| visited != &page);
                if app.page == page {
                    app.page = crate::Page::Home;
                    app.page_epoch = app.page_epoch.wrapping_add(1);
                }
            },
            cx,
        )
    }

    pub fn create_playlist(
        &mut self,
        name: String,
        filename: String,
        cx: &mut Context<Self>,
    ) -> bool {
        self.write_library(
            labels::SONG_ACTION_ERROR,
            move |library| {
                library.create_playlist(&name, &filename)?;
                library.playlists()
            },
            |app, playlists, _| app.saved.set_playlists(playlists),
            cx,
        )
    }

    pub fn delete_track(
        &mut self,
        filename: String,
        path: PathBuf,
        cx: &mut Context<Self>,
    ) -> bool {
        let written_filename = filename.clone();
        let deleted_path = path.clone();
        self.write_library(
            labels::SONG_ACTION_ERROR,
            move |library| library.delete_local_file(&written_filename, &path),
            move |app, (), cx| {
                app.remove_deleted_from_queue(&deleted_path, cx);
                app.saved.favorites.remove(&filename);
                app.saved.suggest_less.remove(&filename);
                app.saved.merged.remove(&filename);
                app.saved.remove_track(&filename);
                if let Some((_, folder)) = &mut app.folder {
                    folder.remove_track(&filename);
                }
            },
            cx,
        )
    }

    fn remove_deleted_from_queue(&mut self, path: &Path, cx: &mut Context<Self>) {
        let playback = &mut self.playback;
        let Some(current) = playback.current else {
            return;
        };
        let keep = |track: &LibraryTrack| local_path(&track.path).as_deref() != Some(path);
        let tracks: Vec<_> = playback
            .queue
            .iter()
            .filter(|track| keep(track))
            .cloned()
            .collect();
        if tracks.len() == playback.queue.len() {
            return;
        }
        let index = playback.queue[..current]
            .iter()
            .filter(|track| keep(track))
            .count();
        if keep(&playback.queue[current]) {
            playback.current = Some(index);
            playback.queue = tracks.into();
        } else {
            let position = playback.position();
            if let Some(stats) = &mut playback.stats {
                stats.finish(Instant::now(), Some("stop"), Some(position));
            }
            playback.unload();
            playback.audio.duration = None;
            playback.current = None;
            playback.queue = Default::default();
            playback.resume_position = Duration::ZERO;
            if !tracks.is_empty() {
                playback.restore(RestoredQueue {
                    index: index.min(tracks.len() - 1),
                    tracks,
                    position: Duration::ZERO,
                    smart_shuffle: playback.smart_shuffle,
                    snapshot_id: None,
                });
            }
            self.seek_needs_sync = true;
            self.sync_lyrics(true, cx);
        }
        self.shuffle.starting = None;
        self.shuffle.reordering = None;
        self.queue_scroll.scroll_to_item(0, ScrollStrategy::Top);
        self.checkpoint(cx);
    }

    pub fn can_edit_library(&self) -> bool {
        !self.loading_library && !self.loading_folder && self.saved_directory.is_some()
    }

    /// Builds any recommendation mix that is due, then re-reads every playlist, without the
    /// loading state. The Flutter app writes the same rows, so this also runs on focus.
    pub fn refresh_playlists(&mut self, cx: &mut Context<Self>) {
        if self.loading_library || self.playlists_refresh.is_some() {
            return;
        }
        let Some(directory) = self.saved_directory.clone() else {
            return;
        };
        let familiarity = 1.0 - self.shuffle.settings.discovery_level;
        let read = cx.background_spawn(async move {
            let mut library = Library::open_local(&directory)?;
            // A failed refresh still leaves the saved mixes worth showing.
            let _ = library.refresh_mixes(&MixRequest {
                now: SystemTime::now()
                    .duration_since(UNIX_EPOCH)
                    .unwrap_or_default()
                    .as_secs_f64(),
                force: false,
                playing: None,
                familiarity,
                pool: None,
                labels: mix_labels(),
                hlc: None,
            });
            library.playlists()
        });
        self.playlists_refresh = Some(cx.spawn(async move |entity, cx| {
            let result = read.await;
            let _ = entity.update(cx, |app, cx| {
                app.playlists_refresh = None;
                // A full reload that started meanwhile brings its own copy.
                let Ok(playlists) = result else { return };
                if app.loading_library {
                    return;
                }
                app.saved.set_playlists(playlists);
                if matches!(app.page, crate::Page::Playlist(_)) {
                    app.update_visible(cx);
                }
                cx.notify();
            });
        }));
    }

    fn write_library<T: Send + 'static>(
        &mut self,
        error_label: &'static str,
        write: impl FnOnce(&mut Library) -> Result<T, String> + Send + 'static,
        apply: impl FnOnce(&mut Self, T, &mut Context<Self>) + 'static,
        cx: &mut Context<Self>,
    ) -> bool {
        if !self.can_edit_library() {
            return false;
        }
        let Some(directory) = self.saved_directory.clone() else {
            return false;
        };
        self.loading_library = true;
        self.library_error = None;
        cx.notify();
        let write =
            cx.background_spawn(async move { write(&mut Library::open_local(&directory)?) });
        cx.spawn(async move |entity, cx| {
            let result = write.await;
            let _ = entity.update(cx, |app, cx| {
                app.loading_library = false;
                match result {
                    Ok(value) => apply(app, value, cx),
                    Err(error) => app.library_error = Some(format!("{error_label} {error}")),
                }
                app.update_visible(cx);
            });
        })
        .detach();
        true
    }
}

fn mix_labels() -> HashMap<String, MixLabel> {
    Recommendation::ALL
        .into_iter()
        .map(|kind| {
            let (title, description) = match kind {
                Recommendation::QuickPicks => {
                    (labels::MIX_QUICK_PICKS, labels::MIX_QUICK_PICKS_DESCRIPTION)
                }
                Recommendation::TopHits => (labels::MIX_TOP_HITS, labels::MIX_TOP_HITS_DESCRIPTION),
                Recommendation::FreshFinds => {
                    (labels::MIX_FRESH_FINDS, labels::MIX_FRESH_FINDS_DESCRIPTION)
                }
                Recommendation::ForgottenFavorites => (
                    labels::MIX_FORGOTTEN_FAVORITES,
                    labels::MIX_FORGOTTEN_FAVORITES_DESCRIPTION,
                ),
                Recommendation::QuickRefresh => (
                    labels::MIX_QUICK_REFRESH,
                    labels::MIX_QUICK_REFRESH_DESCRIPTION,
                ),
                Recommendation::ArtistMix => {
                    (labels::MIX_ARTIST_MIX, labels::MIX_ARTIST_MIX_DESCRIPTION)
                }
                Recommendation::OnRepeat => {
                    (labels::MIX_ON_REPEAT, labels::MIX_ON_REPEAT_DESCRIPTION)
                }
                Recommendation::DeepCuts => {
                    (labels::MIX_DEEP_CUTS, labels::MIX_DEEP_CUTS_DESCRIPTION)
                }
                Recommendation::RightNow => {
                    (labels::MIX_RIGHT_NOW, labels::MIX_RIGHT_NOW_DESCRIPTION)
                }
                Recommendation::KeepGoing => {
                    (labels::MIX_KEEP_GOING, labels::MIX_KEEP_GOING_DESCRIPTION)
                }
            };
            (
                kind.id().to_owned(),
                MixLabel {
                    title: title.to_owned(),
                    description: description.to_owned(),
                },
            )
        })
        .collect()
}
