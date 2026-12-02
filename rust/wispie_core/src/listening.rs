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

struct Listen {
    id: String,
    filename: String,
    source: &'static str,
    duration: Duration,
    active_since: Option<Instant>,
    foreground: Duration,
    background: Duration,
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
        source: &'static str,
        now: Instant,
    ) -> Result<(), String> {
        self.current = Some(Listen {
            id: uuid_v4()?,
            filename: filename.to_owned(),
            source,
            duration: duration.unwrap_or_default(),
            active_since: Some(now),
            foreground: Duration::ZERO,
            background: Duration::ZERO,
        });
        Ok(())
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

    pub fn checkpoint(&mut self, now: Instant, terminal: bool) -> Option<Value> {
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
            let fields = Map::from_iter([
                ("uid".into(), json!(listen.id)),
                ("song_filename".into(), json!(listen.filename)),
                ("duration_played".into(), record["durationPlayed"].clone()),
                ("foreground_duration".into(), json!(foreground)),
                ("background_duration".into(), json!(background)),
                ("total_length".into(), record["totalLength"].clone()),
                ("source".into(), json!(listen.source)),
            ]);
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
