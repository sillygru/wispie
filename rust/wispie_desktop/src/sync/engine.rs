//! One sync run. `wispie_core::sync_workflow` decides the steps; this carries them out.

use std::{
    fs,
    path::{Path, PathBuf},
    time::{SystemTime, UNIX_EPOCH},
};

use serde_json::{Map, Value, json};
use wispie_core::{
    CheckpointGuard, CloudCheckpoint, CurrentQueue, Library, LocalCheckpoint, SYNC_CATEGORIES,
    SyncBuild, library_clock,
    sync_crypto::{BlobKind, decode_blob, encode_blob},
    sync_payload::SYNCABLE_SETTINGS_KEYS,
    sync_workflow::{
        Mode, Operation, PUSH_ATTEMPTS, PullStep, PushStep, Retry, Step, delta_page,
        finish_backfill, pull_steps, push_steps, reset_checkpoint, retry, steps,
    },
};

use super::{
    account::Account,
    api::{ApiError, CloudState},
};
use crate::{artwork::cache_directory, labels, settings::Settings};

const EPOCH: &str = "sync_epoch";
const CURSOR: &str = "sync_cursor_seq";
const HIGHEST_EPOCH: &str = "sync_highest_epoch";
const HIGHEST_HEAD: &str = "sync_highest_head";
const INITIAL_DONE: &str = "sync_initial_done";
const SNAPSHOT_APPLIED: &str = "sync_snapshot_applied";
const EPOCH_CHANGED: &str = "sync_epoch_changed";
const LAST_SYNC: &str = "sync_last_sync_ms";
const LAST_COMPACTION: &str = "sync_last_compaction_ms";
const SETTINGS_SEEN: &str = "sync_settings_seen";
const PENDING_PULL: &str = "sync_pending_category_pull";
const STASHED_QUEUE: &str = "sync_stashed_remote_queue";
const CATEGORIES: &str = "sync_categories";
const AUTO_SYNC: &str = "auto_sync_enabled";
const QUEUE_PRIORITY: &str = "sync_queue_priority";
const CLOCK: &str = "sync_hlc_last";
/// Everything the engine remembers about one account.
const ENGINE_STATE: [&str; 11] = [
    EPOCH,
    CURSOR,
    HIGHEST_EPOCH,
    HIGHEST_HEAD,
    INITIAL_DONE,
    SNAPSHOT_APPLIED,
    EPOCH_CHANGED,
    LAST_SYNC,
    LAST_COMPACTION,
    SETTINGS_SEEN,
    PENDING_PULL,
];

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Phase {
    Checking,
    DownloadingSnapshot,
    ApplyingSnapshot,
    DownloadingChanges,
    Merging,
    PreparingUpload,
    Encrypting,
    Uploading,
    Finishing,
}

impl Phase {
    pub fn label(self) -> &'static str {
        match self {
            Self::Checking => labels::SYNC_PHASE_CHECKING_CLOUD,
            Self::DownloadingSnapshot => labels::SYNC_PHASE_DOWNLOADING_BACKUP,
            Self::ApplyingSnapshot => labels::SYNC_PHASE_APPLYING_BACKUP,
            Self::DownloadingChanges => labels::SYNC_PHASE_DOWNLOADING_CHANGES,
            Self::Merging => labels::SYNC_PHASE_MERGING,
            Self::PreparingUpload => labels::SYNC_PHASE_PREPARING_UPLOAD,
            Self::Encrypting => labels::SYNC_PHASE_ENCRYPTING,
            Self::Uploading => labels::SYNC_PHASE_UPLOADING,
            Self::Finishing => labels::SYNC_PHASE_FINISHING,
        }
    }
}

#[derive(Clone, Copy)]
pub struct Progress {
    pub phase: Phase,
    pub done: u64,
    pub total: u64,
}

pub enum SyncError {
    Api(ApiError),
    /// Another device replaced the cloud data; the listener has to choose what happens next.
    EpochChanged,
}

impl From<ApiError> for SyncError {
    fn from(error: ApiError) -> Self {
        Self::Api(error)
    }
}

impl From<String> for SyncError {
    fn from(error: String) -> Self {
        Self::Api(error.into())
    }
}

type Result<T> = std::result::Result<T, SyncError>;

/// What the settings page shows and the scheduler goes by, as both apps store it.
#[derive(Clone, Default)]
pub struct Preferences {
    pub ready: bool,
    pub paused: bool,
    pub last_sync_ms: Option<i64>,
    pub automatic: bool,
    pub prefer_cloud_queue: bool,
    pub categories: Vec<String>,
}

fn number(settings: &Settings, key: &str) -> Option<i64> {
    let value = settings.shared(key)?;
    value
        .as_i64()
        .or_else(|| value.as_f64().map(|value| value as i64))
}

fn names(settings: &Settings, key: &str) -> Option<Vec<String>> {
    serde_json::from_str(settings.shared(key)?.as_str()?).ok()
}

impl Preferences {
    pub fn read(settings: &Settings) -> Self {
        let flag = |key: &str| settings.shared(key).and_then(Value::as_bool);
        Self {
            ready: flag(INITIAL_DONE) == Some(true),
            paused: number(settings, EPOCH_CHANGED).is_some(),
            last_sync_ms: number(settings, LAST_SYNC),
            automatic: flag(AUTO_SYNC) != Some(false),
            prefer_cloud_queue: settings.shared(QUEUE_PRIORITY).and_then(Value::as_str)
                == Some("cloud"),
            categories: names(settings, CATEGORIES)
                .map(|chosen| {
                    SYNC_CATEGORIES
                        .iter()
                        .filter(|category| chosen.iter().any(|name| name == *category))
                        .map(|category| (*category).to_owned())
                        .collect()
                })
                .unwrap_or_else(|| SYNC_CATEGORIES.map(str::to_owned).to_vec()),
        }
    }

    pub fn save_automatic(enabled: bool) -> std::result::Result<(), String> {
        Settings::save_shared([(AUTO_SYNC, json!(enabled))])
    }

    pub fn save_prefer_cloud_queue(prefer: bool) -> std::result::Result<(), String> {
        let value = if prefer { "cloud" } else { "local" };
        Settings::save_shared([(QUEUE_PRIORITY, json!(value))])
    }

    /// A category that was just switched on needs one full pull of its own.
    pub fn save_category(category: &str, enabled: bool) -> std::result::Result<(), String> {
        let settings = Settings::load()?;
        let mut categories = Self::read(&settings).categories;
        categories.retain(|name| name != category);
        let mut changes = Vec::new();
        if enabled {
            categories.push(category.to_owned());
            let mut pending = names(&settings, PENDING_PULL).unwrap_or_default();
            if !pending.iter().any(|name| name == category) {
                pending.push(category.to_owned());
            }
            changes.push((PENDING_PULL, json!(json!(pending).to_string())));
        }
        categories.sort_unstable();
        changes.push((CATEGORIES, json!(json!(categories).to_string())));
        Settings::save_shared(changes)
    }

    pub fn forget_engine() -> std::result::Result<(), String> {
        Settings::save_shared(ENGINE_STATE.map(|key| (key, Value::Null)))
    }
}

/// Carries the library clock over from the last run, before anything is stamped.
pub fn restore_clock(settings: &Settings) {
    if let Some(clock) = number(settings, CLOCK) {
        wispie_core::observe_clock(clock);
    }
}

pub struct Engine<'a> {
    pub account: &'a Account,
    pub directory: PathBuf,
    pub device_id: String,
    /// Started by hand, which is what lets the cloud queue replace the one here.
    pub manual: bool,
    pub report: &'a dyn Fn(Progress),
}

#[derive(Default)]
pub struct Outcome {
    /// The library has something new to show.
    pub changed: bool,
    pub queue: Option<CurrentQueue>,
}

struct Run<'a> {
    engine: &'a Engine<'a>,
    library: Library,
    data_key: Vec<u8>,
    categories: Vec<String>,
    outcome: Outcome,
}

impl Engine<'_> {
    pub fn run(&self, mode: Mode) -> Result<Outcome> {
        let preferences = Preferences::read(&Settings::load()?);
        let mut run = Run {
            engine: self,
            library: Library::open_local(&self.directory)?,
            data_key: self.account.data_key()?,
            categories: preferences.categories,
            outcome: Outcome::default(),
        };
        let result = run.flow(mode);
        let kept = Settings::save_shared([(CLOCK, json!(library_clock()))]);
        result?;
        kept?;
        Ok(run.outcome)
    }
}

impl Run<'_> {
    fn emit(&self, phase: Phase) {
        self.progress(phase, 0, 0);
    }

    fn progress(&self, phase: Phase, done: u64, total: u64) {
        (self.engine.report)(Progress { phase, done, total });
    }

    fn get(&self, key: &str) -> Result<i64> {
        Ok(number(&Settings::load()?, key).unwrap_or_default())
    }

    fn set(&self, key: &'static str, value: Value) -> Result<()> {
        Ok(Settings::save_shared([(key, value)])?)
    }

    fn syncs(&self, category: &str) -> bool {
        self.categories.iter().any(|name| name == category)
    }

    fn flow(&mut self, mode: Mode) -> Result<()> {
        let preferences = Preferences::read(&Settings::load()?);
        let mut cloud = None;
        let mut snapshot = None;
        let mut pushed = false;
        for step in steps(mode, preferences.ready, preferences.paused) {
            // Every step after reading the cloud has its state.
            let read = |cloud: &Option<CloudState>| cloud.as_ref().map_or(0, |cloud| cloud.epoch);
            match step {
                Step::NotReady => return Err(labels::SYNC_NOT_READY.to_owned().into()),
                Step::EpochPaused => return Err(SyncError::EpochChanged),
                Step::ReadCloud => {
                    self.emit(Phase::Checking);
                    cloud = Some(self.engine.account.api.state()?);
                }
                Step::Guard => self.guard(state(&cloud)?)?,
                Step::DetectSettings => self.detect_settings()?,
                Step::PullCategories => {
                    let pending: Vec<_> = names(&Settings::load()?, PENDING_PULL)
                        .unwrap_or_default()
                        .into_iter()
                        .filter(|name| self.syncs(name))
                        .collect();
                    if !pending.is_empty() {
                        let cloud = state(&cloud)?;
                        self.pull(cloud, &pending, cloud.snapshot.is_some(), false, true)?;
                    }
                }
                Step::Pull => self.pull_all(state(&cloud)?, false)?,
                Step::ApplyManualQueue => {
                    if self.engine.manual
                        && preferences.prefer_cloud_queue
                        && self.syncs("current_queue")
                    {
                        self.apply_queue()?;
                    }
                }
                Step::Push => pushed = self.push()?,
                Step::RefreshAfterPush => {
                    if pushed {
                        cloud = Some(self.engine.account.api.state()?);
                    }
                }
                Step::Compact => self.compact(state(&cloud)?)?,
                Step::RecordHighest => {
                    let (local, cloud) = checkpoints(state(&cloud)?)?;
                    if let Some((epoch, head)) = local.highest_update(&cloud) {
                        Settings::save_shared([
                            (HIGHEST_EPOCH, json!(epoch)),
                            (HIGHEST_HEAD, json!(head)),
                        ])?;
                    }
                }
                Step::StampLastSync => self.set(LAST_SYNC, json!(now_ms()))?,
                Step::CollectTombstones => self.library.collect_sync_tombstones(now_ms())?,
                Step::PrepareReset => self.emit(Phase::PreparingUpload),
                Step::UploadReset => {
                    let epoch = read(&cloud);
                    let batch = self.build(|library, build| library.sync_snapshot(build))?;
                    let blob = self.encode(BlobKind::Snapshot, epoch + 1, &batch.payload)?;
                    cloud = Some(self.upload(&blob, "reset", epoch, 0)?);
                    snapshot = Some(batch);
                }
                Step::MarkPushed => {
                    self.emit(Phase::Finishing);
                    if let Some(snapshot) = &snapshot {
                        self.library.acknowledge_sync(snapshot)?;
                    }
                }
                Step::ResetCheckpoint => {
                    Settings::save_shared(reset_checkpoint(mode, read(&cloud)))?;
                }
                Step::AdoptIfNeeded => {
                    let epoch = read(&cloud);
                    if epoch != self.get(EPOCH)? || !preferences.ready {
                        Settings::save_shared(reset_checkpoint(mode, epoch))?;
                        self.library
                            .mark_sync_dirty(&self.categories, &synced_settings()?)?;
                    }
                }
                Step::MarkInitialDone => self.set(INITIAL_DONE, json!(true))?,
                Step::Sync => return self.flow(Mode::Sync),
                Step::Wipe => {
                    self.outcome.changed = true;
                    self.library.wipe_sync(&self.categories)?;
                }
                Step::PullBulk => self.pull_all(state(&cloud)?, true)?,
                Step::RefreshSettings => self.remember_settings()?,
            }
        }
        Ok(())
    }

    fn guard(&self, cloud: &CloudState) -> Result<()> {
        let (local, checkpoint) = checkpoints(cloud)?;
        match local.guard(&checkpoint) {
            CheckpointGuard::Ready => Ok(()),
            CheckpointGuard::EpochChanged => {
                self.set(EPOCH_CHANGED, json!(cloud.epoch))?;
                Err(SyncError::EpochChanged)
            }
            CheckpointGuard::Rollback => Err(labels::SYNC_ROLLED_BACK.to_owned().into()),
        }
    }

    fn pull_all(&mut self, cloud: &CloudState, bulk: bool) -> Result<()> {
        let (local, checkpoint) = checkpoints(cloud)?;
        let categories = self.categories.clone();
        let snapshot = local.needs_snapshot(&checkpoint);
        match self.pull(cloud, &categories, snapshot, bulk, false) {
            Err(SyncError::Api(error))
                if matches!(
                    retry(Operation::Pull, error.status, &error.code, 0),
                    Retry::RefreshSnapshot
                ) =>
            {
                // The deltas this device still needed are gone; the snapshot holds them.
                let cloud = self.engine.account.api.state()?;
                self.pull(&cloud, &categories, true, false, false)
            }
            result => result,
        }
    }

    fn pull(
        &mut self,
        cloud: &CloudState,
        categories: &[String],
        snapshot: bool,
        bulk: bool,
        backfill: bool,
    ) -> Result<()> {
        let mut cursor = if backfill { 0 } else { self.get(CURSOR)? };
        let mut payload = Value::Null;
        for step in pull_steps(snapshot, backfill, bulk) {
            match step {
                PullStep::DownloadSnapshot => (payload, cursor) = self.download(cloud)?,
                PullStep::MergeSnapshot | PullStep::ImportSnapshot => {
                    self.emit(Phase::ApplyingSnapshot);
                    let import = matches!(step, PullStep::ImportSnapshot);
                    self.apply(payload.take(), categories, import)?;
                }
                PullStep::RefreshSettings => self.remember_settings()?,
                PullStep::RemoveDownload => {
                    if let Some(directory) = download_directory() {
                        let _ = fs::remove_dir_all(directory);
                    }
                }
                PullStep::SaveSnapshot => {
                    Settings::save_shared([
                        (CURSOR, json!(cursor)),
                        (SNAPSHOT_APPLIED, json!(true)),
                    ])?;
                }
                PullStep::PullDeltas => self.pull_deltas(cursor, categories, backfill)?,
                PullStep::CompleteBackfill => {
                    let pending = names(&Settings::load()?, PENDING_PULL).unwrap_or_default();
                    self.set(PENDING_PULL, json!(finish_backfill(pending, categories)))?;
                }
            }
        }
        Ok(())
    }

    /// The cloud snapshot, and the delta it was taken after.
    fn download(&self, cloud: &CloudState) -> Result<(Value, i64)> {
        self.emit(Phase::DownloadingSnapshot);
        let directory =
            download_directory().ok_or_else(|| labels::DOCUMENTS_UNAVAILABLE.to_owned())?;
        // Named after its snapshot, so a partial file is only carried on with its own rest.
        let id: String = cloud
            .snapshot
            .iter()
            .flat_map(|(id, _)| id.chars())
            .filter(char::is_ascii_alphanumeric)
            .collect();
        let path = directory.join(format!("{id}.dl"));
        if !path.is_file() {
            let _ = fs::remove_dir_all(&directory);
        }
        fs::create_dir_all(&directory).map_err(|error| file_error(&directory, error))?;
        let meta = self
            .engine
            .account
            .api
            .download_snapshot(&path, &|done, total| {
                self.progress(Phase::DownloadingSnapshot, done, total);
            })?;
        let blob = fs::read(&path).map_err(|error| file_error(&path, error))?;
        let epoch = if meta.epoch == 0 {
            cloud.epoch
        } else {
            meta.epoch
        };
        match self.decode(BlobKind::Snapshot, epoch, &blob) {
            Ok(payload) => Ok((payload, meta.base_seq)),
            Err(error) => {
                let _ = fs::remove_file(&path);
                Err(error)
            }
        }
    }

    fn pull_deltas(&mut self, from: i64, categories: &[String], backfill: bool) -> Result<()> {
        let mut cursor = from;
        loop {
            self.emit(Phase::DownloadingChanges);
            let page = self
                .engine
                .account
                .api
                .pull_deltas(cursor, &|done, total| {
                    self.progress(Phase::DownloadingChanges, done, total);
                })?;
            let sequences: Vec<_> = page.frames.iter().map(|(sequence, _)| *sequence).collect();
            let plan = delta_page(&sequences, page.more, backfill);
            let epoch = self.get(EPOCH)?;
            for ((_, blob), checkpoint) in page.frames.iter().zip(&plan.checkpoints) {
                let payload = self.decode(BlobKind::Delta, epoch, blob)?;
                self.emit(Phase::Merging);
                self.apply(payload, categories, false)?;
                if let Some(checkpoint) = checkpoint {
                    self.set(CURSOR, json!(checkpoint))?;
                }
            }
            self.remember_settings()?;
            match plan.next {
                Some(next) => cursor = next,
                None => return Ok(()),
            }
        }
    }

    fn apply(&mut self, payload: Value, categories: &[String], bulk: bool) -> Result<()> {
        let settings = Settings::load()?;
        let stash = settings.shared(STASHED_QUEUE).and_then(Value::as_str);
        let applied = self.library.apply_sync(
            payload,
            &self.engine.device_id,
            categories,
            bulk,
            stash,
            now_ms(),
        )?;
        self.outcome.changed |= applied.total > 0;
        if let Some(queue) = applied.queue {
            self.set(STASHED_QUEUE, json!(queue.to_string()))?;
        }
        for record in &applied.settings {
            let (Some(key), value) = (record["key"].as_str(), &record["value"]) else {
                continue;
            };
            let hlc = record["hlc"].as_i64().unwrap_or_default();
            if value.is_null()
                || value.is_object()
                || !self.library.accepts_sync_setting(key, hlc)?
            {
                continue;
            }
            Settings::save_shared([(key, value.clone())])?;
            self.library.sync_setting_applied(key, hlc)?;
        }
        Ok(())
    }

    fn apply_queue(&mut self) -> Result<()> {
        let settings = Settings::load()?;
        let Some(stash) = settings.shared(STASHED_QUEUE).and_then(Value::as_str) else {
            return Ok(());
        };
        let applied = self.library.apply_stashed_queue(stash)?;
        self.set(STASHED_QUEUE, json!(applied.stash))?;
        self.outcome.queue = applied.queue;
        Ok(())
    }

    /// Uploads what changed here. Returns whether there was anything.
    fn push(&mut self) -> Result<bool> {
        let mut pushed = false;
        let mut refresh_head = false;
        let mut attempt = 0;
        loop {
            match push_steps(attempt, PUSH_ATTEMPTS, refresh_head).start {
                PushStep::PullHead => {
                    let cloud = self.engine.account.api.state()?;
                    self.pull_all(&cloud, false)?;
                    refresh_head = false;
                    attempt += 1;
                    continue;
                }
                PushStep::Exhausted => return Err(labels::SYNC_CLOUD_BUSY.to_owned().into()),
                _ => self.emit(Phase::PreparingUpload),
            }
            let epoch = self.get(EPOCH)?;
            for batch in self.build(|library, build| library.sync_deltas(build))? {
                self.emit(Phase::Encrypting);
                let blob = self.encode(BlobKind::Delta, epoch, &batch.payload)?;
                self.emit(Phase::Uploading);
                let head = self.get(CURSOR)?;
                let error = match self.engine.account.api.push_delta(blob, epoch, head) {
                    Ok(sequence) => {
                        self.set(CURSOR, json!(sequence))?;
                        self.library.acknowledge_sync(&batch)?;
                        pushed = true;
                        continue;
                    }
                    Err(error) => error,
                };
                match retry(Operation::Push, error.status, &error.code, attempt) {
                    Retry::PauseEpoch => {
                        let epoch = error.extra["epoch"].as_i64().unwrap_or(epoch + 1);
                        self.set(EPOCH_CHANGED, json!(epoch))?;
                        return Err(SyncError::EpochChanged);
                    }
                    Retry::RefreshHead => {
                        refresh_head = true;
                        break;
                    }
                    _ => return Err(error.into()),
                }
            }
            if !refresh_head {
                return Ok(pushed);
            }
        }
    }

    fn compact(&mut self, cloud: &CloudState) -> Result<()> {
        let (local, checkpoint) = checkpoints(cloud)?;
        let all = SYNC_CATEGORIES.iter().all(|category| self.syncs(category));
        if !local.should_compact(&checkpoint, all, now_ms()) {
            return Ok(());
        }
        self.emit(Phase::PreparingUpload);
        let batch = self.build(|library, build| library.sync_snapshot(build))?;
        let blob = self.encode(BlobKind::Snapshot, local.epoch, &batch.payload)?;
        // Only an optimisation, so a refusal waits for the next sync.
        if self
            .upload(&blob, "snapshot", local.epoch, local.cursor)
            .is_ok()
        {
            self.set(LAST_COMPACTION, json!(now_ms()))?;
        }
        Ok(())
    }

    fn build<T>(
        &mut self,
        build: impl FnOnce(&mut Library, &SyncBuild) -> std::result::Result<T, String>,
    ) -> Result<T> {
        let settings = if self.syncs("settings") {
            synced_settings()?
        } else {
            Map::new()
        };
        Ok(build(
            &mut self.library,
            &SyncBuild {
                device_id: &self.engine.device_id,
                device_name: std::env::consts::OS,
                categories: &self.categories,
                settings: &settings,
                now_ms: now_ms(),
            },
        )?)
    }

    fn upload(&self, blob: &[u8], kind: &str, epoch: i64, base: i64) -> Result<CloudState> {
        Ok(self
            .engine
            .account
            .api
            .upload(blob, kind, epoch, base, &|done, total| {
                self.progress(Phase::Uploading, done, total);
            })?)
    }

    fn encode(&self, kind: BlobKind, epoch: i64, payload: &Value) -> Result<Vec<u8>> {
        self.emit(Phase::Encrypting);
        let id = &self.engine.account.id;
        Ok(encode_blob(&self.data_key, id, kind, epoch, payload)?)
    }

    fn decode(&self, kind: BlobKind, epoch: i64, blob: &[u8]) -> Result<Value> {
        let id = &self.engine.account.id;
        decode_blob(&self.data_key, id, kind, epoch, blob)
            .map_err(|_| labels::SYNC_UNREADABLE.to_owned().into())
    }

    /// Settings are written from many places, so changes are found against the last sync's copy.
    fn detect_settings(&mut self) -> Result<()> {
        if !self.syncs("settings") {
            return Ok(());
        }
        let seen: Map<String, Value> = Settings::load()?
            .shared(SETTINGS_SEEN)
            .and_then(Value::as_str)
            .and_then(|seen| serde_json::from_str(seen).ok())
            .unwrap_or_default();
        for (key, value) in synced_settings()? {
            if seen.get(&key).and_then(Value::as_str) != Some(value.to_string().as_str()) {
                self.library.sync_setting_changed(&key)?;
            }
        }
        self.remember_settings()
    }

    fn remember_settings(&self) -> Result<()> {
        if !self.syncs("settings") {
            return Ok(());
        }
        let seen: Map<String, Value> = synced_settings()?
            .into_iter()
            .map(|(key, value)| (key, json!(value.to_string())))
            .collect();
        self.set(SETTINGS_SEEN, json!(Value::Object(seen).to_string()))
    }
}

fn state(cloud: &Option<CloudState>) -> Result<&CloudState> {
    cloud
        .as_ref()
        .ok_or_else(|| labels::SYNC_BAD_RESPONSE.to_owned().into())
}

fn checkpoints(cloud: &CloudState) -> Result<(LocalCheckpoint, CloudCheckpoint)> {
    let settings = Settings::load()?;
    let value = |key| number(&settings, key).unwrap_or_default();
    Ok((
        LocalCheckpoint {
            epoch: value(EPOCH),
            cursor: value(CURSOR),
            highest_epoch: value(HIGHEST_EPOCH),
            highest_head: value(HIGHEST_HEAD),
            snapshot_applied: settings.shared(SNAPSHOT_APPLIED) == Some(&json!(true)),
            last_compaction_ms: value(LAST_COMPACTION),
        },
        CloudCheckpoint {
            epoch: cloud.epoch,
            head: cloud.head,
            snapshot_base: cloud.snapshot.as_ref().map(|(_, base)| *base),
            compaction_recommended: cloud.compaction_recommended,
        },
    ))
}

fn synced_settings() -> Result<Map<String, Value>> {
    let settings = Settings::load()?;
    Ok(SYNCABLE_SETTINGS_KEYS
        .iter()
        .filter_map(|key| Some(((*key).to_owned(), settings.shared(key)?.clone())))
        .collect())
}

fn download_directory() -> Option<PathBuf> {
    Some(cache_directory()?.join("sync"))
}

fn file_error(path: &Path, error: std::io::Error) -> String {
    format!("{}: {error}", path.display())
}

pub fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis() as i64
}
