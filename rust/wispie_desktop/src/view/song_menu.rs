use gpui::{AppContext, ParentElement, Styled, WeakEntity, Window, div, prelude::*, rgb};
use gpui_component::{
    WindowExt,
    button::ButtonVariant,
    dialog::DialogButtonProps,
    input::{Input, InputState},
};
use wispie_core::{LibraryList, LibraryTrack};

use crate::{
    Desktop, labels,
    library::{local_path, title},
};

use super::{
    Glyph, color,
    menu::{Entry, Mark},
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
                    playlist_dialog(app, filename, window, cx)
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

fn playlist_dialog(
    app: WeakEntity<Desktop>,
    filename: String,
    window: &mut Window,
    cx: &mut gpui::App,
) {
    let input = cx.new(|cx| InputState::new(window, cx).placeholder(labels::PLAYLIST_NAME));
    let focus = input.clone();
    window.open_dialog(cx, move |dialog, _, _| {
        let input = input.clone();
        let app = app.clone();
        let filename = filename.clone();
        dialog
            .title(labels::CREATE_PLAYLIST)
            .bg(rgb(color::surface()))
            .border_0()
            .confirm()
            .button_props(
                DialogButtonProps::default()
                    .ok_text(labels::CREATE_PLAYLIST)
                    .cancel_text(labels::CANCEL),
            )
            .child(
                Input::new(&input)
                    .appearance(false)
                    .bg(rgb(color::canvas())),
            )
            .on_ok(move |_, _, cx| {
                let value = input.read(cx).value();
                let name = value.trim();
                !name.is_empty()
                    && app
                        .update(cx, |app, cx| {
                            app.create_playlist(name.to_owned(), filename.clone(), cx)
                        })
                        .unwrap_or(true)
            })
    });
    focus.update(cx, |input, cx| input.focus(window, cx));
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
