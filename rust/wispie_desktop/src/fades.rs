//! Volume envelopes applied to the samples themselves.
//!
//! The gain is worked out on the audio thread from the playhead, so fades need no timers,
//! never step audibly, and stay right through seeks, pauses and a busy window.

use std::{
    sync::{
        Arc,
        atomic::{AtomicBool, AtomicU32, Ordering::Relaxed},
    },
    time::Duration,
};

use rodio::{ChannelCount, Sample, SampleRate, Source, source::SeekError};

/// Frames between gain updates; the gain runs in a straight line in between.
const BLOCK: usize = 64;
/// Shorter tracks play to the end at full volume, as in the Flutter app.
const SHORTEST_FADED_OUT: f64 = 30.0;

/// Fade lengths shared with the playing track, so a changed setting applies at once.
#[derive(Default)]
pub struct Fades {
    track_in_ms: AtomicU32,
    track_out_ms: AtomicU32,
    /// Whether the transport wants sound; the gate glides to it over `gate_ms`.
    open: AtomicBool,
    gate_ms: AtomicU32,
}

impl Fades {
    pub fn set_track(&self, fade_in: Duration, fade_out: Duration) {
        self.track_in_ms.store(millis(fade_in), Relaxed);
        self.track_out_ms.store(millis(fade_out), Relaxed);
    }

    /// Glides to full volume or silence over `length`.
    pub fn set_open(&self, open: bool, length: Duration) {
        self.gate_ms.store(millis(length), Relaxed);
        self.open.store(open, Relaxed);
    }
}

fn millis(length: Duration) -> u32 {
    length.as_millis().min(u128::from(u32::MAX)) as u32
}

fn seconds(length: &AtomicU32) -> f64 {
    f64::from(length.load(Relaxed)) / 1000.0
}

pub struct Faded<S> {
    inner: S,
    fades: Arc<Fades>,
    /// Length of the track, when known; without it there is no end to fade towards.
    duration: Option<f64>,
    position: f64,
    /// Seconds played since the track started, which seeks do not move.
    played: f64,
    fades_in: bool,
    /// Linear progress of the transport gate, from closed to open.
    gate: f64,
    gain: Sample,
    step: Sample,
    channels: usize,
    /// Samples left in the current block.
    left: usize,
    /// Channel of the next sample.
    channel: usize,
}

impl<S: Source<Item = Sample>> Faded<S> {
    /// `start` is where playback begins: from the top the track gets its fade in, and part
    /// way through it eases in like a resume.
    pub fn new(inner: S, fades: Arc<Fades>, duration: Option<Duration>, start: Duration) -> Self {
        let resuming = !start.is_zero();
        let mut faded = Self {
            inner,
            fades,
            duration: duration.map(|duration| duration.as_secs_f64()),
            // A later seek to `start` moves this once it succeeds.
            position: 0.0,
            played: 0.0,
            fades_in: !resuming,
            gate: if resuming { 0.0 } else { 1.0 },
            gain: 1.0,
            step: 0.0,
            channels: 1,
            left: 0,
            channel: 0,
        };
        faded.gain = faded.target();
        faded
    }

    fn target(&self) -> Sample {
        // Smoothstep: level at both ends, so a pause neither clicks nor starts abruptly.
        let mut gain = self.gate * self.gate * (3.0 - 2.0 * self.gate);
        let fade_in = seconds(&self.fades.track_in_ms);
        if self.fades_in && self.played < fade_in {
            gain *= (self.played / fade_in).powf(1.5);
        }
        let fade_out = seconds(&self.fades.track_out_ms);
        if let Some(duration) = self.duration
            && duration >= SHORTEST_FADED_OUT
        {
            let remaining = (duration - self.position).max(0.0);
            if remaining < fade_out {
                gain *= (remaining / fade_out).powi(2);
            }
        }
        gain as Sample
    }

    fn next_block(&mut self) {
        self.channels = usize::from(self.inner.channels().get());
        // The rate and channel count may change where a span ends.
        let frames = match self.inner.current_span_len() {
            Some(samples) if samples > 0 => (samples / self.channels).clamp(1, BLOCK),
            _ => BLOCK,
        };
        self.left = frames * self.channels;
        self.channel = 0;
        let length = frames as f64 / f64::from(self.inner.sample_rate().get());
        self.position += length;
        self.played += length;
        let glide = seconds(&self.fades.gate_ms);
        let travel = if glide > 0.0 { length / glide } else { 1.0 };
        self.gate = if self.fades.open.load(Relaxed) {
            (self.gate + travel).min(1.0)
        } else {
            (self.gate - travel).max(0.0)
        };
        self.step = (self.target() - self.gain) / frames as Sample;
    }
}

impl<S: Source<Item = Sample>> Iterator for Faded<S> {
    type Item = Sample;

    #[inline]
    fn next(&mut self) -> Option<Sample> {
        if self.left == 0 {
            // Land exactly on the target, so rounding never leaves the gain just off 1.
            self.gain = self.target();
            self.next_block();
        }
        let sample = self.inner.next()?;
        if self.channel == 0 {
            self.gain += self.step;
        }
        self.channel += 1;
        if self.channel == self.channels {
            self.channel = 0;
        }
        self.left -= 1;
        Some(sample * self.gain)
    }

    fn size_hint(&self) -> (usize, Option<usize>) {
        self.inner.size_hint()
    }
}

impl<S: Source<Item = Sample>> Source for Faded<S> {
    fn current_span_len(&self) -> Option<usize> {
        self.inner.current_span_len()
    }

    fn channels(&self) -> ChannelCount {
        self.inner.channels()
    }

    fn sample_rate(&self) -> SampleRate {
        self.inner.sample_rate()
    }

    fn total_duration(&self) -> Option<Duration> {
        self.inner.total_duration()
    }

    fn try_seek(&mut self, position: Duration) -> Result<(), SeekError> {
        self.inner.try_seek(position)?;
        self.position = position.as_secs_f64();
        self.left = 0;
        Ok(())
    }
}
