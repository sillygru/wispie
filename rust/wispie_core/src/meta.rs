//! Tag reading through `lofty`, replacing `audio_metadata_reader` for the scan.
//! Same containers, no per-frame Dart objects, duration from stream properties.

use lofty::config::{ParseOptions, ParsingMode, WriteOptions};
use lofty::file::TaggedFile;
use lofty::picture::{Picture, PictureType};
use lofty::prelude::*;
use lofty::probe::Probe;
use lofty::tag::{ItemKey, Tag};
use std::io::Cursor;
use std::path::Path;
use std::time::Duration;
use unicode_normalization::UnicodeNormalization;

#[derive(Debug, Default)]
pub struct Tags {
    pub title: Option<String>,
    pub artist: Option<String>,
    pub album: Option<String>,
    pub genres: Vec<String>,
    pub year: Option<u32>,
    pub duration_secs: Option<f64>,
    pub has_lyrics: bool,
    pub picture: Option<Vec<u8>>,
}

/// Reads everything one file says about itself.
/// A read failure is an error, not an empty tag: unreadable files must be reportable.
pub fn read_tags(path: &Path, want_picture: bool) -> Result<Tags, String> {
    let tagged = Probe::open(path)
        .map_err(|e| e.to_string())?
        .options(ParseOptions::new().read_cover_art(want_picture))
        .read()
        .map_err(|e| e.to_string())?;

    let mut tags = Tags {
        duration_secs: Some(tagged.properties().duration())
            .filter(|d| *d > Duration::ZERO)
            .map(|d| d.as_secs_f64()),
        ..Tags::default()
    };

    let Some(tag) = tagged.primary_tag().or_else(|| tagged.first_tag()) else {
        return Ok(tags);
    };

    tags.title = non_empty(tag.title().as_deref());
    tags.artist = non_empty(tag.artist().as_deref());
    tags.album = non_empty(tag.album().as_deref());
    tags.genres = normalize_genres(
        tagged
            .tags()
            .iter()
            .flat_map(|tag| tag.get_strings(ItemKey::Genre)),
    );
    tags.year = tag
        .get_string(ItemKey::Year)
        .or_else(|| tag.get_string(ItemKey::RecordingDate))
        .and_then(parse_year);
    tags.has_lyrics = lyrics_tag(&tagged).is_some();

    if want_picture {
        if let Some(picture) = tag.pictures().first() {
            tags.picture = Some(picture.data().to_vec());
        }
    }

    Ok(tags)
}

pub(crate) fn normalize_genres<'a>(texts: impl IntoIterator<Item = &'a str>) -> Vec<String> {
    let mut genres = Vec::new();
    for value in texts
        .into_iter()
        .flat_map(|text| text.split([';', ',', '\0']))
    {
        let normalized = value.nfkc().collect::<String>();
        let genre = normalized
            .split_whitespace()
            .collect::<Vec<_>>()
            .join(" ")
            .to_lowercase();
        if !genre.is_empty() && !genres.contains(&genre) {
            genres.push(genre);
        }
    }
    genres
}

#[derive(Default, serde::Deserialize, serde::Serialize)]
pub(crate) struct ExtraTags {
    pub(crate) album_artist: Option<String>,
    pub(crate) genre: Option<String>,
    pub(crate) date: Option<String>,
    pub(crate) track: Option<String>,
    pub(crate) disc: Option<String>,
}

impl ExtraTags {
    fn is_empty(&self) -> bool {
        self.album_artist.is_none()
            && self.genre.is_none()
            && self.date.is_none()
            && self.track.is_none()
            && self.disc.is_none()
    }

    pub(crate) fn from_probe(tags: &serde_json::Value) -> Self {
        let lookup = |names: &[&str]| {
            let tags = tags.as_object()?;
            names.iter().find_map(|name| {
                tags.iter().find_map(|(key, value)| {
                    if key.eq_ignore_ascii_case(name) {
                        non_empty(value.as_str())
                    } else {
                        None
                    }
                })
            })
        };
        Self {
            album_artist: lookup(&["album_artist", "albumartist"]),
            genre: lookup(&["genre"]),
            date: lookup(&["date", "year"]),
            track: read_position(
                lookup(&["track", "tracknumber"]).as_deref(),
                lookup(&["tracktotal", "totaltracks"]).as_deref(),
            ),
            disc: read_position(
                lookup(&["disc", "discnumber"]).as_deref(),
                lookup(&["disctotal", "totaldiscs"]).as_deref(),
            ),
        }
    }

    pub(crate) fn library_values(&self) -> serde_json::Value {
        serde_json::json!({
            "genres": self.genre.as_deref().map(|genre| normalize_genres([genre])),
            "song_date_epoch_sec": self.date.as_deref().and_then(parse_year).and_then(year_start_epoch_sec)
        })
    }
}

pub(crate) fn read_extra_tags(path: &Path) -> Result<ExtraTags, String> {
    let tagged = Probe::open(path)
        .map_err(|error| error.to_string())?
        .options(
            ParseOptions::new()
                .read_cover_art(false)
                .read_properties(false),
        )
        .read()
        .map_err(|error| error.to_string())?;
    let Some(tag) = tagged.primary_tag().or_else(|| tagged.first_tag()) else {
        return Ok(ExtraTags::default());
    };
    let genres: Vec<_> = tagged
        .tags()
        .iter()
        .flat_map(|tag| tag.get_strings(ItemKey::Genre))
        .filter(|genre| !genre.trim().is_empty())
        .collect();
    Ok(ExtraTags {
        album_artist: non_empty(tag.get_string(ItemKey::AlbumArtist)),
        genre: (!genres.is_empty()).then(|| genres.join("; ")),
        date: non_empty(
            tag.get_string(ItemKey::RecordingDate)
                .or_else(|| tag.get_string(ItemKey::Year)),
        ),
        track: read_position(
            tag.get_string(ItemKey::TrackNumber),
            tag.get_string(ItemKey::TrackTotal),
        ),
        disc: read_position(
            tag.get_string(ItemKey::DiscNumber),
            tag.get_string(ItemKey::DiscTotal),
        ),
    })
}

/// Sample rate in hertz and bitrate in kilobits per second, where the file states them.
pub(crate) fn audio_rates(path: &Path) -> (Option<u32>, Option<u32>) {
    let read = || {
        Probe::open(path)
            .ok()?
            .options(ParseOptions::new().read_cover_art(false).read_tags(false))
            .read()
            .ok()
    };
    let Some(file) = read() else {
        return (None, None);
    };
    let properties = file.properties();
    let known = |value: Option<u32>| value.filter(|value| *value > 0);
    (
        known(properties.sample_rate()),
        known(
            properties
                .audio_bitrate()
                .or_else(|| properties.overall_bitrate()),
        ),
    )
}

fn read_position(number: Option<&str>, total: Option<&str>) -> Option<String> {
    let parse = |value: &str| value.trim().parse::<u32>().ok();
    match number.and_then(|number| number.split_once('/')) {
        Some((number, inline_total)) => position(parse(number), parse(inline_total)),
        None => position(number.and_then(parse), total.and_then(parse)),
    }
}

pub(crate) fn position(number: Option<u32>, total: Option<u32>) -> Option<String> {
    match (
        number.filter(|number| *number > 0),
        total.filter(|total| *total > 0),
    ) {
        (Some(number), None) => Some(number.to_string()),
        (number, Some(total)) => Some(format!("{}/{total}", number.unwrap_or(0))),
        _ => None,
    }
}

fn edit_position(
    tag: &mut Tag,
    value: &str,
    number_key: ItemKey,
    total_key: ItemKey,
) -> Result<(), String> {
    let (number, total) = value.split_once('/').unwrap_or((value, ""));
    set_position_part(tag, number_key, number)?;
    set_position_part(tag, total_key, total)
}

fn set_position_part(tag: &mut Tag, key: ItemKey, value: &str) -> Result<(), String> {
    if value.is_empty() {
        tag.remove_key(key);
        return Ok(());
    }
    let number = value
        .parse::<u32>()
        .map_err(|_| "invalid track or disc position")?;
    set_extra_tag(tag, key, number.to_string())
}

fn set_extra_tag(tag: &mut Tag, key: ItemKey, value: String) -> Result<(), String> {
    if value.is_empty() {
        tag.remove_key(key);
    } else if !tag.insert_text(key, value) {
        return Err(format!("tag format does not support {key:?}"));
    }
    Ok(())
}

fn lyrics_tag(tagged: &TaggedFile) -> Option<&str> {
    tagged
        .primary_tag()
        .into_iter()
        .chain(tagged.tags())
        .filter_map(|tag| tag.get_string(ItemKey::Lyrics))
        .find(|lyrics| !lyrics.trim().is_empty())
}

pub(crate) fn read_lyrics_tag(path: &Path) -> Option<String> {
    embedded_lyrics(path).map(|lyrics| crate::search_index::plain_text(&lyrics))
}

/// The lyrics stored in a file's tags, with any time stamps they carry.
pub(crate) fn embedded_lyrics(path: &Path) -> Option<String> {
    let tagged = Probe::open(path)
        .ok()?
        .options(
            ParseOptions::new()
                .read_cover_art(false)
                .read_properties(false),
        )
        .read()
        .ok()?;
    lyrics_tag(&tagged).map(str::to_owned)
}

pub fn read_cover_picture(path: &Path) -> Result<Option<Vec<u8>>, String> {
    let mut options = ParseOptions::new().read_properties(false);
    if path
        .extension()
        .is_some_and(|ext| ext.eq_ignore_ascii_case("flac"))
    {
        options = options.parsing_mode(ParsingMode::Strict);
    }
    let tagged = Probe::open(path)
        .map_err(|e| e.to_string())?
        .options(options)
        .read()
        .map_err(|e| e.to_string())?;
    let picture = tagged
        .primary_tag()
        .into_iter()
        .chain(tagged.tags())
        .flat_map(|tag| tag.pictures())
        .find(|picture| picture.pic_type() == PictureType::CoverFront)
        .or_else(|| {
            tagged
                .primary_tag()
                .into_iter()
                .chain(tagged.tags())
                .find_map(|tag| tag.pictures().first())
        });
    Ok(picture.map(|picture| picture.data().to_vec()))
}

#[derive(serde::Deserialize)]
pub struct TagEdit {
    pub title: Option<String>,
    pub artist: Option<String>,
    pub album: Option<String>,
    #[serde(default)]
    pub(crate) extra: ExtraTags,
    #[serde(default)]
    pub remove_picture: bool,
}

impl TagEdit {
    pub(crate) fn is_empty(&self) -> bool {
        self.title.is_none()
            && self.artist.is_none()
            && self.album.is_none()
            && self.extra.is_empty()
            && !self.remove_picture
    }
}

/// Updates a staged file before the caller commits it to the library.
pub fn edit_tags(path: &Path, edit: TagEdit, cover: Option<&[u8]>) -> Result<(), String> {
    let mut tagged = Probe::open(path)
        .map_err(|error| error.to_string())?
        .read()
        .map_err(|error| error.to_string())?;
    let primary_type = tagged.primary_tag_type();
    let tag_type = if cover.is_some() || edit.remove_picture || !edit.extra.is_empty() {
        primary_type
    } else {
        tagged
            .primary_tag()
            .or_else(|| tagged.first_tag())
            .map_or(primary_type, Tag::tag_type)
    };
    if tagged.tag(tag_type).is_none() {
        if edit.remove_picture
            && cover.is_none()
            && edit.title.is_none()
            && edit.artist.is_none()
            && edit.album.is_none()
            && edit.extra.is_empty()
        {
            return Ok(());
        }
        let mut tag = tagged
            .first_tag()
            .cloned()
            .unwrap_or_else(|| Tag::new(tag_type));
        tag.re_map(tag_type);
        tagged.insert_tag(tag);
    }

    if edit.extra.genre.is_some() {
        // The scanner reads genres from every tag block, including legacy ID3v1.
        for mut secondary in tagged
            .tags()
            .iter()
            .filter(|tag| tag.tag_type() != tag_type && tag.get(ItemKey::Genre).is_some())
            .cloned()
        {
            secondary.remove_key(ItemKey::Genre);
            secondary
                .save_to_path(path, WriteOptions::default())
                .map_err(|error| error.to_string())?;
        }
    }

    let tag = tagged.tag_mut(tag_type).ok_or("unsupported tag type")?;
    if let Some(title) = edit.title {
        tag.set_title(title);
    }
    if let Some(artist) = edit.artist {
        tag.set_artist(artist);
    }
    if let Some(album) = edit.album {
        tag.set_album(album);
    }
    if let Some(value) = edit.extra.album_artist {
        set_extra_tag(tag, ItemKey::AlbumArtist, value)?;
    }
    if let Some(value) = edit.extra.genre {
        set_extra_tag(tag, ItemKey::Genre, value)?;
    }
    if let Some(value) = edit.extra.date {
        tag.remove_date();
        set_extra_tag(tag, ItemKey::RecordingDate, value)?;
    }
    if let Some(value) = edit.extra.track {
        edit_position(tag, &value, ItemKey::TrackNumber, ItemKey::TrackTotal)?;
    }
    if let Some(value) = edit.extra.disc {
        edit_position(tag, &value, ItemKey::DiscNumber, ItemKey::DiscTotal)?;
    }
    if cover.is_some() || edit.remove_picture {
        for index in (0..tag.pictures().len()).rev() {
            tag.remove_picture(index);
        }
    }
    if !edit.remove_picture {
        if let Some(cover) = cover {
            let mut picture =
                Picture::from_reader(&mut Cursor::new(cover)).map_err(|error| error.to_string())?;
            picture.set_pic_type(PictureType::CoverFront);
            tag.push_picture(picture);
        }
    }

    tag.save_to_path(path, WriteOptions::default())
        .map_err(|error| error.to_string())
}

/// Accepts "2021" and "2021-05-01"; anything else is no year at all.
fn parse_year(value: &str) -> Option<u32> {
    let digits: String = value.trim().chars().take(4).collect();
    digits.parse::<u32>().ok().filter(|year| *year > 0)
}

fn non_empty(value: Option<&str>) -> Option<String> {
    let value = value?.trim();
    if value.is_empty() {
        None
    } else {
        Some(value.to_string())
    }
}

/// Jan 1 of `year` in local time, as epoch seconds, matching what Dart stored.
pub fn year_start_epoch_sec(year: u32) -> Option<f64> {
    use chrono::{Local, TimeZone};
    let year = i32::try_from(year).ok()?;
    let start = Local.with_ymd_and_hms(year, 1, 1, 0, 0, 0).single()?;
    Some(start.timestamp() as f64)
}
