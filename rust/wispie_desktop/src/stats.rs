use std::{
    path::{Path, PathBuf},
    sync::mpsc::{self, Receiver, Sender},
    thread::{self, JoinHandle},
    time::{Duration, Instant},
};

use serde_json::Value;
pub use wispie_core::listening::ListenStart;
use wispie_core::listening::{ListeningSession, MAX_PENDING_EVENTS, write_events};

use crate::{labels, library::library_directory, settings::Settings};

pub struct Stats {
    session: ListeningSession,
    sender: Option<Sender<Value>>,
    writer: Option<JoinHandle<()>>,
}

impl Stats {
    pub fn new(settings: &Settings, foreground: bool) -> Result<Self, String> {
        let directory = library_directory()?;
        let session = ListeningSession::new(
            std::env::consts::OS,
            settings.ensure_device_id()?,
            foreground,
        )?;
        let (sender, receiver) = mpsc::channel();
        let writer = thread::Builder::new()
            .name("wispie-listening-history".into())
            .spawn(move || write_pending(directory, receiver))
            .map_err(|error| error.to_string())?;
        Ok(Self {
            session,
            sender: Some(sender),
            writer: Some(writer),
        })
    }

    pub fn start(&mut self, filename: &str, duration: Option<Duration>, start: ListenStart) {
        if let Err(error) = self
            .session
            .start(filename, duration, start, Instant::now())
        {
            eprintln!("{} {error}", labels::STATS_ERROR);
        }
    }

    /// Writes what has been heard; `terminal` closes the listen without an exit.
    pub fn checkpoint(&mut self, now: Instant, terminal: bool, position: Option<Duration>) {
        let event = self.session.checkpoint(now, terminal, position);
        self.send(event);
    }

    /// Closes the listen with how it ended and where the playhead stood.
    pub fn finish(&mut self, now: Instant, exit: Option<&'static str>, position: Option<Duration>) {
        let event = self.session.finish(now, exit, position);
        self.send(event);
    }

    pub fn seek(&mut self, from: Duration, to: Duration) {
        self.session.seek(from, to);
    }

    pub fn rename(&mut self, from: &str, to: &str) {
        self.session.rename(from, to);
    }

    pub fn pause(&mut self) {
        self.session.pause();
    }

    fn send(&self, event: Option<Value>) {
        if let Some(event) = event
            && let Some(sender) = &self.sender
            && let Err(error) = sender.send(event)
        {
            eprintln!("{} {error}", labels::STATS_ERROR);
        }
    }

    pub fn resume(&mut self, now: Instant) {
        self.session.resume(now);
    }

    pub fn set_foreground(&mut self, foreground: bool) {
        self.session.set_foreground(foreground, Instant::now());
    }
}

impl Drop for Stats {
    fn drop(&mut self) {
        self.checkpoint(Instant::now(), true, None);
        self.sender.take();
        if let Some(writer) = self.writer.take() {
            let _ = writer.join();
        }
    }
}

fn write_pending(directory: PathBuf, receiver: Receiver<Value>) {
    let mut pending = Vec::new();
    while let Ok(event) = receiver.recv() {
        pending.push(event);
        pending.extend(receiver.try_iter());
        let excess = pending.len().saturating_sub(MAX_PENDING_EVENTS);
        pending.drain(..excess);
        flush(&directory, &mut pending);
    }
    flush(&directory, &mut pending);
}

fn flush(directory: &Path, pending: &mut Vec<Value>) {
    if pending.is_empty() {
        return;
    }
    match write_events(directory, pending) {
        Ok(()) => pending.clear(),
        Err(error) => eprintln!("{} {error}", labels::STATS_ERROR),
    }
}
