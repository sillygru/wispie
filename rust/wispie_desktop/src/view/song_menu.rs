use gpui::{AppContext, Context, ParentElement, Styled, WeakEntity, Window, div, prelude::*, rgb};
use gpui_component::{
    WindowExt,
    button::ButtonVariant,
    dialog::DialogButtonProps,
    input::{Input, InputState},
    menu::{PopupMenu, PopupMenuItem},
};
use wispie_core::{LibraryList, LibraryTrack};

use crate::{
    Desktop, labels,
    library::{local_path, title},
};

use super::color;

pub(super) fn render(
    menu: PopupMenu,
    app: WeakEntity<Desktop>,
    track: &LibraryTrack,
    external: bool,
    window: &mut Window,
    cx: &mut Context<PopupMenu>,
) -> PopupMenu {
    let Some(entity) = app.upgrade() else {
        return menu;
    };
    let desktop = entity.read(cx);
    let editable = desktop.can_edit_library();
    let favorite = desktop.saved.favorites.contains(&track.filename);
    let suggest_less = desktop.saved.suggest_less.contains(&track.filename);
    let playlists = desktop
        .saved
        .playlists
        .iter()
        .filter(|playlist| playlist.editable);
    let mut menu = menu
        .item(queue_item(&app, track, true, external))
        .item(queue_item(&app, track, false, external))
        .item(
            list_item(
                &app,
                track,
                LibraryList::Favorites,
                !favorite,
                if favorite {
                    labels::UNFAVORITE
                } else {
                    labels::FAVORITE
                },
            )
            .disabled(!editable),
        );
    if editable {
        let playlists: Vec<_> = playlists
            .map(|playlist| (playlist.id.clone(), playlist.name.clone()))
            .collect();
        let filename = track.filename.clone();
        let app = app.clone();
        menu =
            menu.submenu(
                labels::ADD_TO_PLAYLIST,
                window,
                cx,
                move |mut submenu, _, _| {
                    for (id, name) in &playlists {
                        let id = id.clone();
                        let filename = filename.clone();
                        submenu = submenu.item(item(&app, name.clone(), move |app, _, cx| {
                            app.add_to_playlist(id.clone(), filename.clone(), cx);
                        }));
                    }
                    let app = app.clone();
                    let filename = filename.clone();
                    submenu.scrollable(true).item(
                        PopupMenuItem::new(labels::NEW_PLAYLIST).on_click(move |_, window, cx| {
                            let app = app.clone();
                            let filename = filename.clone();
                            window.defer(cx, move |window, cx| {
                                playlist_dialog(app, filename, window, cx)
                            });
                        }),
                    )
                },
            );
    } else {
        menu = menu.item(PopupMenuItem::new(labels::ADD_TO_PLAYLIST).disabled(true));
    }
    menu.item(
        list_item(
            &app,
            track,
            LibraryList::SuggestLess,
            !suggest_less,
            labels::SUGGEST_LESS,
        )
        .checked(suggest_less)
        .disabled(!editable),
    )
    .item(removal_item(&app, track, false, editable))
    .item(removal_item(&app, track, true, editable))
}

fn item(
    app: &WeakEntity<Desktop>,
    label: impl Into<gpui::SharedString>,
    action: impl Fn(&mut Desktop, &mut Window, &mut Context<Desktop>) + 'static,
) -> PopupMenuItem {
    let app = app.clone();
    PopupMenuItem::new(label).on_click(move |_, window, cx| {
        let _ = app.update(cx, |app, cx| action(app, window, cx));
    })
}

fn queue_item(
    app: &WeakEntity<Desktop>,
    track: &LibraryTrack,
    next: bool,
    external: bool,
) -> PopupMenuItem {
    let track = track.clone();
    item(
        app,
        if next {
            labels::PLAY_NEXT
        } else {
            labels::ADD_TO_QUEUE
        },
        move |app, window, cx| {
            app.queue_track(track.clone(), next, external, window, cx);
        },
    )
}

fn list_item(
    app: &WeakEntity<Desktop>,
    track: &LibraryTrack,
    list: LibraryList,
    present: bool,
    label: &'static str,
) -> PopupMenuItem {
    let filename = track.filename.clone();
    item(app, label, move |app, _, cx| {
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

fn removal_item(
    app: &WeakEntity<Desktop>,
    track: &LibraryTrack,
    delete: bool,
    editable: bool,
) -> PopupMenuItem {
    let (label, warning) = if delete {
        (labels::DELETE_TRACK, labels::DELETE_TRACK_WARNING)
    } else {
        (labels::REMOVE_FROM_LIBRARY, labels::HIDE_TRACK_WARNING)
    };
    let message = warning.replace("{title}", title(track));
    let path = delete.then(|| local_path(&track.path)).flatten();
    if !editable || (delete && path.is_none()) {
        return PopupMenuItem::new(label).disabled(true);
    }
    let filename = track.filename.clone();
    let app = app.clone();
    PopupMenuItem::new(label).on_click(move |_, window, cx| {
        let app = app.clone();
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
