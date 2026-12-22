//! The sync pane of the settings page: signing in, joining the cloud, and what syncs.

use gpui::{
    AnyElement, AppContext, ClipboardItem, Context, Entity, FontWeight, IntoElement, SharedString,
    WeakEntity, Window, div, prelude::*, px, relative, rgb,
};
use gpui_component::{
    WindowExt,
    checkbox::Checkbox,
    input::{Input, InputState},
    switch::Switch,
};
use wispie_core::{SYNC_CATEGORIES, sync_workflow::Mode};

use super::{
    CAPTION_SIZE, Desktop, Glyph, banner, color, file_size, labels, pill_button,
    settings_page::{block, group, heading, row, setting},
    song_menu::Confirm,
};
use crate::settings::Settings;
use crate::sync::{
    DEFAULT_SERVER, Overview, SignIn, Stage, check_credentials, check_password, describe_server,
    saved_server,
};

const METER_HEIGHT: f32 = 6.0;
const DIALOG_WIDTH: f32 = 420.0;

#[derive(Clone, Copy, PartialEq, Eq)]
enum FormMode {
    Create,
    LogIn,
    Recover,
}

pub(crate) struct SyncForm {
    mode: FormMode,
    username: Entity<InputState>,
    password: Entity<InputState>,
    recovery: Entity<InputState>,
    server: Entity<InputState>,
    advanced: bool,
    error: Option<String>,
    server_note: Option<String>,
    key_saved: bool,
    key_note: Option<&'static str>,
}

impl SyncForm {
    pub fn new(settings: &Settings, window: &mut Window, cx: &mut Context<Desktop>) -> Self {
        let server = saved_server(settings).filter(|server| server != DEFAULT_SERVER);
        let mut input = |label, secret| {
            cx.new(|cx| {
                InputState::new(window, cx)
                    .placeholder(label)
                    .masked(secret)
            })
        };
        let form = Self {
            mode: FormMode::LogIn,
            username: input(labels::SYNC_USERNAME, false),
            password: input(labels::SYNC_PASSWORD, true),
            recovery: input(labels::SYNC_RECOVERY_KEY_TITLE, false),
            server: input(DEFAULT_SERVER, false),
            advanced: server.is_some(),
            error: None,
            server_note: None,
            key_saved: false,
            key_note: None,
        };
        if let Some(server) = server {
            form.server
                .update(cx, |input, cx| input.set_value(server, window, cx));
        }
        form
    }

    fn address(&self, cx: &gpui::App) -> String {
        let typed = self.server.read(cx).value();
        match typed.trim() {
            "" => DEFAULT_SERVER.to_owned(),
            typed => typed.to_owned(),
        }
    }
}

fn field(input: &Entity<InputState>, disabled: bool) -> impl IntoElement + use<> {
    Input::new(input)
        .appearance(false)
        .disabled(disabled)
        .rounded_lg()
        .bg(rgb(color::canvas()))
}

fn note(text: impl Into<SharedString>) -> gpui::Div {
    div()
        .text_sm()
        .text_color(rgb(color::MUTED))
        .child(text.into())
}

fn title(text: impl Into<SharedString>) -> gpui::Div {
    div().font_weight(FontWeight::SEMIBOLD).child(text.into())
}

fn meter(share: f32) -> gpui::Div {
    div()
        .h(px(METER_HEIGHT))
        .w_full()
        .rounded_full()
        .bg(rgb(color::raised()))
        .child(
            div()
                .h_full()
                .w(relative(share.clamp(0.0, 1.0)))
                .rounded_full()
                .bg(rgb(color::accent())),
        )
}

/// A button on a row, which sits on a darker ground than the page's own.
fn action(
    id: &'static str,
    icon: Glyph,
    label: &'static str,
    enabled: bool,
    cx: &Context<Desktop>,
    run: impl Fn(&mut Desktop, &mut Window, &mut Context<Desktop>) + 'static,
) -> AnyElement {
    pill_button(id, icon, label, false)
        .bg(rgb(color::raised()))
        .map(|button| {
            if enabled {
                button.on_click(cx.listener(move |app, _, window, cx| run(app, window, cx)))
            } else {
                button.opacity(0.5).cursor_default()
            }
        })
        .into_any_element()
}

fn card(children: Vec<AnyElement>) -> AnyElement {
    group(vec![row().flex().flex_col().gap_4().children(children)])
}

pub(super) fn pane(app: &Desktop, cx: &Context<Desktop>) -> Vec<AnyElement> {
    let sync = &app.sync;
    let mut pane: Vec<AnyElement> = Vec::new();
    if let Some(error) = &sync.error {
        pane.push(banner(labels::SYNC_LAST_ERROR.replace("{error}", error)).into_any_element());
    }
    if let Some(key) = &sync.recovery_key {
        pane.push(recovery_key(app, key, cx));
        return pane;
    }
    if sync.running() {
        pane.push(progress(app));
    }
    match sync.stage() {
        Stage::Loading => pane.push(note(labels::SYNC_LOADING).into_any_element()),
        Stage::SignedOut => pane.extend([sign_in(app, cx), privacy()]),
        Stage::Joining => pane.extend([joining(app, cx), account(app, cx)]),
        Stage::Paused => pane.extend([paused(app, cx), account(app, cx)]),
        Stage::Ready => pane.extend([
            account(app, cx),
            cloud(app, cx),
            categories(app, cx),
            plays(sync.overview),
            privacy(),
            danger(app, cx),
        ]),
    }
    pane
}

fn progress(app: &Desktop) -> AnyElement {
    let (label, share) = app
        .sync
        .progress
        .map_or((labels::SYNC_SYNCING, None), |progress| {
            let share = (progress.total > 0).then(|| progress.done as f32 / progress.total as f32);
            (progress.phase.label(), share)
        });
    card(vec![
        title(label).into_any_element(),
        meter(share.unwrap_or_default()).into_any_element(),
        note(if app.sync.queued() {
            labels::SYNC_QUEUED
        } else {
            labels::SYNC_ENCRYPTED_TITLE
        })
        .into_any_element(),
    ])
}

fn sign_in(app: &Desktop, cx: &Context<Desktop>) -> AnyElement {
    let form = &app.sync_form;
    let busy = app.sync.busy;
    let mode = |id: &'static str, mode, label: &'static str| {
        let selected = form.mode == mode;
        div()
            .id(id)
            .px_4()
            .py_1p5()
            .rounded_full()
            .text_sm()
            .font_weight(FontWeight::SEMIBOLD)
            .cursor_pointer()
            .map(|chip| {
                if selected {
                    chip.bg(rgb(color::accent())).text_color(rgb(color::ink()))
                } else {
                    chip.bg(rgb(color::raised()))
                        .text_color(rgb(color::MUTED))
                        .hover(|chip| chip.bg(rgb(color::hover())))
                }
            })
            .child(label)
            .on_click(cx.listener(move |app, _, _, cx| {
                if !app.sync.busy {
                    app.sync_form.mode = mode;
                    app.sync_form.error = None;
                    cx.notify();
                }
            }))
    };
    let submit = match form.mode {
        FormMode::Create => labels::SYNC_CREATE_ACCOUNT,
        FormMode::LogIn => labels::SYNC_LOG_IN,
        FormMode::Recover => labels::SYNC_RECOVER_ACCOUNT,
    };
    let body = row()
        .flex()
        .flex_col()
        .gap_3()
        .child(
            div()
                .flex()
                .gap_2()
                .child(mode("sync-log-in", FormMode::LogIn, labels::SYNC_LOG_IN))
                .child(mode("sync-create", FormMode::Create, labels::CREATE))
                .child(mode(
                    "sync-recover",
                    FormMode::Recover,
                    labels::SYNC_MODE_RECOVER,
                )),
        )
        .child(field(&form.username, busy))
        .when(form.mode == FormMode::Recover, |body| {
            body.child(field(&form.recovery, busy))
        })
        .child(field(&form.password, busy))
        .when(form.mode == FormMode::Create, |body| {
            body.child(note(labels::SYNC_ENCRYPTION_WARNING))
        })
        .when(form.mode == FormMode::Recover, |body| {
            body.child(note(labels::SYNC_NEW_PASSWORD))
        })
        .when(form.advanced, |body| {
            body.child(field(&form.server, busy))
                .when(form.address(cx).starts_with("http:"), |body| {
                    body.child(note(labels::SYNC_INSECURE_HTTP_WARNING))
                })
                .children(form.server_note.clone().map(note))
                .child(div().flex().child(action(
                    "sync-check-server",
                    Glyph::Search,
                    labels::SYNC_CHECK_SERVER,
                    !busy,
                    cx,
                    |app, _, cx| app.check_sync_server(cx),
                )))
        })
        .children(form.error.clone().map(banner))
        .child(
            div()
                .flex()
                .items_center()
                .gap_2()
                .child(
                    pill_button(
                        "sync-submit",
                        Glyph::Cloud,
                        if busy {
                            labels::SYNC_SECURING_ACCOUNT
                        } else {
                            submit
                        },
                        true,
                    )
                    .when(busy, |button| button.opacity(0.6))
                    .on_click(cx.listener(|app, _, window, cx| app.submit_sync_form(window, cx))),
                )
                .child(
                    pill_button(
                        "sync-advanced",
                        Glyph::Settings,
                        if form.advanced {
                            labels::SYNC_HIDE_ADVANCED
                        } else {
                            labels::SYNC_ADVANCED
                        },
                        false,
                    )
                    .bg(rgb(color::raised()))
                    .on_click(cx.listener(|app, _, _, cx| {
                        app.sync_form.advanced = !app.sync_form.advanced;
                        cx.notify();
                    })),
                ),
        );
    group(vec![body])
}

fn recovery_key(app: &Desktop, key: &str, cx: &Context<Desktop>) -> AnyElement {
    let form = &app.sync_form;
    let saved = form.key_saved;
    let copied = key.to_owned();
    let written = key.to_owned();
    card(vec![
        title(labels::SYNC_RECOVERY_KEY_REVEAL_TITLE).into_any_element(),
        note(labels::SYNC_RECOVERY_KEY_REVEAL_BODY).into_any_element(),
        div()
            .p_4()
            .rounded_lg()
            .bg(rgb(color::canvas()))
            .font_weight(FontWeight::SEMIBOLD)
            .child(key.to_owned())
            .into_any_element(),
        div()
            .flex()
            .items_center()
            .gap_2()
            .child(action(
                "sync-copy-key",
                Glyph::Check,
                labels::SYNC_COPY,
                true,
                cx,
                move |app, _, cx| {
                    cx.write_to_clipboard(ClipboardItem::new_string(copied.clone()));
                    app.sync_form.key_note = Some(labels::SYNC_COPIED);
                    cx.notify();
                },
            ))
            .child(action(
                "sync-save-key",
                Glyph::Folder,
                labels::SYNC_SAVE_TO_FILE,
                true,
                cx,
                move |app, _, cx| app.save_recovery_key(written.clone(), cx),
            ))
            .children(form.key_note.map(note))
            .into_any_element(),
        Checkbox::new("sync-key-saved")
            .label(labels::SYNC_RECOVERY_KEY_SAVED_CHECKBOX)
            .checked(saved)
            .on_click(cx.listener(|app, checked: &bool, _, cx| {
                app.sync_form.key_saved = *checked;
                cx.notify();
            }))
            .into_any_element(),
        div()
            .flex()
            .child(action(
                "sync-key-continue",
                Glyph::ArrowRight,
                labels::CONTINUE,
                saved,
                cx,
                |app, _, cx| {
                    app.sync.recovery_key = None;
                    app.sync_form.key_saved = false;
                    app.sync_form.key_note = None;
                    cx.notify();
                },
            ))
            .into_any_element(),
    ])
}

fn buttons(buttons: Vec<AnyElement>) -> AnyElement {
    div()
        .flex()
        .flex_wrap()
        .gap_2()
        .children(buttons)
        .into_any_element()
}

/// The first step after signing in, which decides whose data survives.
fn joining(app: &Desktop, cx: &Context<Desktop>) -> AnyElement {
    let Some(overview) = app.sync.overview else {
        return card(vec![
            title(labels::SYNC_PHASE_CHECKING_CLOUD).into_any_element(),
        ]);
    };
    let idle = app.sync.idle();
    if overview.cloud_empty {
        return card(vec![
            title(labels::SYNC_UPLOAD_TITLE).into_any_element(),
            note(labels::SYNC_FRESH_ACCOUNT_BODY).into_any_element(),
            buttons(vec![action(
                "sync-everything",
                Glyph::Cloud,
                labels::SYNC_EVERYTHING_NOW,
                idle,
                cx,
                |app, _, cx| app.run_sync(Mode::Overwrite, true, cx),
            )]),
        ]);
    }
    card(vec![
        title(labels::SYNC_SETUP_DEVICE_TITLE).into_any_element(),
        note(labels::SYNC_CHOOSE_DEVICE_BODY).into_any_element(),
        buttons(vec![
            merge_button(labels::SYNC_MERGE_WITH_CLOUD, idle, cx),
            action(
                "sync-new-device",
                Glyph::Refresh,
                labels::SYNC_SETUP_NEW_DEVICE,
                idle,
                cx,
                confirm_replace,
            ),
        ]),
        note(labels::SYNC_MERGE_EXPLANATION).into_any_element(),
    ])
}

fn merge_button(label: &'static str, idle: bool, cx: &Context<Desktop>) -> AnyElement {
    action("sync-merge", Glyph::Merge, label, idle, cx, |app, _, cx| {
        app.run_sync(Mode::Merge, true, cx)
    })
}

fn paused(app: &Desktop, cx: &Context<Desktop>) -> AnyElement {
    let idle = app.sync.idle();
    card(vec![
        title(labels::SYNC_CLOUD_REPLACED_TITLE).into_any_element(),
        note(labels::SYNC_CLOUD_REPLACED_BODY).into_any_element(),
        buttons(vec![
            merge_button(labels::SYNC_MERGE_INTO_CLOUD, idle, cx),
            replace_button(idle, labels::SYNC_REPLACE_DEVICE_TILE, cx),
            overwrite_button(idle, labels::SYNC_OVERWRITE_CLOUD_TILE, cx),
        ]),
    ])
}

fn replace_button(idle: bool, label: &'static str, cx: &Context<Desktop>) -> AnyElement {
    action(
        "sync-replace",
        Glyph::ArrowDown,
        label,
        idle,
        cx,
        confirm_replace,
    )
}

fn overwrite_button(idle: bool, label: &'static str, cx: &Context<Desktop>) -> AnyElement {
    action(
        "sync-overwrite",
        Glyph::ArrowUp,
        label,
        idle,
        cx,
        |_, window, cx| {
            confirm_run(
                labels::SYNC_OVERWRITE_CLOUD,
                labels::SYNC_OVERWRITE_CLOUD_BODY,
                Mode::Overwrite,
                window,
                cx,
            );
        },
    )
}

fn confirm_replace(_: &mut Desktop, window: &mut Window, cx: &mut Context<Desktop>) {
    confirm_run(
        labels::SYNC_REPLACE_DEVICE,
        labels::SYNC_REPLACE_DEVICE_BODY,
        Mode::NewDevice,
        window,
        cx,
    );
}

fn confirm_run(
    action: &'static str,
    message: &'static str,
    mode: Mode,
    window: &mut Window,
    cx: &mut Context<Desktop>,
) {
    Confirm {
        action,
        danger: true,
        message: message.into(),
        detail: None,
    }
    .open(
        move |app, cx| {
            app.run_sync(mode, true, cx);
            true
        },
        window,
        cx,
    );
}

fn account(app: &Desktop, cx: &Context<Desktop>) -> AnyElement {
    block(vec![
        heading(labels::SYNC_ACCOUNT, None),
        group(vec![setting(
            app.sync.username().to_owned(),
            app.sync.server().to_owned(),
            action(
                "sync-log-out",
                Glyph::ArrowRight,
                labels::SYNC_LOG_OUT,
                app.sync.idle(),
                cx,
                |_, window, cx| {
                    Confirm {
                        action: labels::SYNC_LOG_OUT,
                        danger: false,
                        message: labels::SYNC_LOG_OUT_BODY.into(),
                        detail: None,
                    }
                    .open(|app, cx| app.log_out_of_sync(cx), window, cx);
                },
            ),
        )]),
    ])
}

fn cloud(app: &Desktop, cx: &Context<Desktop>) -> AnyElement {
    let sync = &app.sync;
    let preferences = &sync.preferences;
    let mut rows = vec![setting(
        labels::SYNC_NOW,
        format!("{}: {}", labels::SYNC_LAST_SYNCED, last_synced(app)),
        action(
            "sync-now",
            Glyph::Refresh,
            labels::SYNC_NOW,
            sync.idle(),
            cx,
            |app, _, cx| app.run_sync(Mode::Sync, true, cx),
        ),
    )];
    if let Some(overview) = sync.overview.filter(|overview| overview.quota > 0) {
        rows.push(
            row()
                .flex()
                .flex_col()
                .gap_2()
                .child(note(
                    labels::SYNC_USED_OF_QUOTA
                        .replace("{used}", &file_size(overview.used))
                        .replace("{quota}", &file_size(overview.quota)),
                ))
                .child(meter(overview.used as f32 / overview.quota as f32)),
        );
    }
    rows.push(setting(
        labels::SYNC_AUTO_SYNC,
        labels::SYNC_AUTO_SYNC_HINT,
        Switch::new("sync-automatic")
            .checked(preferences.automatic)
            .on_click(
                cx.listener(|app, checked: &bool, _, cx| app.set_automatic_sync(*checked, cx)),
            ),
    ));
    if preferences
        .categories
        .iter()
        .any(|name| name == "current_queue")
    {
        rows.push(setting(
            labels::SYNC_PREFER_CLOUD_QUEUE,
            labels::SYNC_PREFER_CLOUD_QUEUE_HINT,
            Switch::new("sync-cloud-queue")
                .checked(preferences.prefer_cloud_queue)
                .on_click(cx.listener(|app, checked: &bool, _, cx| {
                    app.set_prefer_cloud_queue(*checked, cx)
                })),
        ));
    }
    block(vec![heading(labels::SYNC_CLOUD, None), group(rows)])
}

fn last_synced(app: &Desktop) -> String {
    let Some(at) = app.sync.preferences.last_sync_ms else {
        return labels::SYNC_NEVER.to_owned();
    };
    let now = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis() as i64;
    let minutes = (now - at).max(0) / 60_000;
    let (label, count) = match minutes {
        0 => return labels::SYNC_JUST_NOW.to_owned(),
        1..60 => (labels::SYNC_MINUTES_AGO, minutes),
        60..1440 => (labels::SYNC_HOURS_AGO, minutes / 60),
        _ => (labels::SYNC_DAYS_AGO, minutes / 1440),
    };
    label.replace("{count}", &count.to_string())
}

fn category_labels(category: &str) -> (&'static str, &'static str) {
    match category {
        "play_stats" => (labels::SYNC_PLAY_STATS, labels::SYNC_PLAY_STATS_HINT),
        "favorites" => (labels::FAVORITES, labels::SYNC_FAVORITES_HINT),
        "suggestless" => (labels::SYNC_SUGGEST_LESS, labels::SYNC_SUGGEST_LESS_HINT),
        "hidden" => (labels::SYNC_HIDDEN_SONGS, labels::SYNC_HIDDEN_SONGS),
        "playlists" => (labels::PLAYLISTS, labels::SYNC_PLAYLISTS_HINT),
        "merged_songs" => (labels::SYNC_MERGED_SONGS, labels::SYNC_MERGED_SONGS_HINT),
        "settings" => (labels::SYNC_APP_SETTINGS, labels::SYNC_APP_SETTINGS_HINT),
        "artist_art" => (labels::SYNC_ARTIST_ART, labels::SYNC_ARTIST_ART_HINT),
        "album_art" => (labels::SYNC_ALBUM_ART, labels::SYNC_ALBUM_ART_HINT),
        "queue_history" => (labels::SYNC_QUEUE_HISTORY, labels::SYNC_QUEUE_HISTORY_HINT),
        "current_queue" => (labels::SYNC_CURRENT_QUEUE, labels::SYNC_CURRENT_QUEUE_HINT),
        other => unreachable!("sync category {other} has no label"),
    }
}

fn categories(app: &Desktop, cx: &Context<Desktop>) -> AnyElement {
    let chosen = &app.sync.preferences.categories;
    let rows = SYNC_CATEGORIES
        .into_iter()
        .map(|category| {
            let (name, hint) = category_labels(category);
            setting(
                name,
                hint,
                Switch::new(category)
                    .checked(chosen.iter().any(|name| name == category))
                    .on_click(cx.listener(move |app, checked: &bool, _, cx| {
                        app.set_sync_category(category, *checked, cx)
                    })),
            )
        })
        .collect();
    block(vec![
        heading(labels::SYNC_WHAT_GETS_SYNCED, None),
        group(rows),
    ])
}

fn plays(overview: Option<Overview>) -> AnyElement {
    let overview = overview.unwrap_or_default();
    let line = |name: &'static str, count: i64| {
        row().flex().justify_between().child(name).child(
            div()
                .text_color(rgb(color::MUTED))
                .child(labels::SYNC_PLAYS.replace("{count}", &count.to_string())),
        )
    };
    block(vec![
        heading(labels::SYNC_DEVICE_STATS_ATTRIBUTION, None),
        group(vec![
            line(labels::SYNC_THIS_DEVICE, overview.plays_here),
            line(labels::SYNC_OTHER_DEVICES, overview.plays_elsewhere),
            line(
                labels::SYNC_TOTAL_LIBRARY_STATS,
                overview.plays_here + overview.plays_elsewhere,
            ),
        ]),
    ])
}

fn privacy() -> AnyElement {
    let fact = |name: &'static str, body: &'static str| {
        row()
            .flex()
            .flex_col()
            .gap_1()
            .child(title(name))
            .child(note(body))
    };
    block(vec![
        heading(labels::SYNC_PRIVACY, None),
        group(vec![
            fact(labels::SYNC_ENCRYPTED_TITLE, labels::SYNC_ENCRYPTED_BODY),
            fact(
                labels::SYNC_RECOVERY_KEY_TITLE,
                labels::SYNC_RECOVERY_KEY_BODY,
            ),
        ]),
    ])
}

fn danger(app: &Desktop, cx: &Context<Desktop>) -> AnyElement {
    let idle = app.sync.idle();
    let prompt = |id, icon, label, ask| {
        action(id, icon, label, idle, cx, move |_, window, cx| {
            AccountDialog::open(ask, window, cx)
        })
    };
    block(vec![
        heading(labels::SYNC_DANGER_ZONE, None),
        group(vec![
            setting(
                labels::SYNC_OVERWRITE_CLOUD_TILE,
                labels::SYNC_OVERWRITE_CLOUD_TILE_HINT,
                overwrite_button(idle, labels::SYNC_OVERWRITE, cx),
            ),
            setting(
                labels::SYNC_REPLACE_DEVICE_TILE,
                labels::SYNC_REPLACE_DEVICE_TILE_HINT,
                replace_button(idle, labels::SYNC_REPLACE, cx),
            ),
            setting(
                labels::SYNC_CHANGE_PASSWORD,
                if app.sync.password_changed {
                    labels::SYNC_PASSWORD_CHANGED
                } else {
                    labels::SYNC_CHANGE_PASSWORD_HINT
                },
                prompt(
                    "sync-password",
                    Glyph::Edit,
                    labels::CHANGE,
                    Ask::ChangePassword,
                ),
            ),
            setting(
                labels::SYNC_NEW_RECOVERY_KEY,
                labels::SYNC_NEW_RECOVERY_KEY_HINT,
                prompt(
                    "sync-recovery",
                    Glyph::Refresh,
                    labels::SYNC_GENERATE,
                    Ask::RecoveryKey,
                ),
            ),
            setting(
                labels::SYNC_DELETE_CLOUD_ACCOUNT,
                labels::SYNC_DELETE_CLOUD_ACCOUNT_HINT,
                prompt(
                    "sync-delete",
                    Glyph::Delete,
                    labels::DELETE,
                    Ask::DeleteAccount,
                ),
            ),
        ]),
    ])
}

impl Desktop {
    fn submit_sync_form(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if self.sync.busy {
            return;
        }
        let form = &mut self.sync_form;
        let username = form.username.read(cx).value().to_string();
        let password = form.password.read(cx).value().to_string();
        let mode = match form.mode {
            FormMode::Create => SignIn::Create,
            FormMode::LogIn => SignIn::LogIn,
            FormMode::Recover => SignIn::Recover {
                key: form.recovery.read(cx).value().to_string(),
            },
        };
        form.error = check_credentials(&mode, &username, &password).map(str::to_owned);
        if form.error.is_some() {
            cx.notify();
            return;
        }
        let server = form.address(cx);
        let handle = window.window_handle();
        self.sign_in_to_sync(
            mode,
            server,
            username,
            password,
            move |error, cx| {
                let app = cx.weak_entity();
                // The inputs can only be cleared with the window in hand.
                cx.defer(move |cx| {
                    let _ = handle.update(cx, |_, window, cx| {
                        app.update(cx, |app, cx| {
                            let form = &mut app.sync_form;
                            if error.is_none() {
                                for input in [&form.password, &form.recovery] {
                                    input.update(cx, |input, cx| input.set_value("", window, cx));
                                }
                            }
                            form.error = error;
                            cx.notify();
                        })
                    });
                });
            },
            cx,
        );
    }

    fn check_sync_server(&mut self, cx: &mut Context<Self>) {
        let address = self.sync_form.address(cx);
        self.sync_form.server_note = Some(labels::SYNC_CHECKING.to_owned());
        cx.notify();
        let answer = describe_server(address);
        cx.spawn(async move |this, cx| {
            let answer = answer.await.unwrap_or_else(|error| error);
            let _ = this.update(cx, |this, cx| {
                this.sync_form.server_note = Some(answer);
                cx.notify();
            });
        })
        .detach();
    }

    fn save_recovery_key(&mut self, key: String, cx: &mut Context<Self>) {
        let directory = dirs::document_dir()
            .or_else(dirs::home_dir)
            .unwrap_or_default();
        let path = cx.prompt_for_new_path(&directory, Some("wispie-recovery-key.txt"));
        cx.spawn(async move |this, cx| {
            let Ok(Ok(Some(path))) = path.await else {
                return;
            };
            let saved = std::fs::write(path, format!("wispie recovery key\n{key}\n"));
            let _ = this.update(cx, |this, cx| {
                this.sync_form.key_note = Some(if saved.is_ok() {
                    labels::SYNC_RECOVERY_KEY_SAVED
                } else {
                    labels::SYNC_COULD_NOT_SAVE_FILE
                });
                cx.notify();
            });
        })
        .detach();
    }
}

#[derive(Clone, Copy)]
enum Ask {
    ChangePassword,
    RecoveryKey,
    DeleteAccount,
}

/// Asks for the password before something it protects.
struct AccountDialog {
    app: WeakEntity<Desktop>,
    ask: Ask,
    password: Entity<InputState>,
    next: Entity<InputState>,
    error: Option<String>,
    busy: bool,
}

impl AccountDialog {
    fn open(ask: Ask, window: &mut Window, cx: &mut Context<Desktop>) {
        let app = cx.weak_entity();
        window.defer(cx, move |window, cx| {
            let view = cx.new(|cx| {
                let mut input = |label| {
                    cx.new(|cx| InputState::new(window, cx).placeholder(label).masked(true))
                };
                let password = input(match ask {
                    Ask::ChangePassword => labels::SYNC_CURRENT_PASSWORD,
                    Ask::RecoveryKey | Ask::DeleteAccount => labels::SYNC_PASSWORD,
                });
                let next = input(labels::SYNC_NEW_PASSWORD);
                password.update(cx, |input, cx| input.focus(window, cx));
                Self {
                    app,
                    ask,
                    password,
                    next,
                    error: None,
                    busy: false,
                }
            });
            window.open_dialog(cx, move |dialog, _, _| {
                dialog
                    .title(match ask {
                        Ask::ChangePassword => labels::SYNC_CHANGE_PASSWORD,
                        Ask::RecoveryKey => labels::SYNC_NEW_RECOVERY_KEY,
                        Ask::DeleteAccount => labels::SYNC_DELETE_CLOUD_ACCOUNT,
                    })
                    .w(px(DIALOG_WIDTH))
                    .bg(rgb(color::surface()))
                    .border_0()
                    .child(view.clone())
            });
        });
    }

    fn submit(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if self.busy {
            return;
        }
        let password = self.password.read(cx).value().to_string();
        let next = self.next.read(cx).value().to_string();
        let problem = if password.is_empty() {
            Some(labels::SYNC_ENTER_PASSWORD)
        } else if matches!(self.ask, Ask::ChangePassword) {
            check_password(&next)
        } else {
            None
        };
        self.error = problem.map(str::to_owned);
        cx.notify();
        if self.error.is_some() {
            return;
        }
        self.busy = true;
        let view = cx.weak_entity();
        let handle = window.window_handle();
        let done = move |error: Option<String>, cx: &mut Context<Desktop>| {
            cx.defer(move |cx| {
                let _ = handle.update(cx, |_, window, cx| {
                    let _ = view.update(cx, |view, cx| {
                        view.busy = false;
                        if error.is_none() {
                            window.close_dialog(cx);
                        }
                        view.error = error;
                        cx.notify();
                    });
                });
            });
        };
        let ask = self.ask;
        let _ = self.app.update(cx, |app, cx| match ask {
            Ask::ChangePassword => app.change_sync_password(password, next, done, cx),
            Ask::RecoveryKey => app.replace_recovery_key(password, done, cx),
            Ask::DeleteAccount => app.delete_sync_account(password, done, cx),
        });
    }
}

impl Render for AccountDialog {
    fn render(&mut self, _: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let (icon, label) = match self.ask {
            Ask::ChangePassword => (Glyph::Check, labels::CHANGE),
            Ask::RecoveryKey => (Glyph::Refresh, labels::SYNC_GENERATE),
            Ask::DeleteAccount => (Glyph::Delete, labels::DELETE),
        };
        div()
            .flex()
            .flex_col()
            .gap_3()
            .when(matches!(self.ask, Ask::DeleteAccount), |body| {
                body.child(note(labels::SYNC_DELETE_CLOUD_ACCOUNT_BODY))
            })
            .child(field(&self.password, self.busy))
            .when(matches!(self.ask, Ask::ChangePassword), |body| {
                body.child(field(&self.next, self.busy))
            })
            .children(self.error.clone().map(|error| {
                div()
                    .text_size(px(CAPTION_SIZE))
                    .text_color(rgb(color::accent_text()))
                    .child(error)
            }))
            .child(
                div().flex().justify_end().child(
                    pill_button("sync-ask", icon, label, true)
                        .when(self.busy, |button| button.opacity(0.6))
                        .on_click(cx.listener(|this, _, window, cx| this.submit(window, cx))),
                ),
            )
    }
}
