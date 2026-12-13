use std::{collections::HashMap, path::PathBuf, sync::Arc};

use gpui::{App, Asset, RenderImage, Window};
use wispie_core::{LibraryTrack, cover_accent, load_cover_thumbnail};

use crate::{library::local_path, settings::APP_ID};

const SMALL_EDGE: u32 = 96;
const LARGE_EDGE: u32 = 384;
const SMALL_LIMIT: usize = 256;
const LARGE_LIMIT: usize = 8;
const LOAD_LIMIT: usize = 6;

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
                return false;
            }
            true
        });
        if self.invalidate {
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
        let edge = if large { LARGE_EDGE } else { SMALL_EDGE };
        self.request(Source::new(track, edge), edge, window, cx)?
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
        let limit = if edge == LARGE_EDGE {
            LARGE_LIMIT
        } else {
            SMALL_LIMIT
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
