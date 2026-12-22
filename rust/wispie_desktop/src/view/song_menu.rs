use gpui::{ParentElement, Styled, div, prelude::*, rgb};
use gpui_component::{WindowExt, button::ButtonVariant, dialog::DialogButtonProps};
use wispie_core::{LibraryList, LibraryTrack};

use crate::{
    Desktop, labels,
    library::{local_path, title},
};

use super::{
    Glyph, color,
    menu::{Entry, Mark},
    playlist_menu::name_dialog,
};

/// What a song's context menu offers, in groups: play, keep, then remove.
pub(super) fn entries(app: &Desktop, track: &LibraryTrack, external: bool) -> Vec<Entry> {
    let editable = app.can_edit_library();
    let favorite = app.saved.favorites.contains(&track.filename);
    let suggest_less = app.saved.suggest_less.contains(&track.filename);
    let locked = Mark::disabled(!editable);
    let mut entries = vec![
        queue_entry(track, true, external),
        queue_entry(track, false, external),
        Entry::Gap,
        list_entry(
            track,
            LibraryList::Favorites,
            !favorite,
            if favorite {
                labels::UNFAVORITE
            } else {
                labels::FAVORITE
            },
            if favorite {
                Glyph::FavoriteFilled
            } else {
                Glyph::Favorite
            },
            locked,
        ),
    ];
    if editable {
        let filename = track.filename.clone();
        let mut playlists: Vec<Entry> = app
            .saved
            .playlists
            .iter()
            .filter(|playlist| playlist.editable)
            .map(|playlist| {
                let id = playlist.id.clone();
                let filename = filename.clone();
                Entry::item(
                    playlist.name.clone(),
                    Some(Glyph::Playlist),
                    Mark::default(),
                    move |app, _, cx| app.add_to_playlist(id.clone(), filename.clone(), cx),
                )
            })
            .collect();
        if !playlists.is_empty() {
            playlists.push(Entry::Gap);
        }
        playlists.push(Entry::item(
            labels::NEW_PLAYLIST,
            Some(Glyph::Add),
            Mark::default(),
            move |_, window, cx| {
                let app = cx.entity().downgrade();
                let filename = filename.clone();
                // The dialog opens once this update has finished with the app.
                window.defer(cx, move |window, cx| {
                    name_dialog(
                        app,
                        labels::CREATE_PLAYLIST,
                        "",
                        move |app, name, cx| app.create_playlist(name, filename.clone(), cx),
                        window,
                        cx,
                    )
                });
            },
        ));
        entries.push(Entry::Submenu {
            label: labels::ADD_TO_PLAYLIST.into(),
            glyph: Glyph::Playlist,
            entries: playlists.into(),
        });
    } else {
        entries.push(Entry::item(
            labels::ADD_TO_PLAYLIST,
            Some(Glyph::Playlist),
            locked,
            |_, _, _| {},
        ));
    }
    // Songs elsewhere on a playlist's page, such as in the queue, are not offered this.
    if let Some(playlist) = app.page_playlist().and_then(|id| {
        app.saved.playlists.iter().find(|playlist| {
            playlist.id == id
                && playlist.editable
                && playlist
                    .tracks
                    .iter()
                    .any(|&index| app.saved.tracks[index].filename == track.filename)
        })
    }) {
        let id = playlist.id.clone();
        let filename = track.filename.clone();
        entries.push(Entry::item(
            labels::REMOVE_FROM_PLAYLIST,
            Some(Glyph::Remove),
            locked,
            move |app, _, cx| app.remove_from_playlist(id.clone(), filename.clone(), cx),
        ));
    }
    entries.push(list_entry(
        track,
        LibraryList::SuggestLess,
        !suggest_less,
        labels::SUGGEST_LESS,
        Glyph::BrokenHeart,
        Mark {
            checked: suggest_less,
            ..locked
        },
    ));
    let lyrics_track = track.clone();
    entries.push(Entry::item(
        labels::FIND_LYRICS,
        Some(Glyph::Lyrics),
        Mark::default(),
        move |app, window, cx| app.find_lyrics(lyrics_track.clone(), window, cx),
    ));
    entries.push(Entry::Gap);
    entries.push(removal_entry(track, false, editable));
    entries.push(removal_entry(track, true, editable));
    entries
}

fn queue_entry(track: &LibraryTrack, next: bool, external: bool) -> Entry {
    let track = track.clone();
    Entry::item(
        if next {
            labels::PLAY_NEXT
        } else {
            labels::ADD_TO_QUEUE
        },
        Some(if next { Glyph::Next } else { Glyph::Queue }),
        Mark::default(),
        move |app, window, cx| app.queue_track(track.clone(), next, external, window, cx),
    )
}

fn list_entry(
    track: &LibraryTrack,
    list: LibraryList,
    present: bool,
    label: &'static str,
    glyph: Glyph,
    mark: Mark,
) -> Entry {
    let filename = track.filename.clone();
    Entry::item(label, Some(glyph), mark, move |app, _, cx| {
        app.update_song_list(list, filename.clone(), present, cx);
    })
}

fn removal_entry(track: &LibraryTrack, delete: bool, editable: bool) -> Entry {
    let (label, warning) = if delete {
        (labels::DELETE_TRACK, labels::DELETE_TRACK_WARNING)
    } else {
        (labels::REMOVE_FROM_LIBRARY, labels::HIDE_TRACK_WARNING)
    };
    let message = warning.replace("{title}", title(track));
    let path = delete.then(|| local_path(&track.path)).flatten();
    let glyph = if delete { Glyph::Delete } else { Glyph::Hide };
    let mark = Mark {
        danger: delete,
        disabled: !editable || (delete && path.is_none()),
        ..Mark::default()
    };
    let filename = track.filename.clone();
    Entry::item(label, Some(glyph), mark, move |_, window, cx| {
        let app = cx.entity().downgrade();
        let path = path.clone();
        let filename = filename.clone();
        let message = message.clone();
        window.defer(cx, move |window, cx| {
            window.open_dialog(cx, move |dialog, _, _| {
                let app = app.clone();
                let filename = filename.clone();
                let path = path.clone();
                dialog
                    .title(label)
                    .bg(rgb(color::surface()))
                    .border_0()
                    .confirm()
                    .button_props(
                        DialogButtonProps::default()
                            .ok_text(label)
                            .ok_variant(ButtonVariant::Danger)
                            .cancel_text(labels::CANCEL),
                    )
                    .child(message.clone())
                    .when_some(path.as_ref(), |dialog, path| {
                        dialog.child(
                            div()
                                .text_sm()
                                .text_color(rgb(color::MUTED))
                                .child(path.display().to_string()),
                        )
                    })
                    .on_ok(move |_, _, cx| {
                        app.update(cx, |app, cx| match &path {
                            Some(path) => app.delete_track(filename.clone(), path.clone(), cx),
                            None => app.update_song_list(
                                LibraryList::Hidden,
                                filename.clone(),
                                true,
                                cx,
                            ),
                        })
                        .unwrap_or(true)
                    })
            });
        });
    })
}
