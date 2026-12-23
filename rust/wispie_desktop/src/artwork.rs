use std::{collections::HashMap, path::PathBuf, sync::Arc};

use gpui::{App, Asset, RenderImage, Window};
use wispie_core::{LibraryTrack, cover_accent, load_cover_thumbnail};

use crate::{library::local_path, settings::APP_ID};

const SMALL_EDGE: u32 = 96;
const CARD_EDGE: u32 = 256;
const LARGE_EDGE: u32 = 384;
const SMALL_LIMIT: usize = 256;
// Enough for a screenful of grid cards plus the rows just scrolled past.
const CARD_LIMIT: usize = 96;
const LARGE_LIMIT: usize = 8;
const LOAD_LIMIT: usize = 6;
// Blurred small and stretched, so the GPU's filtering finishes the blur for free.
const AMBIENT_EDGE: u32 = 40;
const AMBIENT_SIGMA: f32 = 4.5;
// Keeps white text legible over bright covers.
const AMBIENT_BRIGHTNESS: f32 = 0.62;
const AMBIENT_SATURATION: f32 = 1.25;

// Keyed by track and cover together: a folder cover is shared by every track beside it.
#[derive(Clone, PartialEq, Eq, Hash)]
struct Source {
    track: String,
    cover: Option<String>,
    edge: u32,
}

impl Source {
    fn new(track: &LibraryTrack, edge: u32) -> Self {
        let cover = track
            .cover
            .as_ref()
            .filter(|path| !path.is_empty() && (!path.contains("://") || path.starts_with("file:")))
            .cloned();
        Self {
            track: track.path.clone(),
            cover,
            edge,
        }
    }

    fn load(&self) -> Option<image::RgbaImage> {
        let track = local_path(&self.track);
        let stored = self.cover.as_deref().and_then(local_path);
        let cache = cache_directory();
        load_cover_thumbnail(
            track.as_deref(),
            stored.as_deref(),
            cache.as_deref(),
            self.edge,
        )
    }
}

struct Thumbnail;

impl Asset for Thumbnail {
    type Source = Source;
    type Output = Option<Arc<RenderImage>>;

    #[allow(
        clippy::manual_async_fn,
        reason = "The future must not capture the GPUI app"
    )]
    fn load(source: Source, _: &mut App) -> impl Future<Output = Self::Output> + Send + 'static {
        async move {
            let mut pixels = source.load()?;
            for pixel in pixels.pixels_mut() {
                pixel.0.swap(0, 2);
            }
            Some(Arc::new(RenderImage::new([image::Frame::new(pixels)])))
        }
    }
}

/// The cover blurred into a colour field for the panel backdrops.
struct Ambient;

impl Asset for Ambient {
    type Source = Source;
    type Output = Option<Arc<RenderImage>>;

    #[allow(
        clippy::manual_async_fn,
        reason = "The future must not capture the GPUI app"
    )]
    fn load(source: Source, _: &mut App) -> impl Future<Output = Self::Output> + Send + 'static {
        async move {
            let pixels = source.load()?;
            let small = image::imageops::resize(
                &pixels,
                AMBIENT_EDGE,
                AMBIENT_EDGE,
                image::imageops::FilterType::Triangle,
            );
            let mut field = image::imageops::blur(&small, AMBIENT_SIGMA);
            for pixel in field.pixels_mut() {
                let [r, g, b, _] = pixel.0.map(f32::from);
                let luma = 0.299 * r + 0.587 * g + 0.114 * b;
                let tone = |channel: f32| {
                    ((luma + (channel - luma) * AMBIENT_SATURATION) * AMBIENT_BRIGHTNESS)
                        .clamp(0.0, 255.0) as u8
                };
                // RenderImage wants BGRA.
                pixel.0 = [tone(b), tone(g), tone(r), 255];
            }
            Some(Arc::new(RenderImage::new([image::Frame::new(field)])))
        }
    }
}

struct Accent;

impl Asset for Accent {
    type Source = Source;
    type Output = Option<([u8; 3], bool)>;

    #[allow(
        clippy::manual_async_fn,
        reason = "The future must not capture the GPUI app"
    )]
    fn load(source: Source, _: &mut App) -> impl Future<Output = Self::Output> + Send + 'static {
        async move {
            let pixels = source.load()?;
            Some(cover_accent(&pixels))
        }
    }
}

pub fn cache_directory() -> Option<PathBuf> {
    dirs::cache_dir().map(|directory| directory.join(APP_ID))
}

#[derive(Default)]
pub struct Artwork {
    entries: HashMap<Source, Entry>,
    pending: usize,
    clock: u64,
    pub invalidate: bool,
    ambient: [Option<(Source, Arc<RenderImage>)>; 2],
}

/// Which backdrop a blurred cover feeds; each keeps its own so they never evict each other.
#[derive(Clone, Copy)]
pub enum Ambience {
    Playing,
    Page,
}

/// The rendition a cover is drawn at.
#[derive(Clone, Copy)]
pub enum Size {
    Thumb,
    Card,
    Large,
}

struct Entry {
    last_used: u64,
    pending: bool,
}

impl Artwork {
    pub fn prepare(&mut self, window: &mut Window, cx: &mut App) {
        self.entries.retain(|source, entry| {
            let asset = (entry.pending || self.invalidate)
                .then(|| window.get_asset::<Thumbnail>(source, cx))
                .flatten();
            if entry.pending && asset.is_some() {
                self.pending -= 1;
                entry.pending = false;
            }
            if self.invalidate {
                if let Some(Some(image)) = asset {
                    cx.drop_image(image, Some(window));
                }
                cx.remove_asset::<Thumbnail>(source);
                cx.remove_asset::<Accent>(source);
                return false;
            }
            true
        });
        if self.invalidate {
            self.drop_ambient(0, window, cx);
            self.drop_ambient(1, window, cx);
            self.pending = 0;
            self.invalidate = false;
        }
    }

    pub fn get(
        &mut self,
        track: &LibraryTrack,
        large: bool,
        window: &mut Window,
        cx: &mut App,
    ) -> Option<Arc<RenderImage>> {
        self.sized(
            track,
            if large { Size::Large } else { Size::Thumb },
            window,
            cx,
        )
    }

    pub fn sized(
        &mut self,
        track: &LibraryTrack,
        size: Size,
        window: &mut Window,
        cx: &mut App,
    ) -> Option<Arc<RenderImage>> {
        let edge = match size {
            Size::Thumb => SMALL_EDGE,
            Size::Card => CARD_EDGE,
            Size::Large => LARGE_EDGE,
        };
        self.request(Source::new(track, edge), edge, window, cx)?
    }

    pub fn ambient(
        &mut self,
        slot: Ambience,
        track: Option<&LibraryTrack>,
        window: &mut Window,
        cx: &mut App,
    ) -> Option<Arc<RenderImage>> {
        let slot = slot as usize;
        let Some(track) = track else {
            self.drop_ambient(slot, window, cx);
            return None;
        };
        let source = Source::new(track, SMALL_EDGE);
        if let Some((shown, image)) = &self.ambient[slot]
            && *shown == source
        {
            return Some(image.clone());
        }
        match window.use_asset::<Ambient>(&source, cx) {
            Some(Some(image)) => {
                self.drop_ambient(slot, window, cx);
                self.ambient[slot] = Some((source, image.clone()));
                Some(image)
            }
            Some(None) => {
                self.drop_ambient(slot, window, cx);
                None
            }
            None => self.ambient[slot].as_ref().map(|(_, image)| image.clone()),
        }
    }

    fn drop_ambient(&mut self, slot: usize, window: &mut Window, cx: &mut App) {
        let Some((source, image)) = self.ambient[slot].take() else {
            return;
        };
        // Both slots can show the same cover; the asset goes only when neither does.
        if self
            .ambient
            .iter()
            .flatten()
            .any(|(other, _)| *other == source)
        {
            return;
        }
        cx.drop_image(image, Some(window));
        cx.remove_asset::<Ambient>(&source);
    }

    /// The cover's accent colour and whether it was neutral; `None` until it is known.
    pub fn accent(
        &self,
        track: &LibraryTrack,
        window: &mut Window,
        cx: &mut App,
    ) -> Option<Option<([u8; 3], bool)>> {
        window.use_asset::<Accent>(&Source::new(track, SMALL_EDGE), cx)
    }

    fn request(
        &mut self,
        source: Source,
        edge: u32,
        window: &mut Window,
        cx: &mut App,
    ) -> Option<Option<Arc<RenderImage>>> {
        self.clock += 1;
        if let Some(entry) = self.entries.get_mut(&source) {
            entry.last_used = self.clock;
            return window.use_asset::<Thumbnail>(&source, cx);
        }
        if self.pending >= LOAD_LIMIT {
            return None;
        }
        let limit = match edge {
            LARGE_EDGE => LARGE_LIMIT,
            CARD_EDGE => CARD_LIMIT,
            _ => SMALL_LIMIT,
        };
        let bucket = self
            .entries
            .iter()
            .filter(|(source, _)| source.edge == edge);
        if bucket.clone().count() >= limit
            && let Some((old_source, _)) = bucket
                .filter(|(_, entry)| !entry.pending)
                .min_by_key(|(_, entry)| entry.last_used)
        {
            let old_source = old_source.clone();
            if let Some(Some(image)) = window.get_asset::<Thumbnail>(&old_source, cx) {
                cx.drop_image(image, Some(window));
            }
            cx.remove_asset::<Thumbnail>(&old_source);
            self.entries.remove(&old_source);
        }
        let asset = window.use_asset::<Thumbnail>(&source, cx);
        self.entries.insert(
            source,
            Entry {
                last_used: self.clock,
                pending: asset.is_none(),
            },
        );
        self.pending += usize::from(asset.is_none());
        asset
    }
}
