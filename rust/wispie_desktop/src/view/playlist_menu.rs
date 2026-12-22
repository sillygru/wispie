//! What a playlist in the sidebar offers, and the dialog that names one.

use std::rc::Rc;

use gpui::{App, AppContext, Context, ParentElement, Styled, WeakEntity, Window, rgb};
use gpui_component::{
    WindowExt,
    button::ButtonVariant,
    dialog::DialogButtonProps,
    input::{Input, InputState},
};

use super::{
    Desktop, Glyph, color, labels,
    menu::{Entry, Mark},
};

pub(super) fn entries(app: &Desktop, id: &str, name: &str) -> Vec<Entry> {
    let locked = Mark::disabled(!app.can_edit_library());
    let (rename_id, delete_id) = (id.to_owned(), id.to_owned());
    let (old_name, warned_name) = (name.to_owned(), name.to_owned());
    vec![
        Entry::item(
            labels::RENAME_PLAYLIST,
            Some(Glyph::Edit),
            locked,
            move |_, window, cx| {
                let app = cx.entity().downgrade();
                let (id, name) = (rename_id.clone(), old_name.clone());
                // The dialog opens once this update has finished with the app.
                window.defer(cx, move |window, cx| {
                    name_dialog(
                        app,
                        labels::RENAME_PLAYLIST,
                        &name,
                        move |app, name, cx| app.rename_playlist(id.clone(), name, cx),
                        window,
                        cx,
                    )
                });
            },
        ),
        Entry::item(
            labels::DELETE_PLAYLIST,
            Some(Glyph::Delete),
            Mark {
                danger: true,
                ..locked
            },
            move |_, window, cx| {
                let app = cx.entity().downgrade();
                let (id, name) = (delete_id.clone(), warned_name.clone());
                window.defer(cx, move |window, cx| {
                    delete_dialog(app, id, &name, window, cx)
                });
            },
        ),
    ]
}

/// Asks for a playlist name. `submit` returns whether the dialog can close.
pub(super) fn name_dialog(
    app: WeakEntity<Desktop>,
    action: &'static str,
    name: &str,
    submit: impl Fn(&mut Desktop, String, &mut Context<Desktop>) -> bool + 'static,
    window: &mut Window,
    cx: &mut App,
) {
    let input = cx.new(|cx| {
        InputState::new(window, cx)
            .placeholder(labels::PLAYLIST_NAME)
            .default_value(name.to_owned())
    });
    let focus = input.clone();
    let submit = Rc::new(submit);
    window.open_dialog(cx, move |dialog, _, _| {
        let input = input.clone();
        let app = app.clone();
        let submit = submit.clone();
        dialog
            .title(action)
            .bg(rgb(color::surface()))
            .border_0()
            .confirm()
            .button_props(
                DialogButtonProps::default()
                    .ok_text(action)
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
                        .update(cx, |app, cx| submit(app, name.to_owned(), cx))
                        .unwrap_or(true)
            })
    });
    focus.update(cx, |input, cx| input.focus(window, cx));
}

fn delete_dialog(
    app: WeakEntity<Desktop>,
    id: String,
    name: &str,
    window: &mut Window,
    cx: &mut App,
) {
    let message = labels::DELETE_PLAYLIST_WARNING.replace("{name}", name);
    window.open_dialog(cx, move |dialog, _, _| {
        let app = app.clone();
        let id = id.clone();
        dialog
            .title(labels::DELETE_PLAYLIST)
            .bg(rgb(color::surface()))
            .border_0()
            .confirm()
            .button_props(
                DialogButtonProps::default()
                    .ok_text(labels::DELETE_PLAYLIST)
                    .ok_variant(ButtonVariant::Danger)
                    .cancel_text(labels::CANCEL),
            )
            .child(message.clone())
            .on_ok(move |_, _, cx| {
                app.update(cx, |app, cx| app.delete_playlist(id.clone(), cx))
                    .unwrap_or(true)
            })
    });
}
