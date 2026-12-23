use std::{collections::HashSet, path::PathBuf, rc::Rc};

use gpui::{Context, ParentElement, SharedString, Styled, Window, div, rgb};
use gpui_component::{WindowExt, button::ButtonVariant, dialog::DialogButtonProps};
use wispie_core::{LibraryList, LibraryTrack, song_edit::can_edit};

use crate::{
    Desktop, labels,
    library::{local_path, title},
};

use super::{
    Glyph, color,
    menu::{Entry, Mark},
    playlist_menu::name_dialog,
    song_editor::SongEditorView,
    song_info::SongInfoView,
};

/// What a song's context menu offers, in groups: play, keep, look, then remove.
pub(super) fn entries(app: &Desktop, track: &LibraryTrack, external: bool) -> Vec<Entry> {
    single_entries(app, track, external, false)
}

/// The menu of a song in a list, which acts on the whole selection when the song is part of one.
pub(super) fn row_entries(app: &Desktop, track: &LibraryTrack, external: bool) -> Vec<Entry> {
    if app.selection.len() > 1 && app.selection.contains(track) {
        return selection_entries(app, external);
    }
    single_entries(app, track, external, !app.selection.contains(track))
}

fn single_entries(
    app: &Desktop,
    track: &LibraryTrack,
    external: bool,
    selectable: bool,
) -> Vec<Entry> {
    let editable = app.can_edit_library();
    let locked = Mark::disabled(!editable);
    let songs = Songs::new(vec![track.clone()]);
    let mut entries = vec![
        songs.queue(true, external),
        songs.queue(false, external),
        Entry::Gap,
        songs.favorite(app),
        songs.add_to_playlist(app),
    ];
    entries.extend(songs.remove_from_playlist(app));
    entries.push(songs.suggest_less(app));
    let taggable = editable && local_path(&track.path).is_some_and(|path| can_edit(&path));
    let edit_track = track.clone();
    entries.push(Entry::item(
        labels::EDIT_METADATA,
        Some(Glyph::Edit),
        Mark::disabled(!taggable),
        move |_, window, cx| SongEditorView::open(edit_track.clone(), window, cx),
    ));
    entries.extend(versions(app, &track.filename, locked));
    entries.push(Entry::Gap);
    if selectable {
        let path = track.path.clone();
        entries.push(Entry::item(
            labels::SELECT,
            Some(Glyph::Check),
            Mark::default(),
            move |app, _, cx| app.select_track(path.clone(), cx),
        ));
    }
    let info_track = track.clone();
    entries.push(Entry::item(
        labels::SONG_INFO,
        Some(Glyph::Info),
        Mark::default(),
        move |app, window, cx| SongInfoView::open(app, info_track.clone(), window, cx),
    ));
    entries.push(Entry::Gap);
    entries.push(songs.hide(editable));
    entries.push(songs.delete(editable));
    entries
}

/// What the selected songs can do together. Each action lets go of the selection.
pub(super) fn selection_entries(app: &Desktop, external: bool) -> Vec<Entry> {
    let editable = app.can_edit_library();
    let songs = Songs::new(app.selected_tracks());
    let mut entries = vec![
        songs.queue(true, external),
        songs.queue(false, external),
        Entry::Gap,
        songs.favorite(app),
        songs.add_to_playlist(app),
    ];
    entries.extend(songs.remove_from_playlist(app));
    entries.push(songs.suggest_less(app));
    entries.extend(songs.merge(app));
    entries.push(Entry::Gap);
    entries.push(songs.hide(editable));
    entries.push(songs.delete(editable));
    entries
}

/// The songs a menu acts on.
struct Songs {
    tracks: Rc<[LibraryTrack]>,
    /// Without repeats; one filename can sit in several folders.
    filenames: Rc<[String]>,
}

impl Songs {
    fn new(tracks: Vec<LibraryTrack>) -> Self {
        let mut seen = HashSet::new();
        let filenames = tracks
            .iter()
            .map(|track| track.filename.clone())
            .filter(|filename| seen.insert(filename.clone()))
            .collect();
        Self {
            tracks: tracks.into(),
            filenames,
        }
    }

    fn queue(&self, next: bool, external: bool) -> Entry {
        let tracks = self.tracks.clone();
        Entry::item(
            if next {
                labels::PLAY_NEXT
            } else {
                labels::ADD_TO_QUEUE
            },
            Some(if next { Glyph::Next } else { Glyph::Queue }),
            Mark::default(),
            move |app, window, cx| {
                match &*tracks {
                    [track] => app.queue_track(track.clone(), next, external, window, cx),
                    tracks => app.queue_tracks(tracks.to_vec(), next, external, window, cx),
                }
                app.clear_selection(cx);
            },
        )
    }

    fn favorite(&self, app: &Desktop) -> Entry {
        let missing = self.missing(&app.saved.favorites);
        let (label, glyph) = if missing.is_empty() {
            (labels::UNFAVORITE, Glyph::FavoriteFilled)
        } else {
            (labels::FAVORITE, Glyph::Favorite)
        };
        let locked = Mark::disabled(!app.can_edit_library());
        self.toggle(LibraryList::Favorites, missing, label, glyph, locked)
    }

    fn suggest_less(&self, app: &Desktop) -> Entry {
        let missing = self.missing(&app.saved.suggest_less);
        let mark = Mark {
            checked: missing.is_empty(),
            ..Mark::disabled(!app.can_edit_library())
        };
        self.toggle(
            LibraryList::SuggestLess,
            missing,
            labels::SUGGEST_LESS,
            Glyph::BrokenHeart,
            mark,
        )
    }

    fn missing(&self, names: &HashSet<String>) -> Vec<String> {
        self.filenames
            .iter()
            .filter(|filename| !names.contains(*filename))
            .cloned()
            .collect()
    }

    /// Adds the songs a list is missing, or takes all of them out once it has them all.
    fn toggle(
        &self,
        list: LibraryList,
        missing: Vec<String>,
        label: &'static str,
        glyph: Glyph,
        mark: Mark,
    ) -> Entry {
        let present = !missing.is_empty();
        let changed = if present {
            missing
        } else {
            self.filenames.to_vec()
        };
        Entry::item(label, Some(glyph), mark, move |app, _, cx| {
            app.update_song_list(list, changed.clone(), present, cx);
            app.clear_selection(cx);
        })
    }

    fn add_to_playlist(&self, app: &Desktop) -> Entry {
        if !app.can_edit_library() {
            return Entry::item(
                labels::ADD_TO_PLAYLIST,
                Some(Glyph::Playlist),
                Mark::disabled(true),
                |_, _, _| {},
            );
        }
        let mut playlists: Vec<Entry> = app
            .saved
            .playlists
            .iter()
            .filter(|playlist| playlist.editable)
            .map(|playlist| {
                let id = playlist.id.clone();
                let filenames = self.filenames.clone();
                Entry::item(
                    playlist.name.clone(),
                    Some(Glyph::Playlist),
                    Mark::default(),
                    move |app, _, cx| {
                        app.add_to_playlist(id.clone(), filenames.to_vec(), cx);
                        app.clear_selection(cx);
                    },
                )
            })
            .collect();
        if !playlists.is_empty() {
            playlists.push(Entry::Gap);
        }
        let filenames = self.filenames.clone();
        playlists.push(Entry::item(
            labels::NEW_PLAYLIST,
            Some(Glyph::Add),
            Mark::default(),
            move |_, window, cx| {
                let app = cx.entity().downgrade();
                let filenames = filenames.clone();
                // The dialog opens once this update has finished with the app.
                window.defer(cx, move |window, cx| {
                    name_dialog(
                        app,
                        labels::CREATE_PLAYLIST,
                        "",
                        move |app, name, cx| {
                            let created = app.create_playlist(name, filenames.to_vec(), cx);
                            if created {
                                app.clear_selection(cx);
                            }
                            created
                        },
                        window,
                        cx,
                    )
                });
            },
        ));
        Entry::Submenu {
            label: labels::ADD_TO_PLAYLIST.into(),
            glyph: Glyph::Playlist,
            entries: playlists.into(),
        }
    }

    /// Songs elsewhere on a playlist's page, such as in the queue, are not offered this.
    fn remove_from_playlist(&self, app: &Desktop) -> Option<Entry> {
        let page = app.page_playlist()?;
        let playlist = app
            .saved
            .playlists
            .iter()
            .find(|playlist| playlist.id == page && playlist.editable)?;
        let listed: HashSet<&str> = playlist
            .tracks
            .iter()
            .map(|&index| app.saved.tracks[index].filename.as_str())
            .collect();
        if !self
            .filenames
            .iter()
            .all(|filename| listed.contains(filename.as_str()))
        {
            return None;
        }
        let id = playlist.id.clone();
        let filenames = self.filenames.clone();
        Some(Entry::item(
            labels::REMOVE_FROM_PLAYLIST,
            Some(Glyph::Remove),
            Mark::disabled(!app.can_edit_library()),
            move |app, _, cx| {
                app.remove_from_playlist(id.clone(), filenames.to_vec(), cx);
                app.clear_selection(cx);
            },
        ))
    }

    /// Offered unless the songs already are versions of one another.
    fn merge(&self, app: &Desktop) -> Option<Entry> {
        let group = app.saved.merged.get(self.filenames.first()?);
        let merged = group.is_some()
            && self
                .filenames
                .iter()
                .all(|filename| app.saved.merged.get(filename) == group);
        if self.filenames.len() < 2 || merged {
            return None;
        }
        let filenames = self.filenames.clone();
        Some(Entry::item(
            labels::MERGE_VERSIONS,
            Some(Glyph::Merge),
            Mark::disabled(!app.can_edit_library()),
            move |app, _, cx| {
                app.merge_tracks(vec![filenames.to_vec()], cx);
                app.clear_selection(cx);
            },
        ))
    }

    fn hide(&self, editable: bool) -> Entry {
        let filenames = self.filenames.clone();
        let message = self.warning(labels::HIDE_TRACK_WARNING, labels::HIDE_TRACKS_WARNING);
        Entry::item(
            labels::REMOVE_FROM_LIBRARY,
            Some(Glyph::Hide),
            Mark::disabled(!editable),
            move |_, window, cx| {
                let filenames = filenames.clone();
                Confirm {
                    action: labels::REMOVE_FROM_LIBRARY,
                    danger: true,
                    message: message.clone(),
                    detail: None,
                }
                .open(
                    move |app, cx| {
                        app.update_song_list(LibraryList::Hidden, filenames.to_vec(), true, cx)
                    },
                    window,
                    cx,
                );
            },
        )
    }

    fn delete(&self, editable: bool) -> Entry {
        let files: Vec<(String, PathBuf)> = self
            .tracks
            .iter()
            .filter_map(|track| Some((track.filename.clone(), local_path(&track.path)?)))
            .collect();
        let mark = Mark {
            danger: true,
            disabled: !editable || files.len() < self.tracks.len(),
            ..Mark::default()
        };
        let message = self.warning(labels::DELETE_TRACK_WARNING, labels::DELETE_TRACKS_WARNING);
        let detail = match files.as_slice() {
            [(_, path)] => Some(path.display().to_string().into()),
            _ => None,
        };
        Entry::item(
            labels::DELETE_TRACK,
            Some(Glyph::Delete),
            mark,
            move |_, window, cx| {
                let files = files.clone();
                Confirm {
                    action: labels::DELETE_TRACK,
                    danger: true,
                    message: message.clone(),
                    detail: detail.clone(),
                }
                .open(
                    move |app, cx| app.delete_tracks(files.clone(), cx),
                    window,
                    cx,
                );
            },
        )
    }

    fn warning(&self, one: &str, many: &str) -> SharedString {
        match &*self.tracks {
            [track] => one.replace("{title}", title(track)),
            tracks => many.replace("{count}", &tracks.len().to_string()),
        }
        .into()
    }
}

/// A merged song's versions, to pick the one shuffle prefers or to take them apart.
fn versions(app: &Desktop, filename: &str, locked: Mark) -> Option<Entry> {
    let group = app.saved.versions(filename)?;
    let mut entries = vec![Entry::Caption(labels::PREFERRED_VERSION.into())];
    entries.extend(group.filenames.iter().map(|version| {
        let preferred = group.preferred.as_ref() == Some(version);
        let name = app
            .saved
            .tracks
            .iter()
            .find(|track| &track.filename == version)
            .map_or(version.as_str(), title);
        let id = group.id.clone();
        let choice = (!preferred).then(|| version.clone());
        Entry::item(
            name.to_owned(),
            None,
            Mark {
                checked: preferred,
                ..locked
            },
            move |app, _, cx| app.prefer_version(id.clone(), choice.clone(), cx),
        )
    }));
    entries.push(Entry::Gap);
    for (label, filenames) in [
        (labels::UNMERGE, vec![filename.to_owned()]),
        (labels::UNMERGE_ALL, group.filenames.clone()),
    ] {
        entries.push(Entry::item(
            label,
            Some(Glyph::Remove),
            locked,
            move |app, _, cx| {
                app.unmerge_tracks(filenames.clone(), cx);
            },
        ));
    }
    Some(Entry::Submenu {
        label: labels::VERSIONS.into(),
        glyph: Glyph::Merge,
        entries: entries.into(),
    })
}

/// A question to answer before something far-reaching happens.
pub(super) struct Confirm {
    /// Names the dialog and its button.
    pub action: &'static str,
    pub danger: bool,
    pub message: SharedString,
    pub detail: Option<SharedString>,
}

impl Confirm {
    /// `accept` returns whether it could start, which lets go of any selection and closes
    /// the dialog.
    pub fn open(
        self,
        accept: impl Fn(&mut Desktop, &mut Context<Desktop>) -> bool + 'static,
        window: &mut Window,
        cx: &mut Context<Desktop>,
    ) {
        let app = cx.entity().downgrade();
        let accept = Rc::new(accept);
        // The dialog opens once this update has finished with the app.
        window.defer(cx, move |window, cx| {
            window.open_dialog(cx, move |dialog, _, _| {
                let app = app.clone();
                let accept = accept.clone();
                dialog
                    .title(self.action)
                    .bg(rgb(color::surface()))
                    .border_0()
                    .confirm()
                    .button_props(
                        DialogButtonProps::default()
                            .ok_text(self.action)
                            .ok_variant(if self.danger {
                                ButtonVariant::Danger
                            } else {
                                ButtonVariant::Primary
                            })
                            .cancel_text(labels::CANCEL),
                    )
                    .child(self.message.clone())
                    .children(
                        self.detail.clone().map(|detail| {
                            div().text_sm().text_color(rgb(color::MUTED)).child(detail)
                        }),
                    )
                    .on_ok(move |_, _, cx| {
                        app.update(cx, |app, cx| {
                            let started = accept(app, cx);
                            if started {
                                app.clear_selection(cx);
                            }
                            started
                        })
                        .unwrap_or(true)
                    })
            });
        });
    }
}
