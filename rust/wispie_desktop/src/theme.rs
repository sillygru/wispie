//! Window colours, retinted from the playing track's cover.

use std::{
    sync::atomic::{AtomicU32, Ordering::Relaxed},
    time::{Duration, Instant},
};

use gpui::{App, rgb};
use gpui_component::Theme as ComponentTheme;

const FADE: Duration = Duration::from_millis(700);
const BASE_ACCENT: [u8; 3] = [0xff, 0xa8, 0x83];

#[derive(Clone, Copy, PartialEq)]
pub struct Palette([u32; 9]);

impl Palette {
    pub const BASE: Self = Self::from_accent(BASE_ACCENT);

    // Surfaces take only a trace of the accent so text contrast stays fixed across covers.
    pub const fn from_accent(accent: [u8; 3]) -> Self {
        Self([
            pack(accent),
            pack(mix([0, 0, 0], accent, 0.16)),
            pack(mix(unpack(0x101114), accent, 0.035)),
            pack(mix(unpack(0x17181c), accent, 0.045)),
            pack(mix(unpack(0x212228), accent, 0.06)),
            pack(mix(unpack(0x1d1e23), accent, 0.05)),
            pack(mix(unpack(0x2a2b32), accent, 0.08)),
            pack(mix(unpack(0x1b1c21), accent, 0.14)),
            // The lyrics stage is the one place the cover colour fills a whole block.
            pack(mix(unpack(0x0e0f12), accent, 0.30)),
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

static CURRENT: [AtomicU32; 9] = {
    let base = Palette::BASE.0;
    [
        AtomicU32::new(base[0]),
        AtomicU32::new(base[1]),
        AtomicU32::new(base[2]),
        AtomicU32::new(base[3]),
        AtomicU32::new(base[4]),
        AtomicU32::new(base[5]),
        AtomicU32::new(base[6]),
        AtomicU32::new(base[7]),
        AtomicU32::new(base[8]),
    ]
};

pub mod color {
    use super::CURRENT;
    use std::sync::atomic::Ordering::Relaxed;

    pub const TEXT: u32 = 0xf5f2ed;
    pub const MUTED: u32 = 0x9c9ea8;
    pub const DIM: u32 = 0x5d5f69;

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
            colors.background = rgb(color::canvas()).into();
            colors.popover = rgb(color::surface()).into();
            colors.caret = rgb(color::accent()).into();
            colors.selection = rgb(color::selected()).into();
            colors.scrollbar_thumb = rgb(color::raised()).into();
            self.applied = Some(palette);
        }
        t < 1.0
    }
}
