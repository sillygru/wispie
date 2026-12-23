//! Popover menus the app draws itself, so the panel opens as one piece and every row shares
//! one layout: glyph, label, then a check or a chevron.

use std::rc::Rc;

use gpui::{
    Animation, AnimationExt, AnyElement, Context, Corner, FontWeight, IntoElement, MouseButton,
    Pixels, Point, SharedString, Window, anchored, deferred, div, prelude::*, px, rgb,
};

use gpui_component::{
    Disableable,
    button::{Button, ButtonCustomVariant, ButtonRounded, ButtonVariants},
};

use super::{CAPTION_SIZE, Desktop, Glyph, MENU_RADIUS, PILL_HEIGHT, color, glyph};
use crate::theme::motion;

const ROW_HEIGHT: f32 = 32.0;
const GLYPH: f32 = 16.0;
const CHECK: f32 = 15.0;
const PAD: f32 = 6.0;
const GAP: f32 = 6.0;
pub(crate) const WIDTH: f32 = 240.0;
const SUBMENU_MAX_HEIGHT: f32 = 320.0;
/// Distance the panel travels while it fades in, away from where it was opened.
const DRIFT: f32 = 6.0;
/// Space kept between a popover and the window edge.
const EDGE: f32 = 8.0;
/// Gap between a dropdown and the control that opened it.
const DROP_GAP: f32 = 6.0;

fn ease_in_cubic(t: f32) -> f32 {
    t * t * t
}

fn ease_out_quint(t: f32) -> f32 {
    1.0 - (1.0 - t).powi(5)
}

pub(crate) type Action = Rc<dyn Fn(&mut Desktop, &mut Window, &mut Context<Desktop>)>;

#[derive(Clone, Copy, Default)]
pub(crate) struct Mark {
    pub checked: bool,
    pub danger: bool,
    pub disabled: bool,
}

impl Mark {
    pub fn checked(checked: bool) -> Self {
        Self {
            checked,
            ..Self::default()
        }
    }

    pub fn disabled(disabled: bool) -> Self {
        Self {
            disabled,
            ..Self::default()
        }
    }
}

pub(crate) enum Entry {
    Item {
        label: SharedString,
        glyph: Option<Glyph>,
        mark: Mark,
        action: Action,
    },
    Submenu {
        label: SharedString,
        glyph: Glyph,
        entries: Rc<[Entry]>,
    },
    Caption(SharedString),
    Gap,
}

impl Entry {
    pub fn item(
        label: impl Into<SharedString>,
        glyph: Option<Glyph>,
        mark: Mark,
        action: impl Fn(&mut Desktop, &mut Window, &mut Context<Desktop>) + 'static,
    ) -> Self {
        Self::Item {
            label: label.into(),
            glyph,
            mark,
            action: Rc::new(action),
        }
    }
}

/// Where an open menu hangs from.
#[derive(Clone, Copy, PartialEq)]
pub(crate) enum Host {
    /// A context menu, at the pointer.
    Pointer(Point<Pixels>),
    /// A menu hanging off the control with this id.
    Anchor(&'static str),
}

pub(crate) struct OpenMenu {
    host: Host,
    entries: Rc<[Entry]>,
    width: f32,
    /// Bumped per opening so the panel replays its entrance.
    epoch: usize,
    submenu: Option<usize>,
    /// Fading out: still drawn, but no longer takes input.
    closing: bool,
}

impl Desktop {
    pub(crate) fn open_menu(
        &mut self,
        host: Host,
        width: f32,
        entries: Vec<Entry>,
        cx: &mut Context<Desktop>,
    ) {
        self.menu_epoch = self.menu_epoch.wrapping_add(1);
        self.menu = Some(OpenMenu {
            host,
            entries: entries.into(),
            width,
            epoch: self.menu_epoch,
            submenu: None,
            closing: false,
        });
        cx.notify();
    }

    /// Starts the menu fading out; returns whether one was open.
    pub(crate) fn close_menu(&mut self, cx: &mut Context<Desktop>) -> bool {
        let Some(menu) = self.menu.as_mut().filter(|menu| !menu.closing) else {
            return false;
        };
        menu.closing = true;
        menu.submenu = None;
        let epoch = menu.epoch;
        cx.notify();
        cx.spawn(async move |this, cx| {
            gpui::Timer::after(motion::MENU_OUT).await;
            let _ = this.update(cx, |app, cx| {
                // A menu opened meanwhile is a new epoch and stays.
                if app
                    .menu
                    .as_ref()
                    .is_some_and(|menu| menu.epoch == epoch && menu.closing)
                {
                    app.menu = None;
                    cx.notify();
                }
            });
        })
        .detach();
        true
    }

    pub(crate) fn menu_open_at(&self, id: &'static str) -> bool {
        self.menu
            .as_ref()
            .is_some_and(|menu| !menu.closing && menu.host == Host::Anchor(id))
    }

    fn set_submenu(&mut self, index: Option<usize>, cx: &mut Context<Desktop>) {
        if let Some(menu) = self.menu.as_mut()
            && !menu.closing
            && menu.submenu != index
        {
            menu.submenu = index;
            cx.notify();
        }
    }
}

/// The context menu and the click-away catcher behind any open menu, drawn over the window.
pub(crate) fn overlay(app: &Desktop, window: &Window, cx: &Context<Desktop>) -> Vec<AnyElement> {
    let Some(menu) = app.menu.as_ref() else {
        return Vec::new();
    };
    // A press anywhere else only closes the menu, the way native menus behave. A closing
    // menu lets presses through, so the next click lands where it was aimed.
    let catcher = deferred(
        div()
            .id("menu-catcher")
            .absolute()
            .top_0()
            .left_0()
            .size_full()
            .occlude()
            .on_any_mouse_down(cx.listener(|app, _, _, cx| {
                app.close_menu(cx);
            }))
            .on_scroll_wheel(cx.listener(|app, _, _, cx| {
                app.close_menu(cx);
            })),
    )
    .with_priority(1)
    .into_any_element();
    let mut layers = Vec::new();
    if !menu.closing {
        layers.push(catcher);
    }
    let Host::Pointer(position) = menu.host else {
        return layers;
    };
    let viewport = window.viewport_size();
    let flip = position.x + px(menu.width * 2.0 + EDGE) > viewport.width;
    let low = position.y > viewport.height / 2.0;
    let layer = deferred(
        anchored()
            .position(position)
            .snap_to_window_with_margin(px(EDGE))
            .child(panel(menu, flip, low, Drift::Down, cx)),
    )
    .with_priority(2)
    .into_any_element();
    layers.push(layer);
    layers
}

/// The dropdown for the control `id`, when open. Put it in a `relative` wrapper around the
/// control, so it hangs from the control's bottom right corner.
pub(crate) fn dropdown(
    app: &Desktop,
    id: &'static str,
    cx: &Context<Desktop>,
) -> Option<AnyElement> {
    let menu = app
        .menu
        .as_ref()
        .filter(|menu| menu.host == Host::Anchor(id))?;
    Some(
        div()
            .absolute()
            .right_0()
            .top(gpui::relative(1.0))
            .child(
                deferred(
                    anchored()
                        .anchor(Corner::TopRight)
                        .snap_to_window_with_margin(px(EDGE))
                        .child(div().pt(px(DROP_GAP)).child(panel(
                            menu,
                            true,
                            false,
                            Drift::Down,
                            cx,
                        ))),
                )
                .with_priority(2),
            )
            .into_any_element(),
    )
}

/// A pill that opens a dropdown of `entries`, showing `label` as the current choice.
pub(crate) struct DropdownButton {
    pub id: &'static str,
    pub icon: Option<Glyph>,
    pub label: SharedString,
    pub tooltip: Option<&'static str>,
    pub width: f32,
    pub disabled: bool,
}

impl DropdownButton {
    pub fn render(
        self,
        app: &Desktop,
        entries: impl Fn(&Desktop) -> Vec<Entry> + 'static,
        cx: &Context<Desktop>,
    ) -> gpui::Div {
        let Self { id, width, .. } = self;
        let open = app.menu_open_at(id);
        let style = ButtonCustomVariant::new(cx)
            .color(
                rgb(if open {
                    color::raised()
                } else {
                    color::surface()
                })
                .into(),
            )
            .foreground(rgb(color::TEXT).into())
            .hover(rgb(color::raised()).into())
            .active(rgb(color::raised()).into());
        let button = Button::new(id)
            .custom(style)
            .rounded(ButtonRounded::Size(px(PILL_HEIGHT)))
            .when_some(self.icon, |button, icon| button.icon(glyph(icon)))
            .label(self.label)
            .when_some(self.tooltip.filter(|_| !open), |button, tooltip| {
                button.tooltip(tooltip)
            })
            .dropdown_caret(true)
            .disabled(self.disabled)
            .on_click(cx.listener(move |app, _, _, cx| {
                if !app.close_menu(cx) {
                    app.open_menu(Host::Anchor(id), width, entries(app), cx);
                }
            }));
        div()
            .relative()
            .flex_none()
            .child(button)
            .children(dropdown(app, id, cx))
    }
}

/// Like `dropdown`, but opening up and to the right, for controls along the window's lower edge.
pub(crate) fn dropup(app: &Desktop, id: &'static str, cx: &Context<Desktop>) -> Option<AnyElement> {
    let menu = app
        .menu
        .as_ref()
        .filter(|menu| menu.host == Host::Anchor(id))?;
    Some(
        div()
            .absolute()
            .left_0()
            .top_0()
            .child(
                deferred(
                    anchored()
                        .anchor(Corner::BottomLeft)
                        .snap_to_window_with_margin(px(EDGE))
                        .child(div().pb(px(DROP_GAP)).child(panel(
                            menu,
                            false,
                            true,
                            Drift::Up,
                            cx,
                        ))),
                )
                .with_priority(2),
            )
            .into_any_element(),
    )
}

#[derive(Clone, Copy)]
enum Drift {
    Down,
    Up,
    Left,
    Right,
}

fn panel(
    menu: &OpenMenu,
    flip: bool,
    low: bool,
    drift: Drift,
    cx: &Context<Desktop>,
) -> AnyElement {
    let rows = menu.entries.iter().enumerate().map(|(index, entry)| {
        let open = menu.submenu == Some(index);
        let item = row(entry, index, open, false, cx);
        let Entry::Submenu { entries, .. } = entry else {
            return item;
        };
        if !open {
            return item;
        }
        let sub = shell(
            ("submenu", menu.epoch.wrapping_mul(64).wrapping_add(index)),
            menu.width,
            if flip { Drift::Left } else { Drift::Right },
            entries
                .iter()
                .enumerate()
                .map(|(index, entry)| row(entry, index, false, true, cx))
                .collect(),
            true,
            false,
        );
        // Beside its row, over the panel's padding, like a native submenu.
        let holder = div()
            .absolute()
            .map(|holder| {
                if flip {
                    holder.right(px(menu.width - PAD))
                } else {
                    holder.left(px(menu.width - PAD))
                }
            })
            .map(|holder| {
                if low {
                    holder.bottom(px(-PAD))
                } else {
                    holder.top(px(-PAD))
                }
            })
            .child(sub);
        div()
            .relative()
            .child(item)
            .child(holder)
            .into_any_element()
    });
    shell(
        (
            if menu.closing { "menu-out" } else { "menu" },
            menu.epoch.wrapping_mul(64),
        ),
        menu.width,
        drift,
        rows.collect(),
        false,
        menu.closing,
    )
}

fn shell(
    id: (&'static str, usize),
    width: f32,
    drift: Drift,
    rows: Vec<AnyElement>,
    scrolls: bool,
    closing: bool,
) -> AnyElement {
    let (duration, easing): (_, fn(f32) -> f32) = if closing {
        (motion::MENU_OUT, ease_in_cubic)
    } else {
        (motion::MENU, ease_out_quint)
    };
    div()
        .id(id)
        .occlude()
        .w(px(width))
        .p(px(PAD))
        .flex()
        .flex_col()
        .rounded(px(MENU_RADIUS))
        .bg(rgb(color::surface()))
        .shadow_xl()
        .when(scrolls, |panel| {
            panel.max_h(px(SUBMENU_MAX_HEIGHT)).overflow_y_scroll()
        })
        .children(rows)
        .with_animation(
            id,
            Animation::new(duration).with_easing(easing),
            move |panel, delta| {
                // Closing runs the entrance backwards, but only half the drift, so it reads
                // as settling away rather than flying off.
                let shown = if closing { 1.0 - delta } else { delta };
                let travel = if closing { DRIFT / 2.0 } else { DRIFT };
                let away = px(travel * (1.0 - shown));
                let panel = panel.opacity(shown);
                // Margins on both sides cancel, so only the panel moves, never its layout.
                match drift {
                    Drift::Down => panel.mt(-away).mb(away),
                    Drift::Up => panel.mt(away).mb(-away),
                    Drift::Right => panel.ml(-away).mr(away),
                    Drift::Left => panel.ml(away).mr(-away),
                }
            },
        )
        .into_any_element()
}

/// `nested` rows live in a submenu, so hovering them keeps that submenu open.
fn row(entry: &Entry, index: usize, open: bool, nested: bool, cx: &Context<Desktop>) -> AnyElement {
    match entry {
        Entry::Gap => div().h(px(GAP)).flex_none().into_any_element(),
        Entry::Caption(text) => div()
            .px_2p5()
            .pt_2()
            .pb_1()
            .text_size(px(CAPTION_SIZE))
            .font_weight(FontWeight::BOLD)
            .text_color(rgb(color::DIM))
            .child(text.to_uppercase())
            .into_any_element(),
        Entry::Item {
            label,
            glyph,
            mark,
            action,
        } => {
            let action = action.clone();
            let mark = *mark;
            base(index, label.clone(), *glyph, mark, false)
                .when(!nested, |row| {
                    row.on_hover(cx.listener(|app, hovered: &bool, _, cx| {
                        if *hovered {
                            app.set_submenu(None, cx);
                        }
                    }))
                })
                .when(!mark.disabled, |row| {
                    row.on_click(cx.listener(move |app, _, window, cx| {
                        // A row of a menu already fading out no longer acts.
                        if app.close_menu(cx) {
                            action(app, window, cx);
                        }
                    }))
                })
                .into_any_element()
        }
        Entry::Submenu { label, glyph, .. } => {
            base(index, label.clone(), Some(*glyph), Mark::default(), open)
                .child(
                    Glyph::ChevronRight
                        .icon()
                        .size(px(CHECK))
                        .flex_none()
                        .text_color(rgb(color::MUTED)),
                )
                .on_hover(cx.listener(move |app, hovered: &bool, _, cx| {
                    if *hovered {
                        app.set_submenu(Some(index), cx);
                    }
                }))
                .on_mouse_down(
                    MouseButton::Left,
                    cx.listener(move |app, _, _, cx| app.set_submenu(Some(index), cx)),
                )
                .into_any_element()
        }
    }
}

fn base(
    index: usize,
    label: SharedString,
    glyph: Option<Glyph>,
    mark: Mark,
    open: bool,
) -> gpui::Stateful<gpui::Div> {
    let tone = if mark.disabled {
        color::DIM
    } else if mark.danger {
        color::DANGER
    } else if mark.checked {
        color::accent_text()
    } else {
        color::TEXT
    };
    let glyph_tone = if mark.disabled || mark.danger || mark.checked {
        tone
    } else {
        color::MUTED
    };
    div()
        .id(("menu-row", index))
        .h(px(ROW_HEIGHT))
        .flex_none()
        .px_2p5()
        .flex()
        .items_center()
        .gap_2p5()
        .rounded_lg()
        .text_sm()
        .when(open, |row| row.bg(rgb(color::raised())))
        .when(!mark.disabled, |row| {
            row.cursor_pointer()
                .hover(|row| row.bg(rgb(color::raised())))
        })
        .children(glyph.map(|glyph| {
            glyph
                .icon()
                .size(px(GLYPH))
                .flex_none()
                .text_color(rgb(glyph_tone))
        }))
        .child(
            div()
                .flex_1()
                .min_w_0()
                .truncate()
                .font_weight(if mark.checked {
                    FontWeight::SEMIBOLD
                } else {
                    FontWeight::MEDIUM
                })
                .text_color(rgb(tone))
                .child(label),
        )
        .when(mark.checked, |row| {
            row.child(
                Glyph::Check
                    .icon()
                    .size(px(CHECK))
                    .flex_none()
                    .text_color(rgb(color::accent_text())),
            )
        })
}
