use crate::{
    cache_layout::{trim_cache_files, CacheName, Pruned},
    cover, formats,
    image_sig::recover_embedded_cover,
    meta,
};
use image::codecs::png::PngEncoder;
use image::{DynamicImage, ImageEncoder, RgbaImage};
use libjpeg_turbo_rs::{Decoder, PixelFormat, ScalingFactor, Subsampling};
use std::{
    fs,
    path::Path,
    sync::atomic::{AtomicUsize, Ordering},
    time::UNIX_EPOCH,
};

const CACHE_DIRECTORY: &str = "cover_thumbnails_v1";
const DISK_BUDGET: u64 = 128 * 1024 * 1024;
static WRITES: AtomicUsize = AtomicUsize::new(0);

pub fn prune_cover_thumbnails(cache: &Path) {
    trim(&cache.join(CACHE_DIRECTORY));
}

fn trim(cache: &Path) {
    let Ok(entries) = fs::read_dir(cache) else {
        return;
    };
    let mut total = 0;
    let mut files = Vec::new();
    for entry in entries.flatten() {
        let path = entry.path();
        if path.extension().is_none_or(|ext| ext != "img") {
            continue;
        }
        let Ok(metadata) = entry.metadata() else {
            continue;
        };
        total += metadata.len();
        files.push((metadata.modified().ok(), path, metadata.len()));
    }
    trim_cache_files(files, total, DISK_BUDGET, &mut Pruned::default());
}

/// Reads or creates a display-sized cover. The derivative is invalidated when
/// its source changes, independently of the full-size library cover cache.
pub fn load_cover_thumbnail(
    track: Option<&Path>,
    stored: Option<&Path>,
    cache: Option<&Path>,
    edge: u32,
) -> Option<RgbaImage> {
    let edge = edge.clamp(1, cover::MAX_COVER_DIMENSION);
    let cache = cache.map(|path| path.join(CACHE_DIRECTORY));
    let cache = cache.as_deref();
    let from_file = |path: &Path| thumbnail_from_file(path, cache, edge);
    let track = track.filter(|path| !formats::is_video_path(path));
    // A folder scan records the folder's cover for every track beside it; the file's own picture
    // is more specific. Covers kept elsewhere (the extracted-cover cache) still win.
    let folder_art = stored
        .zip(track)
        .is_some_and(|(stored, track)| stored.parent() == track.parent());
    if let Some(image) = stored.filter(|_| !folder_art).and_then(from_file) {
        return Some(image);
    }

    let track = track?;
    let mut recover_from_audio = true;
    let embedded = cached_thumbnail(track, cache, edge, || {
        let picture = match meta::read_cover_picture(track) {
            Ok(Some(picture)) => picture,
            Ok(None) => {
                // A valid FLAC keeps pictures in metadata blocks before the audio.
                recover_from_audio = !track
                    .extension()
                    .is_some_and(|ext| ext.eq_ignore_ascii_case("flac"));
                return None;
            }
            Err(_) => return None,
        };
        let (offset, _) = recover_embedded_cover(&picture)?;
        decode_thumbnail(&picture[offset..], edge)
    });
    embedded
        .or_else(|| {
            let folder_cover = cover::find_cover_in_folder(track.parent()?)?;
            from_file(Path::new(&folder_cover))
        })
        .or_else(|| {
            if !recover_from_audio {
                return None;
            }
            cached_thumbnail(track, cache, edge, || {
                cover::recover_cover(track, |bytes, _| decode_thumbnail(bytes, edge))
            })
        })
}

fn thumbnail_from_file(path: &Path, cache: Option<&Path>, edge: u32) -> Option<RgbaImage> {
    cached_thumbnail(path, cache, edge, || {
        decode_thumbnail(&fs::read(path).ok()?, edge)
    })
}

fn cached_thumbnail(
    source: &Path,
    cache: Option<&Path>,
    edge: u32,
    load: impl FnOnce() -> Option<RgbaImage>,
) -> Option<RgbaImage> {
    let target = cache.zip(source.to_str()).map(|(cache, path)| {
        let key = CacheName::Hash.filename(path);
        cache.join(format!("{key}-{edge}.img"))
    });
    let entry = target.zip(source_stamp(source));
    if let Some(image) = entry.as_ref().and_then(|(target, stamp)| {
        let bytes = fs::read(target).ok()?;
        decode_thumbnail(bytes.strip_prefix(stamp.as_slice())?, edge)
    }) {
        return Some(image);
    }
    let image = load()?;
    if let Some((target, stamp)) = entry {
        if let Some(encoded) = encode_thumbnail(&image, stamp) {
            if source_stamp(source) == Some(stamp)
                && target
                    .parent()
                    .is_some_and(|path| fs::create_dir_all(path).is_ok())
            {
                cover::write_atomic(&target, &encoded);
                if let Some(cache) = cache
                    .filter(|_| (WRITES.fetch_add(1, Ordering::Relaxed) + 1).is_multiple_of(256))
                {
                    trim(cache);
                }
            }
        }
    }
    Some(image)
}

fn source_stamp(path: &Path) -> Option<[u8; 20]> {
    let metadata = fs::metadata(path).ok()?;
    let modified = metadata.modified().ok()?.duration_since(UNIX_EPOCH).ok()?;
    let mut stamp = [0; 20];
    stamp[..8].copy_from_slice(&metadata.len().to_le_bytes());
    stamp[8..16].copy_from_slice(&modified.as_secs().to_le_bytes());
    stamp[16..].copy_from_slice(&modified.subsec_nanos().to_le_bytes());
    Some(stamp)
}

fn encode_thumbnail(image: &RgbaImage, stamp: [u8; 20]) -> Option<Vec<u8>> {
    let mut encoded = Vec::from(stamp);
    if image.pixels().all(|pixel| pixel[3] == 255) {
        let jpeg = libjpeg_turbo_rs::compress(
            image.as_raw(),
            image.width() as usize,
            image.height() as usize,
            PixelFormat::Rgba,
            cover::JPEG_QUALITY,
            Subsampling::S420,
        )
        .ok()?;
        encoded.extend(jpeg);
    } else {
        PngEncoder::new(&mut encoded)
            .write_image(
                image.as_raw(),
                image.width(),
                image.height(),
                image::ExtendedColorType::Rgba8,
            )
            .ok()?;
    }
    Some(encoded)
}

pub(crate) fn decode_thumbnail(bytes: &[u8], edge: u32) -> Option<RgbaImage> {
    let decoded = (bytes.starts_with(&[0xff, 0xd8]))
        .then(|| decode_jpeg(bytes, edge))
        .flatten()
        .or_else(|| image::load_from_memory(bytes).ok())?;
    if decoded.width() == 0 || decoded.height() == 0 {
        return None;
    }
    if decoded.width().max(decoded.height()) > edge {
        return Some(decoded.thumbnail(edge, edge).into_rgba8());
    }
    Some(decoded.into_rgba8())
}

fn decode_jpeg(bytes: &[u8], edge: u32) -> Option<DynamicImage> {
    let mut decoder = Decoder::new(bytes)
        .ok()?
        .with_output_format(PixelFormat::Rgba);
    let longest = decoder.output_width().max(decoder.output_height());
    if longest > edge as usize {
        let scale = ScalingFactor::SUPPORTED
            .into_iter()
            .rev()
            .find(|scale| scale.scale_dim(longest) >= edge as usize)?;
        decoder.set_scale(scale);
    }
    let decoded = decoder.decode_image().ok()?;
    RgbaImage::from_raw(decoded.width as u32, decoded.height as u32, decoded.data)
        .map(DynamicImage::ImageRgba8)
}
