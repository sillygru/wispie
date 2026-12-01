use crate::file_workflow::atomic_write;
use serde::{Deserialize, Serialize};
use serde_json::json;
use std::fs::{self, File};
use std::io;
use std::io::Write;
use std::path::{Path, PathBuf};
use walkdir::WalkDir;

pub const VERSION: u32 = 3;
pub const ROOT_DIR: &str = "wispie_cache";
pub const COVER_DIR: &str = "extracted_covers";
pub const LYRICS_CHOICE_DIR: &str = "lyrics_choices";
pub const WAVEFORM_BARS: usize = 2000;
const WAVEFORM_MAX: usize = 8192;
const WAVEFORM_MAGIC: [u8; 4] = *b"WSP3";
const WAVEFORM_PREFIX: &str = "waveform_v3_";
const WAVEFORM_EXTENSION: &str = ".wfm";
pub const PALETTE_INDEX: &str = "palettes.json";

#[derive(Clone, Copy, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Retention {
    Permanent,
    Evictable,
    Scratch,
}

#[derive(Clone, Copy, Serialize)]
pub struct Bucket {
    pub name: &'static str,
    pub directory: &'static str,
    pub retention: Retention,
    pub budget_bytes: u64,
}

const fn bucket(
    name: &'static str,
    directory: &'static str,
    retention: Retention,
    mib: u64,
) -> Bucket {
    Bucket {
        name,
        directory,
        retention,
        budget_bytes: mib * MIB,
    }
}

use Retention::{Evictable, Permanent, Scratch};
const COVERS: Bucket = bucket("covers", "covers", Permanent, 0);
const REMOTE_ART: Bucket = bucket("remoteArt", "remote_art", Evictable, 96);
const BLURRED: Bucket = bucket("blurred", "blurred", Evictable, 128);
const NOTIFICATION: Bucket = bucket("notification", "notification", Evictable, 32);
const WAVEFORMS: Bucket = bucket("waveforms", "waveforms", Evictable, 64);
const BEATMAPS: Bucket = bucket("beatMaps", "beatmaps", Evictable, 64);
const LYRICS: Bucket = bucket("lyrics", "lyrics", Evictable, 32);
const PALETTES: Bucket = bucket("palettes", "palettes", Permanent, 0);
const YOUTUBE: Bucket = bucket("youtube", "youtube", Evictable, 32);
const IOS_PROXIES: Bucket = bucket("iosProxies", "proxies", Scratch, 0);
const SCRATCH_FILES: Bucket = bucket("scratch", "temp", Scratch, 0);
const ONLINE_AUDIO: Bucket = bucket("onlineAudio", "online_audio", Evictable, 1024);
pub const BUCKETS: [Bucket; 12] = [
    COVERS,
    REMOTE_ART,
    BLURRED,
    NOTIFICATION,
    WAVEFORMS,
    BEATMAPS,
    LYRICS,
    PALETTES,
    YOUTUBE,
    IOS_PROXIES,
    SCRATCH_FILES,
    ONLINE_AUDIO,
];
pub const MAX_AUDIO_BYTES: u64 = ONLINE_AUDIO.budget_bytes;

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CacheName {
    Hash,
    Waveform,
    BeatMap,
    Blurred,
    NotificationKey,
    Notification,
    RemoteLyrics,
    RichLyrics,
    SongLyrics,
    LyricsChoice,
    RemoteArt,
    FfmpegCover,
}

impl CacheName {
    pub fn filename(self, value: &str) -> String {
        match self {
            Self::NotificationKey => return notification_key(value),
            Self::Notification => return format!("{}.jpg", notification_key(value)),
            _ => {}
        }
        let key = cache_key(value);
        match self {
            Self::Hash => key,
            Self::Waveform => format!("{WAVEFORM_PREFIX}{key}{WAVEFORM_EXTENSION}"),
            Self::BeatMap => format!("beatmap_{key}.json"),
            Self::Blurred => format!("blurred_{key}.jpg"),
            Self::RemoteLyrics => format!("remote_{key}.lrc"),
            Self::RichLyrics => format!("rich_{key}.json"),
            Self::SongLyrics | Self::LyricsChoice => format!("{key}.json"),
            Self::RemoteArt => format!("art_{key}.img"),
            Self::FfmpegCover => format!("{key}_ffmpeg.jpg"),
            Self::NotificationKey | Self::Notification => unreachable!(),
        }
    }
}

pub fn encode_waveform(samples: &[f64]) -> Vec<u8> {
    let count = samples.len().min(WAVEFORM_MAX);
    let mut bytes = Vec::with_capacity(6 + count);
    bytes.extend(WAVEFORM_MAGIC);
    bytes.extend((count as u16).to_le_bytes());
    bytes.extend(
        samples[..count]
            .iter()
            .map(|sample| (sample.clamp(0.0, 1.0) * 255.0).round() as u8),
    );
    bytes
}

pub fn waveform_bars(bytes: &[u8]) -> Vec<f64> {
    if bytes.len() < 6 || bytes[..4] != WAVEFORM_MAGIC {
        return Vec::new();
    }
    let count = u16::from_le_bytes([bytes[4], bytes[5]]) as usize;
    bytes
        .get(6..6 + count)
        .unwrap_or_default()
        .iter()
        .map(|byte| f64::from(*byte) / 255.0)
        .collect()
}

pub fn write_waveform(path: &Path, samples: &[f64]) -> Result<bool, String> {
    if samples.len() < WAVEFORM_BARS {
        return Ok(false);
    }
    if let Some(parent) = path.parent().filter(|p| !p.as_os_str().is_empty()) {
        fs::create_dir_all(parent).map_err(|error| error.to_string())?;
    }
    let bytes = encode_waveform(samples);
    atomic_write(path, |_, file| {
        file.write_all(&bytes).map_err(|error| error.to_string())
    })?;
    Ok(true)
}

pub fn transfer_track_caches(
    root: &Path,
    support: &Path,
    covers: &Path,
    before: &CacheTrack,
    after: &CacheTrack,
) -> Option<PathBuf> {
    use crate::file_workflow::{transfer_rename_caches, CacheMove};
    use CacheName::*;
    if before.filename == after.filename {
        return None;
    }
    let map = |dir: &Path, kind: CacheName, old: &str, new: &str| CacheMove {
        from: dir.join(kind.filename(old)),
        to: dir.join(kind.filename(new)),
    };
    let entries = [
        (WAVEFORMS.directory, Waveform),
        (BEATMAPS.directory, BeatMap),
        (BLURRED.directory, Blurred),
        (LYRICS.directory, RichLyrics),
        (LYRICS.directory, RemoteLyrics),
    ]
    .map(|(directory, kind)| {
        map(
            &root.join(directory),
            kind,
            &before.filename,
            &after.filename,
        )
    });
    let mut entries = Vec::from(entries);
    entries.push(map(
        &root.join(LYRICS.directory),
        SongLyrics,
        &before.url,
        &after.url,
    ));
    entries.push(map(
        &support.join(LYRICS_CHOICE_DIR),
        LyricsChoice,
        &before.filename,
        &after.filename,
    ));
    let cover = map(covers, FfmpegCover, &before.filename, &after.filename);
    transfer_rename_caches(
        &entries,
        (Path::new(&before.cover) == cover.from).then_some(&cover),
    )
}

#[derive(Default, Serialize)]
pub struct Migration {
    pub moved: usize,
    pub dropped: usize,
    pub failed: usize,
    pub legacy_found: bool,
}

fn retired_waveform(name: &str) -> bool {
    name.starts_with("waveform_") && name.ends_with(".json")
}

fn legacy_destination(relative: &Path) -> Option<PathBuf> {
    let name = relative.file_name()?.to_str()?;
    if retired_waveform(name) {
        return None;
    }
    let first = relative.iter().next()?.to_str()?;
    if relative.parent()?.as_os_str().is_empty() {
        let bucket = if name.starts_with(WAVEFORM_PREFIX) && name.ends_with(WAVEFORM_EXTENSION) {
            "waveforms"
        } else if name.starts_with("beatmap_") {
            "beatmaps"
        } else if name.starts_with("youtube_") {
            "youtube"
        } else {
            return None;
        };
        return Some(Path::new(bucket).join(name));
    }
    let bucket = match first {
        "blurred_cache" => "blurred",
        "notification_cover_cache" => "notification",
        "lyrics_cache" => "lyrics",
        _ => return None,
    };
    Some(Path::new(bucket).join(relative.strip_prefix(first).ok()?))
}

fn remove(path: &Path, delete: impl FnOnce(&Path) -> io::Result<()>) -> bool {
    match delete(path) {
        Ok(()) => true,
        Err(error) => error.kind() == io::ErrorKind::NotFound,
    }
}

fn migrate_file(source: &Path, destination: &Path) -> bool {
    let Ok(source_metadata) = fs::metadata(source) else {
        return false;
    };
    if destination
        .metadata()
        .is_ok_and(|target| target.is_file() && (target.len() > 0 || source_metadata.len() == 0))
    {
        return remove(source, |path| fs::remove_file(path));
    }

    let Some(parent) = destination.parent() else {
        return false;
    };
    if fs::create_dir_all(parent).is_err() {
        return false;
    }
    if fs::rename(source, destination).is_ok() {
        return true;
    }

    let copied = atomic_write(destination, |_, out| {
        let mut input = File::open(source).map_err(|error| error.to_string())?;
        if io::copy(&mut input, out).map_err(|error| error.to_string())? != source_metadata.len() {
            return Err("cache file changed during migration".to_string());
        }
        Ok(())
    });
    copied.is_ok() && remove(source, |path| fs::remove_file(path))
}

fn existing(path: &Path, directory: bool, result: &mut Migration) -> bool {
    match path.symlink_metadata() {
        Ok(metadata) if directory && metadata.is_dir() || !directory && metadata.is_file() => {
            result.legacy_found = true;
            true
        }
        Err(error) if error.kind() != io::ErrorKind::NotFound => {
            result.failed += 1;
            false
        }
        _ => false,
    }
}

fn migrate_tree(
    source: &Path,
    root: &Path,
    destination: impl Fn(&Path) -> Option<PathBuf>,
    result: &mut Migration,
) {
    if !existing(source, true, result) {
        return;
    }
    let failures_before = result.failed;
    for entry in WalkDir::new(source).min_depth(1).follow_links(false) {
        let entry = match entry {
            Ok(entry) => entry,
            Err(_) => {
                result.failed += 1;
                continue;
            }
        };
        if !entry.file_type().is_file() {
            continue;
        }
        let path = entry.path();
        let Ok(relative) = path.strip_prefix(source) else {
            result.failed += 1;
            continue;
        };
        match destination(relative) {
            Some(ref target) if migrate_file(path, &root.join(target)) => result.moved += 1,
            Some(_) => result.failed += 1,
            None if remove(path, |path| fs::remove_file(path)) => result.dropped += 1,
            None => result.failed += 1,
        }
    }
    if result.failed == failures_before && !remove(source, |path| fs::remove_dir_all(path)) {
        result.failed += 1;
    }
}

pub fn migrate(support: &Path, root: &Path, orphan_dirs: &[PathBuf]) -> Migration {
    let mut result = Migration::default();
    for name in ["gru_cache_v3", "gru_cache_v2"] {
        migrate_tree(&support.join(name), root, legacy_destination, &mut result);
    }
    migrate_tree(
        &support.join("artwork_cache"),
        root,
        |relative| Some(Path::new("remote_art").join(relative.file_name()?)),
        &mut result,
    );
    for (name, target) in [
        ("palette_cache.json", "palettes/palettes.json"),
        ("youtube_feed.json", "youtube/feed.json"),
    ] {
        let source = support.join(name);
        if existing(&source, false, &mut result) {
            if migrate_file(&source, &root.join(target)) {
                result.moved += 1;
            } else {
                result.failed += 1;
            }
        }
    }
    for path in ["palettes", "waveform_temp", "beat_analysis_temp"]
        .map(|name| support.join(name))
        .iter()
        .chain(orphan_dirs)
    {
        if existing(path, true, &mut result) && !remove(path, |path| fs::remove_dir_all(path)) {
            result.failed += 1;
        }
    }
    match root.join("waveforms").read_dir() {
        Ok(entries) => {
            for entry in entries {
                match entry {
                    Ok(entry) if entry.file_type().is_ok_and(|kind| kind.is_file()) => {
                        let name = entry.file_name();
                        let name = name.to_string_lossy();
                        if retired_waveform(&name) || name.ends_with(".part") {
                            if remove(&entry.path(), |path| fs::remove_file(path)) {
                                result.dropped += 1;
                            } else {
                                result.failed += 1;
                            }
                        }
                    }
                    Err(_) => result.failed += 1,
                    _ => {}
                }
            }
        }
        Err(error) if error.kind() != io::ErrorKind::NotFound => result.failed += 1,
        Err(_) => {}
    }
    result
}

#[derive(Deserialize)]
#[serde(tag = "op", rename_all = "snake_case")]
enum Request {
    Policy,
    Filename {
        kind: CacheName,
        value: String,
    },
    WriteWaveform {
        path: PathBuf,
        samples: Vec<f64>,
    },
    TransferRename {
        root: PathBuf,
        support: PathBuf,
        covers: PathBuf,
        before: CacheTrack,
        after: CacheTrack,
    },
    Migrate {
        support: PathBuf,
        root: PathBuf,
        orphan_dirs: Vec<PathBuf>,
    },
    Prune {
        root: PathBuf,
        covers: PathBuf,
        songs: Vec<CacheTrack>,
        extra_covers: Vec<PathBuf>,
        extra_notification: Vec<String>,
    },
}

pub(crate) fn run(payload: serde_json::Value) -> Result<serde_json::Value, String> {
    let request: Request = serde_json::from_value(payload).map_err(|error| error.to_string())?;
    match request {
        Request::Policy => Ok(
            json!({"version": VERSION, "root": ROOT_DIR, "covers": COVER_DIR,
            "waveform_bars": WAVEFORM_BARS, "palette_index": PALETTE_INDEX, "lyrics_choices": LYRICS_CHOICE_DIR, "buckets": BUCKETS}),
        ),
        Request::Filename { kind, value } => Ok(json!({"name": kind.filename(&value)})),
        Request::WriteWaveform { path, samples } => {
            return Ok(json!({"written": write_waveform(&path, &samples)?}))
        }
        Request::TransferRename {
            root,
            support,
            covers,
            before,
            after,
        } => Ok(json!({"cover": transfer_track_caches(&root, &support, &covers, &before, &after)})),
        Request::Migrate {
            support,
            root,
            orphan_dirs,
        } => serde_json::to_value(migrate(&support, &root, &orphan_dirs)),
        Request::Prune {
            root,
            covers,
            songs,
            extra_covers,
            extra_notification,
        } => serde_json::to_value(prune(
            &root,
            &covers,
            &songs,
            &extra_covers,
            &extra_notification,
        )),
    }
    .map_err(|error| error.to_string())
}

const MIB: u64 = 1024 * 1024;

#[derive(Deserialize)]
pub struct CacheTrack {
    pub filename: String,
    pub url: String,
    pub cover: String,
}

#[derive(Default, Serialize)]
pub struct Pruned {
    pub orphans: usize,
    pub evicted: usize,
    pub bytes: u64,
}

fn normalize(path: &Path) -> PathBuf {
    use std::path::Component;
    let mut normalized = PathBuf::new();
    for part in path.components() {
        match part {
            Component::CurDir => {}
            Component::ParentDir
                if matches!(
                    normalized.components().next_back(),
                    Some(Component::Normal(_))
                ) =>
            {
                normalized.pop();
            }
            Component::ParentDir if normalized.has_root() => {}
            _ => normalized.push(part),
        }
    }
    normalized
}

fn cache_key(text: &str) -> String {
    use sha1::{Digest, Sha1};
    format!("{:x}", Sha1::digest(text))
}

fn notification_key(cover: &str) -> String {
    let mut name: String = cover
        .rsplit(['/', '\\'])
        .next()
        .unwrap_or_default()
        .encode_utf16()
        .map(|c| {
            let c = char::from_u32(u32::from(c)).unwrap_or('_');
            if c.is_ascii_alphanumeric() || c == '_' || c == '-' {
                c
            } else {
                '_'
            }
        })
        .collect();
    if name.is_empty() || name == "_" {
        name = "cover".to_string();
    }
    name
}

pub fn prune(
    root: &Path,
    cover_dir: &Path,
    songs: &[CacheTrack],
    extra_covers: &[PathBuf],
    extra_notification: &[String],
) -> Pruned {
    use std::collections::HashSet;
    let mut result = Pruned::default();
    if songs.is_empty() {
        return result;
    }

    let mut covers: HashSet<PathBuf> = extra_covers.iter().map(|path| normalize(path)).collect();
    let mut notifications: HashSet<PathBuf> = extra_notification
        .iter()
        .map(|key| PathBuf::from(format!("{key}.jpg")))
        .collect();
    let mut remote_art = HashSet::new();
    let mut blurred = HashSet::new();
    let mut waveforms = HashSet::new();
    let mut beatmaps = HashSet::new();
    let mut lyrics = HashSet::new();

    for song in songs {
        if !song.filename.is_empty() {
            blurred.insert(PathBuf::from(CacheName::Blurred.filename(&song.filename)));
            waveforms.insert(PathBuf::from(CacheName::Waveform.filename(&song.filename)));
            beatmaps.insert(PathBuf::from(CacheName::BeatMap.filename(&song.filename)));
            lyrics.insert(PathBuf::from(
                CacheName::RichLyrics.filename(&song.filename),
            ));
            lyrics.insert(PathBuf::from(
                CacheName::RemoteLyrics.filename(&song.filename),
            ));
        }
        if !song.url.is_empty() {
            lyrics.insert(PathBuf::from(CacheName::SongLyrics.filename(&song.url)));
        }
        if !song.cover.is_empty() {
            notifications.insert(PathBuf::from(CacheName::Notification.filename(&song.cover)));
            if song.cover.starts_with("http") {
                remote_art.insert(PathBuf::from(CacheName::RemoteArt.filename(&song.cover)));
            } else if !song.cover.starts_with("content://") {
                covers.insert(normalize(Path::new(&song.cover)));
            }
        }
    }

    for (bucket, keep) in [
        (COVERS, Some(&covers)),
        (REMOTE_ART, Some(&remote_art)),
        (BLURRED, Some(&blurred)),
        (NOTIFICATION, Some(&notifications)),
        (WAVEFORMS, Some(&waveforms)),
        (BEATMAPS, Some(&beatmaps)),
        (LYRICS, Some(&lyrics)),
        (YOUTUBE, None),
    ] {
        let full_path = bucket.name == "covers";
        let dir = if full_path {
            cover_dir.to_owned()
        } else {
            root.join(bucket.directory)
        };
        let budget = bucket.budget_bytes;
        let mut files = Vec::new();
        let mut total = 0;
        for entry in WalkDir::new(dir)
            .min_depth(1)
            .into_iter()
            .filter_map(Result::ok)
        {
            if !entry.file_type().is_file() {
                continue;
            }
            let Ok(stat) = entry.metadata() else {
                continue;
            };
            let bytes = stat.len();
            let orphan = keep.is_some_and(|keep| {
                if full_path {
                    !keep.contains(&normalize(entry.path()))
                } else {
                    !keep.contains(Path::new(entry.file_name()))
                }
            });
            if bytes == 0 || orphan {
                if fs::remove_file(entry.path()).is_ok() {
                    result.orphans += 1;
                    result.bytes += bytes;
                }
            } else if budget > 0 {
                total += bytes;
                files.push((stat.modified().ok(), entry.into_path(), bytes));
            }
        }

        trim_cache_files(files, total, budget, &mut result);
    }
    result
}

pub(crate) fn trim_cache_files(
    mut files: Vec<(Option<std::time::SystemTime>, PathBuf, u64)>,
    mut total: u64,
    budget: u64,
    result: &mut Pruned,
) {
    if total <= budget {
        return;
    }
    files.sort_unstable();
    for (_, file, bytes) in files {
        if total <= budget * 4 / 5 {
            break;
        }
        if fs::remove_file(file).is_ok() {
            total -= bytes;
            result.evicted += 1;
            result.bytes += bytes;
        }
    }
}
