use std::{
    collections::HashSet,
    path::{Path, PathBuf},
    sync::Mutex,
};

use serde_json::{Map, Value, json};
use wispie_core::{LibraryFilter, SmartShuffleSettings, TrackOrder};

pub const APP_ID: &str = "com.sillygru.wispie";
const MUSIC_FOLDERS: &str = "flutter.music_folders_list";
const LEGACY_FOLDER: &str = "flutter.music_folder_path";
const EXCLUDED_FOLDERS: &str = "flutter.excluded_folders";
/// The Flutter plugin puts this before every key it stores.
const PREFIX: &str = "flutter.";
const WINDOW_WIDTH: &str = "flutter.desktop_window_width_v1";
const WINDOW_HEIGHT: &str = "flutter.desktop_window_height_v1";
const WINDOW_MAXIMIZED: &str = "flutter.desktop_window_maximized_v1";
const VOLUME: &str = "flutter.desktop_volume";
const DEVICE_ID: &str = "flutter.sync_device_id";
const SMART_SHUFFLE: &str = "flutter.desktop_smart_shuffle";
const SIMULATE_WORD_LYRICS: &str = "flutter.desktop_simulate_word_lyrics";
const SIDEBAR_HIDDEN_PLAYLISTS: &str = "flutter.desktop_sidebar_hidden_playlists";
const HOME_HIDDEN_PLAYLISTS: &str = "flutter.desktop_home_hidden_playlists";
const SIDEBAR_MUSIC_FOLDERS: &str = "flutter.desktop_sidebar_music_folders";
const TRACK_SORT: &str = "flutter.desktop_track_sort";
const TRACK_SORT_DESCENDING: &str = "flutter.desktop_track_sort_descending";
const REPEAT: &str = "flutter.desktop_repeat";
const GAP: &str = "flutter.delay_duration";
const FADE_OUT: &str = "flutter.fade_out_duration";
const FADE_IN: &str = "flutter.fade_in_duration";
const PLAY_FADE: &str = "flutter.play_fade_duration";
const PAUSE_FADE: &str = "flutter.pause_fade_duration";
const PAUSE_ON_MUTE: &str = "flutter.auto_pause_on_volume_zero";
const RESUME_ON_UNMUTE: &str = "flutter.auto_resume_on_volume_restore";
const INCLUDE_VIDEOS: &str = "flutter.include_videos";
const MIN_FILE_SIZE: &str = "flutter.minimum_file_size_bytes";
const MIN_DURATION: &str = "flutter.minimum_track_duration_ms";

#[cfg(target_os = "macos")]
const KEYS: &[&str] = &[
    MUSIC_FOLDERS,
    LEGACY_FOLDER,
    EXCLUDED_FOLDERS,
    WINDOW_WIDTH,
    WINDOW_HEIGHT,
    WINDOW_MAXIMIZED,
    VOLUME,
    DEVICE_ID,
    SMART_SHUFFLE,
    SIMULATE_WORD_LYRICS,
    SIDEBAR_HIDDEN_PLAYLISTS,
    HOME_HIDDEN_PLAYLISTS,
    SIDEBAR_MUSIC_FOLDERS,
    TRACK_SORT,
    TRACK_SORT_DESCENDING,
    REPEAT,
    GAP,
    FADE_OUT,
    FADE_IN,
    PLAY_FADE,
    PAUSE_FADE,
    PAUSE_ON_MUTE,
    RESUME_ON_UNMUTE,
    INCLUDE_VIDEOS,
    MIN_FILE_SIZE,
    MIN_DURATION,
];

/// What the sync code reads through `shared`; preferences here can only be read by name.
#[cfg(target_os = "macos")]
const SYNC_KEYS: &[&str] = &[
    "sync_server_url",
    "sync_username",
    "sync_account_id",
    "sync_epoch",
    "sync_cursor_seq",
    "sync_highest_epoch",
    "sync_highest_head",
    "sync_initial_done",
    "sync_snapshot_applied",
    "sync_epoch_changed",
    "sync_last_sync_ms",
    "sync_last_compaction_ms",
    "sync_settings_seen",
    "sync_pending_category_pull",
    "sync_stashed_remote_queue",
    "sync_categories",
    "auto_sync_enabled",
    "sync_queue_priority",
    "sync_hlc_last",
];

static WRITE_LOCK: Mutex<()> = Mutex::new(());

#[derive(Default)]
pub struct Settings(Map<String, Value>);

impl Settings {
    pub fn load() -> Result<Self, String> {
        platform::load().map(Self)
    }

    /// A value both apps use, by the name the Flutter app gives it.
    pub fn shared(&self, key: &str) -> Option<&Value> {
        self.0.get(&format!("{PREFIX}{key}"))
    }

    /// Writes shared values; null removes one.
    pub fn save_shared<K: AsRef<str>>(
        values: impl IntoIterator<Item = (K, Value)>,
    ) -> Result<(), String> {
        let changes = values
            .into_iter()
            .map(|(key, value)| (format!("{PREFIX}{}", key.as_ref()), value))
            .collect();
        Self::update(|_| changes)
    }

    pub fn music_folders(&self) -> impl Iterator<Item = PathBuf> + '_ {
        self.folder_records()
            .into_iter()
            .filter_map(|record| folder_path(record).map(PathBuf::from))
    }

    pub fn excluded_folders(&self) -> Vec<String> {
        self.strings(EXCLUDED_FOLDERS)
            .into_iter()
            .map(str::to_owned)
            .collect()
    }

    pub fn volume(&self) -> Option<f32> {
        self.0
            .get(VOLUME)?
            .as_f64()
            .filter(|value| (0.0..=1.0).contains(value))
            .map(|value| value as f32)
    }

    pub fn smart_shuffle(&self) -> SmartShuffleSettings {
        let mut settings: SmartShuffleSettings = self
            .0
            .get(SMART_SHUFFLE)
            .and_then(Value::as_str)
            .and_then(|value| serde_json::from_str(value).ok())
            .unwrap_or_default();
        settings.discovery_level = settings.discovery_level.clamp(0.0, 1.0);
        settings
    }

    pub fn save_smart_shuffle(settings: SmartShuffleSettings) -> Result<(), String> {
        let value = serde_json::to_string(&settings).map_err(|error| error.to_string())?;
        Self::update(|_| Map::from_iter([(SMART_SHUFFLE.to_owned(), json!(value))]))
    }

    pub fn simulate_word_lyrics(&self) -> bool {
        self.0
            .get(SIMULATE_WORD_LYRICS)
            .and_then(Value::as_bool)
            .unwrap_or(false)
    }

    pub fn save_simulate_word_lyrics(enabled: bool) -> Result<(), String> {
        Self::update(|_| Map::from_iter([(SIMULATE_WORD_LYRICS.to_owned(), json!(enabled))]))
    }

    pub fn hidden_playlists(&self, place: PlaylistPlace) -> HashSet<String> {
        self.strings(place.key())
            .into_iter()
            .map(str::to_owned)
            .collect()
    }

    pub fn save_hidden_playlists(
        place: PlaylistPlace,
        hidden: &HashSet<String>,
    ) -> Result<(), String> {
        let mut ids: Vec<_> = hidden.iter().cloned().collect();
        ids.sort();
        Self::update(|_| Map::from_iter([(place.key().to_owned(), json!(ids))]))
    }

    pub fn sidebar_music_folders(&self) -> bool {
        self.0
            .get(SIDEBAR_MUSIC_FOLDERS)
            .and_then(Value::as_bool)
            .unwrap_or(true)
    }

    pub fn save_sidebar_music_folders(shown: bool) -> Result<(), String> {
        Self::update(|_| Map::from_iter([(SIDEBAR_MUSIC_FOLDERS.to_owned(), json!(shown))]))
    }

    pub fn track_sort(&self) -> TrackSort {
        let key = self
            .0
            .get(TRACK_SORT)
            .and_then(Value::as_str)
            .and_then(TrackSortKey::from_id)
            .unwrap_or_default();
        let descending = self
            .0
            .get(TRACK_SORT_DESCENDING)
            .and_then(Value::as_bool)
            .unwrap_or(false);
        TrackSort { key, descending }
    }

    pub fn save_track_sort(sort: TrackSort) -> Result<(), String> {
        Self::update(|_| {
            Map::from_iter([
                (TRACK_SORT.to_owned(), json!(sort.key.id())),
                (TRACK_SORT_DESCENDING.to_owned(), json!(sort.descending)),
            ])
        })
    }

    pub fn repeat(&self) -> Repeat {
        self.0
            .get(REPEAT)
            .and_then(Value::as_str)
            .and_then(|id| Repeat::ALL.into_iter().find(|repeat| repeat.id() == id))
            .unwrap_or_default()
    }

    pub fn save_repeat(repeat: Repeat) -> Result<(), String> {
        Self::update(|_| Map::from_iter([(REPEAT.to_owned(), json!(repeat.id()))]))
    }

    /// Shared with the Flutter app, which writes the same keys.
    pub fn transitions(&self) -> Transitions {
        let default = Transitions::default();
        let seconds = |key: &str, max: f32, default: f32| {
            self.0
                .get(key)
                .and_then(Value::as_f64)
                .map_or(default, |value| (value as f32).clamp(0.0, max))
        };
        let flag =
            |key: &str, default: bool| self.0.get(key).and_then(Value::as_bool).unwrap_or(default);
        Transitions {
            gap: seconds(GAP, Transitions::LONGEST_TRACK, default.gap),
            fade_out: seconds(FADE_OUT, Transitions::LONGEST_TRACK, default.fade_out),
            fade_in: seconds(FADE_IN, Transitions::LONGEST_TRACK, default.fade_in),
            play_fade: seconds(PLAY_FADE, Transitions::LONGEST_PLAY, default.play_fade),
            pause_fade: seconds(PAUSE_FADE, Transitions::LONGEST_PLAY, default.pause_fade),
            pause_on_mute: flag(PAUSE_ON_MUTE, default.pause_on_mute),
            resume_on_unmute: flag(RESUME_ON_UNMUTE, default.resume_on_unmute),
        }
    }

    pub fn save_transitions(transitions: Transitions) -> Result<(), String> {
        // Two decimals, so a slider's float noise never reaches the shared file.
        let seconds = |value: f32| json!((f64::from(value) * 100.0).round() / 100.0);
        let values = |transitions: Transitions| {
            [
                (GAP, seconds(transitions.gap)),
                (FADE_OUT, seconds(transitions.fade_out)),
                (FADE_IN, seconds(transitions.fade_in)),
                (PLAY_FADE, seconds(transitions.play_fade)),
                (PAUSE_FADE, seconds(transitions.pause_fade)),
                (PAUSE_ON_MUTE, json!(transitions.pause_on_mute)),
                (RESUME_ON_UNMUTE, json!(transitions.resume_on_unmute)),
            ]
        };
        Self::update(|settings| {
            settings.changed(values(transitions), values(Transitions::default()))
        })
    }

    /// Shared with the Flutter app, whose scanner applies the same limits.
    pub fn library_filter(&self) -> LibraryFilter {
        let default = LibraryFilter::default();
        let limit = |key: &str| self.0.get(key).and_then(Value::as_f64);
        LibraryFilter {
            include_videos: self
                .0
                .get(INCLUDE_VIDEOS)
                .and_then(Value::as_bool)
                .unwrap_or(default.include_videos),
            min_file_size: limit(MIN_FILE_SIZE).map_or(default.min_file_size, |size| size as u64),
            min_duration_ms: limit(MIN_DURATION).map_or(default.min_duration_ms, |ms| ms as i64),
        }
    }

    pub fn save_library_filter(filter: LibraryFilter) -> Result<(), String> {
        // Flutter reads the limits back as integers, so they must be written as integers.
        let values = |filter: LibraryFilter| {
            [
                (INCLUDE_VIDEOS, json!(filter.include_videos)),
                (MIN_FILE_SIZE, json!(filter.min_file_size)),
                (MIN_DURATION, json!(filter.min_duration_ms)),
            ]
        };
        Self::update(|settings| settings.changed(values(filter), values(LibraryFilter::default())))
    }

    /// The values worth writing. The Flutter app has defaults of its own, so settings nobody
    /// touched stay unwritten.
    fn changed<const N: usize>(
        &self,
        values: [(&str, Value); N],
        defaults: [(&str, Value); N],
    ) -> Map<String, Value> {
        values
            .into_iter()
            .zip(defaults)
            .filter(|((key, value), (_, default))| self.0.contains_key(*key) || value != default)
            .map(|((key, value), _)| (key.to_owned(), value))
            .collect()
    }

    pub fn ensure_device_id(&self) -> Result<String, String> {
        if let Some(id) = self.0.get(DEVICE_ID).and_then(Value::as_str) {
            return Ok(id.to_owned());
        }
        let mut id = wispie_core::listening::new_device_id()?;
        Self::update(|settings| {
            if let Some(current) = settings.0.get(DEVICE_ID).and_then(Value::as_str) {
                id = current.to_owned();
                return Map::new();
            }
            Map::from_iter([(DEVICE_ID.to_owned(), json!(id))])
        })?;
        Ok(id)
    }

    pub fn window_size(&self) -> Option<(f32, f32)> {
        let width = self.0.get(WINDOW_WIDTH)?.as_f64()? as f32;
        let height = self.0.get(WINDOW_HEIGHT)?.as_f64()? as f32;
        (width.is_finite() && width > 0.0 && height.is_finite() && height > 0.0)
            .then_some((width, height))
    }

    pub fn maximized(&self) -> bool {
        self.0
            .get(WINDOW_MAXIMIZED)
            .and_then(Value::as_bool)
            .unwrap_or(false)
    }

    pub fn add_music_folder(path: &Path) -> Result<(), String> {
        let path = path.to_str().ok_or_else(|| path.display().to_string())?;
        Self::update(|settings| {
            let mut records: Vec<_> = settings
                .folder_records()
                .into_iter()
                .map(str::to_owned)
                .collect();
            if !records
                .iter()
                .any(|record| folder_path(record).as_deref() == Some(path))
            {
                let record = json!({
                    "path": path,
                    "platform": std::env::consts::OS,
                    "treeUri": "",
                    "iosBookmarkId": "",
                })
                .to_string();
                records.push(record);
            }
            let excluded: Vec<_> = settings
                .strings(EXCLUDED_FOLDERS)
                .into_iter()
                .filter(|excluded| Path::new(excluded) != Path::new(path))
                .collect();
            Map::from_iter([
                (MUSIC_FOLDERS.to_owned(), json!(records)),
                (EXCLUDED_FOLDERS.to_owned(), json!(excluded)),
            ])
        })
    }

    pub fn remove_music_folder(path: &Path) -> Result<(), String> {
        let value = path.to_str().ok_or_else(|| path.display().to_string())?;
        Self::update(|settings| {
            let records: Vec<_> = settings
                .folder_records()
                .into_iter()
                .filter(|record| {
                    !folder_path(record).is_some_and(|folder| Path::new(&folder) == path)
                })
                .collect();
            let mut excluded = settings.strings(EXCLUDED_FOLDERS);
            if !excluded.iter().any(|folder| path.starts_with(folder)) {
                excluded.push(value);
            }
            Map::from_iter([
                (MUSIC_FOLDERS.to_owned(), json!(records)),
                (EXCLUDED_FOLDERS.to_owned(), json!(excluded)),
            ])
        })
    }

    pub fn save_controls(
        volume: Option<f32>,
        window: Option<(bool, f64, f64)>,
    ) -> Result<(), String> {
        Self::update(|_| {
            let mut changes = Map::new();
            if let Some(volume) = volume {
                changes.insert(VOLUME.into(), json!(volume));
            }
            if let Some((maximized, width, height)) = window {
                changes.insert(WINDOW_MAXIMIZED.into(), json!(maximized));
                if !maximized {
                    changes.insert(WINDOW_WIDTH.into(), json!(width));
                    changes.insert(WINDOW_HEIGHT.into(), json!(height));
                }
            }
            changes
        })
    }

    fn folder_records(&self) -> Vec<&str> {
        if !self.0.contains_key(MUSIC_FOLDERS) {
            return self
                .0
                .get(LEGACY_FOLDER)
                .and_then(Value::as_str)
                .into_iter()
                .collect();
        }
        self.strings(MUSIC_FOLDERS)
    }

    fn strings(&self, key: &str) -> Vec<&str> {
        self.0
            .get(key)
            .and_then(Value::as_array)
            .into_iter()
            .flatten()
            .filter_map(Value::as_str)
            .collect()
    }

    fn update(update: impl FnOnce(&Self) -> Map<String, Value>) -> Result<(), String> {
        let _guard = WRITE_LOCK.lock().unwrap_or_else(|error| error.into_inner());
        let current = Self::load()?;
        let mut changes = update(&current);
        changes.retain(|key, value| current.0.get(key).unwrap_or(&Value::Null) != value);
        if changes.is_empty() {
            return Ok(());
        }
        platform::save(current.0, changes)
    }
}

/// What plays when a track or the queue runs out.
#[derive(Clone, Copy, PartialEq, Eq, Default)]
pub enum Repeat {
    #[default]
    Off,
    All,
    One,
}

impl Repeat {
    const ALL: [Self; 3] = [Self::Off, Self::All, Self::One];

    fn id(self) -> &'static str {
        match self {
            Self::Off => "off",
            Self::All => "all",
            Self::One => "one",
        }
    }

    pub fn next(self) -> Self {
        match self {
            Self::Off => Self::All,
            Self::All => Self::One,
            Self::One => Self::Off,
        }
    }
}

/// How playback starts, stops and moves between tracks. Lengths are in seconds.
#[derive(Clone, Copy, PartialEq)]
pub struct Transitions {
    pub gap: f32,
    pub fade_out: f32,
    pub fade_in: f32,
    pub play_fade: f32,
    pub pause_fade: f32,
    pub pause_on_mute: bool,
    pub resume_on_unmute: bool,
}

impl Transitions {
    pub const LONGEST_TRACK: f32 = 12.0;
    pub const LONGEST_PLAY: f32 = 1.0;
}

impl Default for Transitions {
    fn default() -> Self {
        Self {
            gap: 0.0,
            fade_out: 0.0,
            fade_in: 0.0,
            play_fade: 0.3,
            pause_fade: 0.3,
            // The desktop mute button silences without stopping unless asked to.
            pause_on_mute: false,
            resume_on_unmute: true,
        }
    }
}

/// Where an automatic playlist can be listed, each hidden on its own.
#[derive(Clone, Copy, PartialEq, Eq)]
pub enum PlaylistPlace {
    Sidebar,
    Home,
}

impl PlaylistPlace {
    fn key(self) -> &'static str {
        match self {
            Self::Sidebar => SIDEBAR_HIDDEN_PLAYLISTS,
            Self::Home => HOME_HIDDEN_PLAYLISTS,
        }
    }
}

/// The Flutter app's song orders. Direction is chosen separately, except for
/// Recommended, which only reads best match first.
#[derive(Clone, Copy, PartialEq, Eq, Default)]
pub enum TrackSortKey {
    #[default]
    Title,
    Artist,
    Album,
    DateAdded,
    ReleaseDate,
    PlayCount,
    RecentlyPlayed,
    Recommended,
}

impl TrackSortKey {
    pub const ALL: [Self; 8] = [
        Self::Title,
        Self::Artist,
        Self::Album,
        Self::DateAdded,
        Self::ReleaseDate,
        Self::PlayCount,
        Self::RecentlyPlayed,
        Self::Recommended,
    ];

    fn id(self) -> &'static str {
        match self {
            Self::Title => "title",
            Self::Artist => "artist",
            Self::Album => "album",
            Self::DateAdded => "date_added",
            Self::ReleaseDate => "release_date",
            Self::PlayCount => "play_count",
            Self::RecentlyPlayed => "recently_played",
            Self::Recommended => "recommended",
        }
    }

    fn from_id(id: &str) -> Option<Self> {
        Self::ALL.into_iter().find(|key| key.id() == id)
    }

    /// Dates and counts read newest or most first, names from A.
    pub fn natural_descending(self) -> bool {
        matches!(
            self,
            Self::DateAdded | Self::ReleaseDate | Self::PlayCount | Self::RecentlyPlayed
        )
    }

    pub fn has_direction(self) -> bool {
        self != Self::Recommended
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Default)]
pub struct TrackSort {
    pub key: TrackSortKey,
    pub descending: bool,
}

impl TrackSort {
    /// The core rule to run, and whether its result is read backwards.
    pub fn core_order(self) -> (TrackOrder, bool) {
        let order = match self.key {
            TrackSortKey::Title => TrackOrder::Title,
            TrackSortKey::Artist => TrackOrder::Artist,
            TrackSortKey::Album => TrackOrder::Album,
            TrackSortKey::DateAdded => TrackOrder::DateAdded,
            // Both directions exist in the core, and both keep undated songs last.
            TrackSortKey::ReleaseDate if self.descending => {
                return (TrackOrder::ReleaseNewest, false);
            }
            TrackSortKey::ReleaseDate => return (TrackOrder::ReleaseOldest, false),
            TrackSortKey::PlayCount => TrackOrder::PlayCount,
            TrackSortKey::RecentlyPlayed => TrackOrder::RecentlyPlayed,
            TrackSortKey::Recommended => return (TrackOrder::Recommended, false),
        };
        (order, self.descending != self.key.natural_descending())
    }
}

fn folder_path(record: &str) -> Option<String> {
    let record = record.trim();
    let path = if record.starts_with('{') {
        let value: Value = serde_json::from_str(record).ok()?;
        value.get("path")?.as_str()?.to_owned()
    } else {
        record.to_owned()
    };
    (!path.is_empty()).then_some(path)
}

#[cfg(target_os = "macos")]
mod platform {
    use objc2_core_foundation::{
        CFArray, CFBoolean, CFNumber, CFPreferencesAppSynchronize, CFPreferencesCopyAppValue,
        CFPreferencesSetAppValue, CFString, CFType,
    };
    use serde_json::{Map, Value, json};

    use super::{APP_ID, KEYS, PREFIX, SYNC_KEYS};

    pub fn load() -> Result<Map<String, Value>, String> {
        let domain = CFString::from_str(APP_ID);
        let shared = SYNC_KEYS
            .iter()
            .chain(wispie_core::sync_payload::SYNCABLE_SETTINGS_KEYS)
            .map(|key| format!("{PREFIX}{key}"));
        Ok(KEYS
            .iter()
            .map(|&key| key.to_owned())
            .chain(shared)
            .filter_map(|key| {
                let value = CFPreferencesCopyAppValue(&CFString::from_str(&key), &domain)?;
                let value = from_preference(&value)?;
                Some((key, value))
            })
            .collect())
    }

    pub fn save(_: Map<String, Value>, changes: Map<String, Value>) -> Result<(), String> {
        let domain = CFString::from_str(APP_ID);
        for (key, value) in changes {
            let key = CFString::from_str(&key);
            // All values here are valid property-list types.
            unsafe {
                match value {
                    Value::Array(values) => {
                        let strings: Vec<_> = values
                            .iter()
                            .filter_map(Value::as_str)
                            .map(CFString::from_str)
                            .collect();
                        let array = CFArray::from_retained_objects(&strings);
                        CFPreferencesSetAppValue(&key, Some(array.as_opaque()), &domain);
                    }
                    Value::Bool(value) => {
                        CFPreferencesSetAppValue(&key, Some(CFBoolean::new(value)), &domain)
                    }
                    Value::Number(value) => {
                        let number = match value.as_i64() {
                            Some(value) => CFNumber::new_i64(value),
                            None => CFNumber::new_f64(value.as_f64().expect("settings number")),
                        };
                        CFPreferencesSetAppValue(&key, Some(&number), &domain);
                    }
                    Value::String(value) => {
                        let value = CFString::from_str(&value);
                        CFPreferencesSetAppValue(&key, Some(&value), &domain);
                    }
                    Value::Null => CFPreferencesSetAppValue(&key, None, &domain),
                    Value::Object(_) => unreachable!("unsupported setting value"),
                }
            }
        }
        CFPreferencesAppSynchronize(&domain)
            .then_some(())
            .ok_or_else(|| APP_ID.to_owned())
    }

    fn from_preference(value: &CFType) -> Option<Value> {
        if let Some(array) = value.downcast_ref::<CFArray>() {
            // Preferences arrays contain property-list objects.
            let array = unsafe { array.cast_unchecked::<CFType>() };
            return Some(Value::Array(
                array
                    .iter()
                    .filter_map(|value| {
                        value
                            .downcast_ref::<CFString>()
                            .map(|value| json!(value.to_string()))
                    })
                    .collect(),
            ));
        }
        if let Some(value) = value.downcast_ref::<CFString>() {
            return Some(json!(value.to_string()));
        }
        if let Some(value) = value.downcast_ref::<CFBoolean>() {
            return Some(json!(value.as_bool()));
        }
        let number = value.downcast_ref::<CFNumber>()?;
        // Synced settings are compared by their JSON, where 1 and 1.0 differ.
        if number.is_float_type() {
            number.as_f64().map(|value| json!(value))
        } else {
            number.as_i64().map(|value| json!(value))
        }
    }
}

#[cfg(not(target_os = "macos"))]
pub use platform::support_directory;

/// Flutter's application support directory, inside its sandbox when the library is there.
#[cfg(target_os = "macos")]
pub fn support_directory() -> Option<std::path::PathBuf> {
    let sandbox = dirs::home_dir()?.join("Library/Containers/com.sillygru.wispie/Data");
    let data = match crate::library::library_directory() {
        Ok(library) if library.starts_with(&sandbox) => sandbox.join("Library/Application Support"),
        _ => dirs::data_dir()?,
    };
    Some(data.join(APP_ID))
}

#[cfg(not(target_os = "macos"))]
mod platform {
    use std::{fs, io, path::PathBuf};

    use serde_json::{Map, Value};

    use crate::labels;

    pub fn load() -> Result<Map<String, Value>, String> {
        let path = preferences_file()?;
        match fs::read(&path) {
            Ok(bytes) => serde_json::from_slice(&bytes)
                .map_err(|error| format!("{}: {error}", path.display())),
            Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(Map::new()),
            Err(error) => Err(format!("{}: {error}", path.display())),
        }
    }

    pub fn save(
        mut current: Map<String, Value>,
        changes: Map<String, Value>,
    ) -> Result<(), String> {
        let path = preferences_file()?;
        let directory = path.parent().expect("preferences directory");
        for (key, value) in changes {
            if value.is_null() {
                current.remove(&key);
            } else {
                current.insert(key, value);
            }
        }
        let write = || -> io::Result<()> {
            fs::create_dir_all(directory)?;
            let mut file = tempfile::NamedTempFile::new_in(directory)?;
            serde_json::to_writer(file.as_file_mut(), &current)?;
            file.as_file().sync_all()?;
            file.persist(path.as_path()).map_err(|error| error.error)?;
            Ok(())
        };
        write().map_err(|error| format!("{}: {error}", path.display()))
    }

    fn preferences_file() -> Result<PathBuf, String> {
        support_directory()
            .map(|directory| directory.join("shared_preferences.json"))
            .ok_or_else(|| labels::SETTINGS_ERROR.to_owned())
    }

    /// Flutter's application support directory.
    pub fn support_directory() -> Option<PathBuf> {
        let data = dirs::data_dir()?;
        #[cfg(target_os = "linux")]
        let directory = {
            let standard = data.join(super::APP_ID);
            let legacy = data.join("wispie");
            if standard.is_dir() || !legacy.is_dir() {
                standard
            } else {
                legacy
            }
        };
        #[cfg(target_os = "windows")]
        let directory = data.join("com.sillygru").join("wispie");
        Some(directory)
    }
}
