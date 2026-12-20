//! Window colours, retinted from the playing track's cover.

use std::{
    sync::atomic::{AtomicU32, Ordering::Relaxed},
    time::{Duration, Instant},
};

use gpui::{App, rgb};
use gpui_component::Theme as ComponentTheme;

const FADE: Duration = Duration::from_millis(700);
const BASE_ACCENT: [u8; 3] = [0xf9, 0x91, 0xb4];

const SLOTS: usize = 12;

#[derive(Clone, Copy, PartialEq)]
pub struct Palette([u32; SLOTS]);

impl Palette {
    pub const BASE: Self = Self::from_accent(BASE_ACCENT);

    // Surfaces take only a trace of the accent so text contrast stays fixed across covers.
    pub const fn from_accent(accent: [u8; 3]) -> Self {
        Self([
            pack(accent),
            pack(mix([0, 0, 0], accent, 0.16)),
            // Main content column.
            pack(mix(unpack(0x141417), accent, 0.03)),
            // Side columns and the transport: a step darker than the content, which is what
            // separates the columns instead of lines or gaps.
            pack(mix(unpack(0x0b0b0e), accent, 0.02)),
            pack(mix(unpack(0x222228), accent, 0.06)),
            pack(mix(unpack(0x1c1c21), accent, 0.05)),
            pack(mix(unpack(0x2c2c33), accent, 0.10)),
            pack(mix(unpack(0x1c1c22), accent, 0.22)),
            // The lyrics stage is the one place the cover colour fills a whole block.
            pack(mix(unpack(0x0c0d10), accent, 0.32)),
            pack(mix(unpack(0x0b0b0e), accent, 0.02)),
            // Fallback backdrop when a cover has no art to blur.
            pack(mix(unpack(0x141417), accent, 0.40)),
            // Accent kept readable as text on the darkest surfaces.
            pack(mix(accent, [0xff, 0xff, 0xff], 0.18)),
        ])
    }

    fn lerp(self, other: Self, t: f32) -> Self {
        let mut out = self.0;
        for (slot, (from, to)) in out.iter_mut().zip(self.0.into_iter().zip(other.0)) {
            *slot = pack(mix(unpack(from), unpack(to), t));
        }
        Self(out)
    }
}

const fn pack([r, g, b]: [u8; 3]) -> u32 {
    (r as u32) << 16 | (g as u32) << 8 | b as u32
}

const fn unpack(value: u32) -> [u8; 3] {
    [(value >> 16) as u8, (value >> 8) as u8, value as u8]
}

const fn mix(from: [u8; 3], to: [u8; 3], t: f32) -> [u8; 3] {
    const fn channel(from: u8, to: u8, t: f32) -> u8 {
        (from as f32 + (to as f32 - from as f32) * t + 0.5) as u8
    }
    [
        channel(from[0], to[0], t),
        channel(from[1], to[1], t),
        channel(from[2], to[2], t),
    ]
}

static CURRENT: [AtomicU32; SLOTS] = {
    let base = Palette::BASE.0;
    let mut slots = [const { AtomicU32::new(0) }; SLOTS];
    let mut index = 0;
    while index < SLOTS {
        slots[index] = AtomicU32::new(base[index]);
        index += 1;
    }
    slots
};

pub mod color {
    use super::CURRENT;
    use std::sync::atomic::Ordering::Relaxed;

    pub const TEXT: u32 = 0xf7f4ef;
    pub const MUTED: u32 = 0xa3a5b0;
    pub const DIM: u32 = 0x666874;
    /// Destructive actions, such as deleting a file.
    pub const DANGER: u32 = 0xff6b78;

    pub fn accent() -> u32 {
        CURRENT[0].load(Relaxed)
    }
    /// Foreground on an accent fill.
    pub fn ink() -> u32 {
        CURRENT[1].load(Relaxed)
    }
    pub fn canvas() -> u32 {
        CURRENT[2].load(Relaxed)
    }
    pub fn sidebar() -> u32 {
        CURRENT[3].load(Relaxed)
    }
    pub fn surface() -> u32 {
        CURRENT[4].load(Relaxed)
    }
    pub fn hover() -> u32 {
        CURRENT[5].load(Relaxed)
    }
    pub fn raised() -> u32 {
        CURRENT[6].load(Relaxed)
    }
    pub fn selected() -> u32 {
        CURRENT[7].load(Relaxed)
    }
    /// Backdrop of the lyrics view.
    pub fn stage() -> u32 {
        CURRENT[8].load(Relaxed)
    }
    /// Window backdrop behind the panels and the transport.
    pub fn frame() -> u32 {
        CURRENT[9].load(Relaxed)
    }
    /// Top of the main panel's cover-derived backdrop.
    pub fn glow() -> u32 {
        CURRENT[10].load(Relaxed)
    }
    /// Accent for text and small glyphs on dark surfaces.
    pub fn accent_text() -> u32 {
        CURRENT[11].load(Relaxed)
    }
}

pub struct Theme {
    from: Palette,
    to: Palette,
    started: Instant,
    applied: Option<Palette>,
}

impl Default for Theme {
    fn default() -> Self {
        Self {
            from: Palette::BASE,
            to: Palette::BASE,
            started: Instant::now(),
            applied: None,
        }
    }
}

impl Theme {
    pub fn target(&mut self, palette: Palette) {
        if palette != self.to {
            self.from = self.applied.unwrap_or(self.from);
            self.to = palette;
            self.started = Instant::now();
        }
    }

    /// The palette most recently published, so cached views can tell when to repaint.
    pub fn applied(&self) -> Option<Palette> {
        self.applied
    }

    /// Publishes this frame's colours. Returns true while a fade is still running.
    pub fn apply(&mut self, cx: &mut App) -> bool {
        let t = (self.started.elapsed().as_secs_f32() / FADE.as_secs_f32()).min(1.0);
        let eased = t * t * (3.0 - 2.0 * t);
        let palette = self.from.lerp(self.to, eased);
        if self.applied != Some(palette) {
            for (slot, value) in CURRENT.iter().zip(palette.0) {
                slot.store(value, Relaxed);
            }
            let colors = &mut ComponentTheme::global_mut(cx).colors;
            colors.primary = rgb(color::accent()).into();
            colors.primary_hover = rgb(color::accent()).into();
            colors.primary_active = rgb(color::accent()).into();
            colors.primary_foreground = rgb(color::ink()).into();
            colors.accent = rgb(color::raised()).into();
            colors.secondary = rgb(color::surface()).into();
            colors.secondary_hover = rgb(color::raised()).into();
            colors.secondary_active = rgb(color::raised()).into();
            colors.list_hover = rgb(color::hover()).into();
            colors.switch = rgb(color::raised()).into();
            colors.slider_bar = rgb(color::TEXT).into();
            colors.background = rgb(color::canvas()).into();
            colors.popover = rgb(color::surface()).into();
            // Popovers and dialogs separate by fill and shadow, never an outline.
            colors.border = rgb(color::surface()).into();
            colors.caret = rgb(color::accent()).into();
            colors.selection = rgb(color::selected()).into();
            colors.scrollbar_thumb = rgb(color::raised()).into();
            self.applied = Some(palette);
        }
        t < 1.0
    }
}

/// Durations shared by every desktop transition.
pub mod motion {
    use std::time::Duration;

    pub const ENTER: Duration = Duration::from_millis(280);
    pub const SWAP: Duration = Duration::from_millis(200);
    /// A popover menu settling into place.
    pub const MENU: Duration = Duration::from_millis(170);
    /// A popover menu fading away; quicker than it opens, so dismissal never lags.
    pub const MENU_OUT: Duration = Duration::from_millis(120);
    /// A hover pose easing back once the pointer leaves.
    pub const HOVER_OUT: Duration = Duration::from_millis(180);
    /// A control's quick acknowledgement of a press, out and back.
    pub const NUDGE: Duration = Duration::from_millis(260);
    /// A heart's pop when a track is favourited.
    pub const HEART: Duration = Duration::from_millis(420);
    pub const COVER: Duration = Duration::from_millis(420);
    pub const STAGE: Duration = Duration::from_millis(340);
    /// The now-playing card growing into the full cover, or folding back into a row.
    pub const MORPH: Duration = Duration::from_millis(560);
    // Unequal periods keep the now-playing bars from moving in lockstep.
    pub const EQUALIZER: [Duration; 3] = [
        Duration::from_millis(760),
        Duration::from_millis(1040),
        Duration::from_millis(880),
    ];
    /// Distance a page or panel rises while it fades in.
    pub const RISE: f32 = 10.0;

    /// Big moves: a quick launch that spends most of its time settling.
    pub fn emphasized(t: f32) -> f32 {
        cubic_bezier(0.2, 0.0, 0.0, 1.0, t)
    }

    /// CSS-style cubic bezier from (0,0) to (1,1); solves x for t, then returns y.
    fn cubic_bezier(x1: f32, y1: f32, x2: f32, y2: f32, x: f32) -> f32 {
        let x = x.clamp(0.0, 1.0);
        let curve = |a: f32, b: f32, s: f32| {
            let inverse = 1.0 - s;
            3.0 * inverse * inverse * s * a + 3.0 * inverse * s * s * b + s * s * s
        };
        let slope = |a: f32, b: f32, s: f32| {
            let inverse = 1.0 - s;
            3.0 * inverse * inverse * a + 6.0 * inverse * s * (b - a) + 3.0 * s * s * (1.0 - b)
        };
        let mut s = x;
        for _ in 0..8 {
            let error = curve(x1, x2, s) - x;
            if error.abs() < 1e-5 {
                break;
            }
            let d = slope(x1, x2, s);
            if d.abs() < 1e-6 {
                break;
            }
            s = (s - error / d).clamp(0.0, 1.0);
        }
        // Newton stalls on flat stretches; bisection always lands.
        if (curve(x1, x2, s) - x).abs() > 1e-3 {
            let (mut low, mut high) = (0.0, 1.0);
            for _ in 0..24 {
                s = (low + high) / 2.0;
                if curve(x1, x2, s) < x {
                    low = s;
                } else {
                    high = s;
                }
            }
        }
        curve(y1, y2, s)
    }
}
