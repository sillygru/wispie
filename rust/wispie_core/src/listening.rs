use std::{
    path::Path,
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};

use serde_json::{json, Map, Value};
use sha1::{Digest, Sha1};

use crate::{helpers::uuid_v4, playback::stats_record};

pub const MAX_PENDING_EVENTS: usize = 500;

pub(crate) fn known_artist(artist: &str) -> bool {
    !matches!(artist.trim(), "" | "Unknown Artist")
}

pub fn new_device_id() -> Result<String, String> {
    let mut bytes = [0; 16];
    getrandom::getrandom(&mut bytes).map_err(|error| error.to_string())?;
    Ok(format!("{:x}", Sha1::digest(bytes))[..12].to_owned())
}

pub(crate) fn stamp_event(
    mut event: Map<String, Value>,
    platform: &str,
    session_id: &str,
    device_id: &str,
    timestamp: f64,
) -> Map<String, Value> {
    event.insert("platform".into(), json!(platform));
    event.insert("session_id".into(), json!(session_id));
    event.insert("device_id".into(), json!(device_id));
    event.insert("timestamp".into(), json!(timestamp));
    event
}

pub fn write_events(directory: &Path, events: &[Value]) -> Result<(), String> {
    crate::db::playback::write_local_events(directory, events)
}

pub struct ListeningSession {
    id: String,
    platform: &'static str,
    device_id: String,
    foreground: bool,
    current: Option<Listen>,
}

/// How a listen began. Values are the `playevent.origin` and `entry` strings
/// read by `taste_listen`.
#[derive(Clone, Copy)]
pub struct ListenStart {
    pub source: &'static str,
    pub origin: Option<&'static str>,
    pub entry: &'static str,
    pub position: Duration,
}

struct Listen {
    id: String,
    filename: String,
    source: &'static str,
    origin: Option<&'static str>,
    entry: &'static str,
    start_position: f64,
    duration: Duration,
    active_since: Option<Instant>,
    foreground: Duration,
    background: Duration,
    // Increments since the last written flush.
    seek_count: u32,
    seek_forward: f64,
    seek_back: f64,
    pause_count: u32,
}

/// Minutes east of UTC on this machine right now.
pub fn local_offset_minutes() -> i32 {
    chrono::Local::now().offset().local_minus_utc() / 60
}

impl ListeningSession {
    pub fn new(
        platform: &'static str,
        device_id: String,
        foreground: bool,
    ) -> Result<Self, String> {
        Ok(Self {
            id: uuid_v4()?,
            platform,
            device_id,
            foreground,
            current: None,
        })
    }

    pub fn start(
        &mut self,
        filename: &str,
        duration: Option<Duration>,
        start: ListenStart,
        now: Instant,
    ) -> Result<(), String> {
        self.current = Some(Listen {
            id: uuid_v4()?,
            filename: filename.to_owned(),
            source: start.source,
            origin: start.origin,
            entry: start.entry,
            start_position: start.position.as_secs_f64(),
            duration: duration.unwrap_or_default(),
            active_since: Some(now),
            foreground: Duration::ZERO,
            background: Duration::ZERO,
            seek_count: 0,
            seek_forward: 0.0,
            seek_back: 0.0,
            pause_count: 0,
        });
        Ok(())
    }

    /// Follows the song being heard to its new filename.
    pub fn rename(&mut self, from: &str, to: &str) {
        if let Some(listen) = self
            .current
            .as_mut()
            .filter(|listen| listen.filename == from)
        {
            listen.filename = to.to_owned();
        }
    }

    /// A playhead jump within the current listen.
    pub fn seek(&mut self, from: Duration, to: Duration) {
        if let Some(listen) = &mut self.current {
            listen.seek_count += 1;
            let delta = to.as_secs_f64() - from.as_secs_f64();
            if delta >= 0.0 {
                listen.seek_forward += delta;
            } else {
                listen.seek_back -= delta;
            }
        }
    }

    pub fn pause(&mut self) {
        if let Some(listen) = &mut self.current {
            listen.pause_count += 1;
        }
    }

    pub fn resume(&mut self, now: Instant) {
        if let Some(listen) = &mut self.current {
            listen.active_since.get_or_insert(now);
        }
    }

    pub fn set_foreground(&mut self, foreground: bool, now: Instant) {
        self.accrue(now);
        self.foreground = foreground;
    }

    fn accrue(&mut self, now: Instant) {
        let Some(listen) = &mut self.current else {
            return;
        };
        let Some(started) = listen.active_since else {
            return;
        };
        listen.active_since = Some(now);
        let elapsed = now.saturating_duration_since(started);
        if self.foreground {
            listen.foreground += elapsed;
        } else {
            listen.background += elapsed;
        }
    }

    /// Writes what has been heard so far. A terminal checkpoint closes the
    /// listen without saying how it ended, as when the app goes away.
    pub fn checkpoint(
        &mut self,
        now: Instant,
        terminal: bool,
        position: Option<Duration>,
    ) -> Option<Value> {
        self.flush(now, terminal, None, position)
    }

    /// Ends the current listen. `exit` is how it ended (`complete`, `next`,
    /// `previous`, `jump`, `replace`, `stop`); `position` is where the playhead
    /// stood when it did.
    pub fn finish(
        &mut self,
        now: Instant,
        exit: Option<&'static str>,
        position: Option<Duration>,
    ) -> Option<Value> {
        self.flush(now, true, exit, position)
    }

    fn flush(
        &mut self,
        now: Instant,
        terminal: bool,
        exit: Option<&'static str>,
        position: Option<Duration>,
    ) -> Option<Value> {
        self.accrue(now);
        let listen = self.current.as_mut()?;
        listen.active_since = None;
        let foreground = std::mem::take(&mut listen.foreground).as_secs_f64();
        let background = std::mem::take(&mut listen.background).as_secs_f64();
        let record = stats_record(&json!({
            "filename": listen.filename,
            "totalLength": listen.duration.as_secs_f64(),
            "foreground": foreground,
            "background": background,
        }))
        .ok()?;
        let event = (record["emit"].as_bool() == Some(true)).then(|| {
            let mut fields = Map::from_iter([
                ("uid".into(), json!(listen.id)),
                ("song_filename".into(), json!(listen.filename)),
                ("duration_played".into(), record["durationPlayed"].clone()),
                ("foreground_duration".into(), json!(foreground)),
                ("background_duration".into(), json!(background)),
                ("total_length".into(), record["totalLength"].clone()),
                ("source".into(), json!(listen.source)),
                ("entry".into(), json!(listen.entry)),
                ("start_position".into(), json!(listen.start_position)),
                ("seek_count".into(), json!(listen.seek_count)),
                ("seek_forward".into(), json!(listen.seek_forward)),
                ("seek_back".into(), json!(listen.seek_back)),
                ("pause_count".into(), json!(listen.pause_count)),
                ("tz_offset".into(), json!(local_offset_minutes())),
            ]);
            if !listen.duration.is_zero() {
                fields.insert("track_length".into(), json!(listen.duration.as_secs_f64()));
            }
            if let Some(origin) = listen.origin {
                fields.insert("origin".into(), json!(origin));
            }
            if let Some(exit) = exit {
                fields.insert("exit".into(), json!(exit));
            }
            let end = position.map(|position| position.as_secs_f64()).or_else(|| {
                (exit == Some("complete") && !listen.duration.is_zero())
                    .then_some(listen.duration.as_secs_f64())
            });
            if let Some(end) = end {
                fields.insert("end_position".into(), json!(end));
            }
            listen.seek_count = 0;
            listen.seek_forward = 0.0;
            listen.seek_back = 0.0;
            listen.pause_count = 0;
            let timestamp = SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap_or_default()
                .as_secs_f64();
            Value::Object(stamp_event(
                fields,
                self.platform,
                &self.id,
                &self.device_id,
                timestamp,
            ))
        });
        if terminal {
            self.current = None;
        }
        event
    }
}
