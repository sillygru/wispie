//! Editing a song's tags, cover and filename: what may be entered, and finding it online.
//!
//! `Library::edit_song` writes the result. The caller supplies the transport for searches.

use std::{fs, path::Path, thread};

use image::{DynamicImage, ImageFormat, RgbaImage};
use serde::Deserialize;
use serde_json::{json, Value};

use crate::{
    cover, cover_thumbnail, formats, image_sig::recover_embedded_cover, meta, meta::ExtraTags,
    online_meta,
};

/// Anything smaller is a tracking pixel or a failed download.
const MIN_COVER_EDGE: u32 = 50;
/// Channels up to this count as black when borders are trimmed.
const BORDER_THRESHOLD: u8 = 45;
const MAX_MATCHES: usize = 12;

/// The tags of one file. An empty field is an absent tag.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct SongTags {
    pub title: String,
    pub artist: String,
    pub album: String,
    pub album_artist: String,
    pub genre: String,
    pub date: String,
    pub track: String,
    pub disc: String,
}

#[derive(Clone, Default)]
pub enum CoverEdit {
    #[default]
    Keep,
    Remove,
    Replace(Vec<u8>),
}

pub struct SongEdit {
    /// The new filename without its extension.
    pub stem: String,
    pub before: SongTags,
    pub after: SongTags,
    pub cover: CoverEdit,
}

#[derive(Debug)]
pub enum SongEditError {
    Date,
    Position,
    Filename,
    FilenameTaken,
    Failed(String),
}

impl From<String> for SongEditError {
    fn from(error: String) -> Self {
        Self::Failed(error)
    }
}

/// Whether the tag writer handles this container. Videos and WMA need FFmpeg.
pub fn can_edit(path: &Path) -> bool {
    formats::is_supported_path(path)
        && !formats::is_video_path(path)
        && formats::extension(path).as_deref() != Some(".wma")
}

pub fn read_song_tags(path: &Path) -> Result<SongTags, String> {
    let tags = meta::read_tags(path, false)?;
    let extra = meta::read_extra_tags(path)?;
    Ok(SongTags {
        title: tags.title.unwrap_or_default(),
        artist: tags.artist.unwrap_or_default(),
        album: tags.album.unwrap_or_default(),
        ..SongTags::from(extra)
    })
}

impl From<ExtraTags> for SongTags {
    fn from(extra: ExtraTags) -> Self {
        Self {
            album_artist: extra.album_artist.unwrap_or_default(),
            genre: extra.genre.unwrap_or_default(),
            date: extra.date.unwrap_or_default(),
            track: extra.track.unwrap_or_default(),
            disc: extra.disc.unwrap_or_default(),
            ..Self::default()
        }
    }
}

impl SongEdit {
    /// Only what changed, so untouched tags keep whatever form the file has them in.
    pub(crate) fn tag_edit(&self) -> Result<meta::TagEdit, SongEditError> {
        let (before, after) = (&self.before, &self.after);
        let changed = |before: &str, after: &str| {
            let after = after.trim();
            (before.trim() != after).then(|| after.to_owned())
        };
        let date = changed(&before.date, &after.date);
        if date.as_deref().is_some_and(|date| !valid_date(date)) {
            return Err(SongEditError::Date);
        }
        let position = |before: &str, after: &str| {
            changed(before, after)
                .map(|value| normal_position(&value).ok_or(SongEditError::Position))
                .transpose()
        };
        Ok(meta::TagEdit {
            title: changed(&before.title, &after.title),
            artist: changed(&before.artist, &after.artist),
            album: changed(&before.album, &after.album),
            extra: ExtraTags {
                album_artist: changed(&before.album_artist, &after.album_artist),
                genre: changed(&before.genre, &after.genre),
                date,
                track: position(&before.track, &after.track)?,
                disc: position(&before.disc, &after.disc)?,
            },
            remove_picture: matches!(self.cover, CoverEdit::Remove),
        })
    }

    /// The new filename, keeping the extension of `path`.
    pub(crate) fn filename(&self, path: &Path) -> Result<String, SongEditError> {
        let stem = self.stem.trim();
        let reserved = |ch: char| {
            matches!(ch, '/' | '\\' | '\0')
                || cfg!(windows) && (ch.is_control() || r#"<>:"|?*"#.contains(ch))
        };
        if stem.is_empty() || stem.starts_with('.') || stem.contains(reserved) {
            return Err(SongEditError::Filename);
        }
        Ok(match path.extension().and_then(|ext| ext.to_str()) {
            Some(extension) => format!("{stem}.{extension}"),
            None => stem.to_owned(),
        })
    }
}

/// Empty, a year, or a full date.
fn valid_date(value: &str) -> bool {
    let digits = |text: &str| text.bytes().all(|byte| byte.is_ascii_digit());
    match value.len() {
        0 => true,
        4 => digits(value) && value != "0000",
        10 => {
            let shaped = value.bytes().enumerate().all(|(index, byte)| match index {
                4 | 7 => byte == b'-',
                _ => byte.is_ascii_digit(),
            });
            shaped
                && !value.starts_with("0000")
                && chrono::NaiveDate::parse_from_str(value, "%Y-%m-%d").is_ok()
        }
        _ => false,
    }
}

/// "02/12" as "2/12"; `None` when it is not a number or a number and total.
fn normal_position(value: &str) -> Option<String> {
    if value.is_empty() {
        return Some(String::new());
    }
    let parts = value
        .split('/')
        .map(|part| {
            part.bytes()
                .all(|byte| byte.is_ascii_digit())
                .then(|| part.parse::<u16>().ok())
                .flatten()
        })
        .collect::<Option<Vec<_>>>()?;
    match parts[..] {
        [number] if number > 0 => Some(number.to_string()),
        [number, total] if total > 0 => Some(format!("{number}/{total}")),
        _ => None,
    }
}

/// The picture inside the file, or the library's own cover for it.
pub fn song_cover(path: &Path, stored: Option<&Path>) -> Option<Vec<u8>> {
    meta::read_cover_picture(path)
        .ok()
        .flatten()
        .and_then(|picture| {
            let (offset, _) = recover_embedded_cover(&picture)?;
            Some(picture[offset..].to_vec())
        })
        .or_else(|| fs::read(stored?).ok())
}

/// Checks an image and brings it into a form every tag format can hold.
pub fn usable_cover(bytes: Vec<u8>) -> Result<Vec<u8>, String> {
    let image = decode(&bytes)?;
    if image.width() < MIN_COVER_EDGE || image.height() < MIN_COVER_EDGE {
        return Err(format!(
            "{}x{} < {MIN_COVER_EDGE}x{MIN_COVER_EDGE}",
            image.width(),
            image.height()
        ));
    }
    match image::guess_format(&bytes) {
        Ok(ImageFormat::Jpeg | ImageFormat::Png) => Ok(bytes),
        _ => cover::encode_jpeg(&image),
    }
}

/// Cuts dark borders off a cover, then crops what is left to a centred square.
pub fn trimmed_cover(bytes: &[u8]) -> Result<Vec<u8>, String> {
    let image = decode(bytes)?;
    let pixels = image.to_rgb8();
    let (mut left, mut top) = (pixels.width(), pixels.height());
    let (mut right, mut bottom) = (0, 0);
    for (x, y, pixel) in pixels.enumerate_pixels() {
        if pixel.0.iter().any(|&channel| channel > BORDER_THRESHOLD) {
            left = left.min(x);
            right = right.max(x + 1);
            top = top.min(y);
            bottom = bottom.max(y + 1);
        }
    }
    if left >= right {
        (left, top, right, bottom) = (0, 0, pixels.width(), pixels.height());
    }
    let (width, height) = (right - left, bottom - top);
    let edge = width.min(height);
    let square = image.crop_imm(
        left + (width - edge) / 2,
        top + (height - edge) / 2,
        edge,
        edge,
    );
    usable_cover(cover::encode_jpeg(&square)?)
}

pub fn cover_jpeg(bytes: &[u8]) -> Result<Vec<u8>, String> {
    if matches!(image::guess_format(bytes), Ok(ImageFormat::Jpeg)) {
        return Ok(bytes.to_vec());
    }
    cover::encode_jpeg(&decode(bytes)?)
}

/// A cover scaled to fit `edge`.
pub fn cover_preview(bytes: &[u8], edge: u32) -> Option<RgbaImage> {
    cover_thumbnail::decode_thumbnail(bytes, edge)
}

fn decode(bytes: &[u8]) -> Result<DynamicImage, String> {
    image::load_from_memory(bytes).map_err(|error| error.to_string())
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MetadataProvider {
    MusicUtils,
    Itunes,
    Deezer,
}

pub struct MetadataRequest {
    pub provider: MetadataProvider,
    pub path: &'static str,
    pub params: Vec<(&'static str, String)>,
}

/// A track an online provider knows.
#[derive(Clone, Debug)]
pub struct MetadataMatch {
    pub tags: SongTags,
    pub cover_url: Option<String>,
    pub source: String,
}

#[derive(Deserialize)]
struct MatchRow {
    title: String,
    artist: String,
    album: String,
    cover_url: Option<String>,
    source: String,
    #[serde(default)]
    extra: ExtraTags,
}

/// Tracks matching a title and artist, best first. An error means no provider answered.
pub fn search_metadata(
    title: &str,
    artist: &str,
    fetch: &(dyn Fn(&MetadataRequest) -> Result<Option<Value>, String> + Sync),
) -> Result<Vec<MetadataMatch>, String> {
    let artist = online_meta::clean_tag_text(artist).unwrap_or_default();
    let title = online_meta::clean_tag_text(title).unwrap_or_default();
    let title = online_meta::clean_search_title(title, Some(artist));
    let query = format!("{artist} {title}").trim().to_owned();
    if query.is_empty() {
        return Ok(Vec::new());
    }
    let ask = |provider| {
        let (path, params): (_, Vec<(&str, String)>) = match provider {
            MetadataProvider::MusicUtils => (
                "/metadata/search",
                vec![("q", query.clone()), ("limit", "20".into())],
            ),
            MetadataProvider::Itunes => (
                "/search",
                vec![
                    ("term", query.clone()),
                    ("entity", "song".into()),
                    ("limit", "10".into()),
                ],
            ),
            MetadataProvider::Deezer => ("/search", vec![("q", query.clone())]),
        };
        let reply = fetch(&MetadataRequest {
            provider,
            path,
            params,
        })?;
        Ok::<_, String>(match provider {
            MetadataProvider::MusicUtils => online_meta::music_utils_results(reply.as_ref()),
            MetadataProvider::Itunes => online_meta::itunes_tracks(reply.as_ref()),
            MetadataProvider::Deezer => online_meta::deezer_tracks(reply.as_ref()),
        })
    };
    let (unified, itunes) = thread::scope(|scope| {
        let unified = scope.spawn(|| ask(MetadataProvider::MusicUtils));
        let itunes = ask(MetadataProvider::Itunes);
        let unified = unified
            .join()
            .unwrap_or_else(|_| Err("metadata search panicked".into()));
        (unified, itunes)
    });
    let mut answered = unified.is_ok() || itunes.is_ok();
    let mut failure = unified.as_ref().err().or(itunes.as_ref().err()).cloned();
    let groups = [unified.unwrap_or_default(), itunes.unwrap_or_default()];
    let mut rows = online_meta::merge_results(Some(&json!(groups)), true);
    // Deezer has no release details, so it only fills in when the others have nothing.
    if rows.is_empty() {
        match ask(MetadataProvider::Deezer) {
            Ok(found) => {
                answered = true;
                rows = found;
            }
            Err(error) => failure = failure.or(Some(error)),
        }
    }
    if let Some(error) = failure.filter(|_| !answered) {
        return Err(error);
    }
    Ok(rows
        .into_iter()
        .filter_map(|row| serde_json::from_value::<MatchRow>(row).ok())
        .take(MAX_MATCHES)
        .map(|row| MetadataMatch {
            tags: SongTags {
                title: row.title,
                artist: row.artist,
                album: row.album,
                ..row.extra.into()
            },
            cover_url: row.cover_url.filter(|url| !url.is_empty()),
            source: row.source,
        })
        .collect())
}
