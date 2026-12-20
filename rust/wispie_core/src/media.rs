//! In-process audio decode for waveform and beat analysis.
//!
//! FFmpeg used to produce the PCM: a subprocess on desktop, an FFmpegKit
//! session on mobile. iOS allows neither, so the decode runs in this process
//! instead, over the containers the library indexes.

use std::fs::File;
use std::path::Path;
use std::time::{Duration, Instant};

use serde_json::{json, Value};
use symphonia::core::codecs::audio::{AudioDecoder, AudioDecoderOptions};
use symphonia::core::codecs::registry::CodecRegistry;
use symphonia::core::common::Tier;
use symphonia::core::errors::Error as SymphoniaError;
use symphonia::core::formats::probe::Hint;
use symphonia::core::formats::{FormatOptions, FormatReader, TrackType};
use symphonia::core::io::MediaSourceStream;
use symphonia::core::meta::MetadataOptions;
use symphonia_opus::OpusDecoder;

use crate::beat;
use crate::emitter::{Emit, Emitter};
use crate::waveform;

const WAVEFORM_SAMPLE_RATE: u32 = 4_000;

fn media_path(payload: &Value) -> Result<&str, String> {
    payload
        .get("path")
        .and_then(Value::as_str)
        .ok_or_else(|| "media decode needs a path".to_string())
}

pub fn run(payload: &Value, emitter: &Emitter) -> Result<(), String> {
    let path = media_path(payload)?;
    let sample_rate = payload
        .get("sampleRate")
        .and_then(|value| value.as_u64())
        .and_then(|value| u32::try_from(value).ok())
        .filter(|rate| (1_000..=192_000).contains(rate))
        .ok_or_else(|| "media decode needs a valid sample rate".to_string())?;

    let peak_targets = payload.get("peaks").and_then(|value| {
        Some((
            value.get("samples")?.as_u64()? as usize,
            value.get("expectedBytes")?.as_u64()? as usize,
        ))
    });

    let pcm = decode_to_mono(path, sample_rate, peak_targets, emitter)?;
    emitter.emit(Emit::Bytes(to_bytes(&pcm)));
    Ok(())
}

pub fn run_waveform(payload: &Value, emitter: &Emitter) -> Result<(), String> {
    let path = media_path(payload)?;
    let targets = payload
        .get("targetSamples")
        .and_then(Value::as_u64)
        .and_then(|value| usize::try_from(value).ok())
        .filter(|targets| (1..=8192).contains(targets))
        .ok_or_else(|| "waveform needs a valid bar count".to_string())?;
    let expected_bytes = payload
        .get("durationMs")
        .and_then(Value::as_u64)
        .unwrap_or(0)
        .saturating_mul(u64::from(WAVEFORM_SAMPLE_RATE) * 2)
        / 1_000;
    let progress = usize::try_from(expected_bytes)
        .ok()
        .filter(|bytes| *bytes > 0)
        .map(|bytes| (targets, bytes));
    let pcm = decode_to_mono(path, WAVEFORM_SAMPLE_RATE, progress, emitter)?;
    emitter.emit(Emit::Json(json!({
        "bars": waveform::peaks(&pcm, targets, 0),
        "complete": true,
    })));
    Ok(())
}

pub(crate) fn probe_audio(path: &Path, file: File) -> Result<Box<dyn FormatReader>, String> {
    let stream = MediaSourceStream::new(Box::new(file), Default::default());
    let mut hint = Hint::new();
    if let Some(extension) = path.extension().and_then(|value| value.to_str()) {
        hint.with_extension(&extension.to_ascii_lowercase());
    }
    symphonia::default::get_probe()
        .probe(
            &hint,
            stream,
            FormatOptions::default(),
            MetadataOptions::default(),
        )
        .map_err(|error| format!("probe media: {error}"))
}

pub(crate) fn audio_decoder(
    format: &dyn FormatReader,
) -> Result<(u32, Box<dyn AudioDecoder>), String> {
    let track = format
        .default_track(TrackType::Audio)
        .ok_or_else(|| "no audio track".to_string())?;
    let params = track
        .codec_params
        .as_ref()
        .and_then(|params| params.audio())
        .ok_or_else(|| "track carries no audio codec parameters".to_string())?;

    let mut codecs = CodecRegistry::new();
    symphonia::default::register_enabled_codecs(&mut codecs);
    codecs.register_audio_decoder_at_tier::<OpusDecoder>(Tier::Fallback);
    let decoder = codecs
        .make_audio_decoder(params, &AudioDecoderOptions::default())
        .map_err(|error| format!("unsupported codec: {error}"))?;
    Ok((track.id, decoder))
}

/// Decodes `path` to mono s16 samples at `dst_rate`.
///
/// Downsampling averages each output window rather than dropping samples: a
/// 48 kHz kick drum point-sampled to 4 kHz aliases into noise the waveform then
/// draws as detail that is not there.
fn decode_to_mono(
    path: &str,
    dst_rate: u32,
    peak_targets: Option<(usize, usize)>,
    emitter: &Emitter,
) -> Result<Vec<i16>, String> {
    let mut resampler = Resampler::new(dst_rate);
    let mut samples: Vec<i16> = Vec::new();
    let mut last_emit = 0usize;
    // One event per ~3% of the track: a coarser step made a whole song decode
    // before the first bars appeared.
    let step = peak_targets.map_or(usize::MAX, |(_, expected)| (expected / 32).max(16_000));

    decode_packets(path, false, |interleaved, channels, rate| {
        resampler.set_source_rate(rate);
        for frame in interleaved.chunks(channels) {
            resampler.push(mono(frame), &mut samples);
        }
        if let Some((targets, expected)) = peak_targets {
            if samples.len() * 2 - last_emit >= step {
                last_emit = samples.len() * 2;
                emitter.emit(Emit::Json(json!({
                    "bytes": last_emit,
                    "bars": waveform::peaks(&samples, targets, expected),
                })));
            }
        }
    })?;

    resampler.flush(&mut samples);
    if samples.is_empty() {
        return Err("media decode produced no audio".to_string());
    }
    Ok(samples)
}

fn mono(frame: &[i16]) -> f32 {
    let sum: i32 = frame.iter().map(|sample| i32::from(*sample)).sum();
    sum as f32 / frame.len().max(1) as f32 / 32768.0
}

/// Feeds every decoded packet of `path` to `on_packet` as interleaved s16,
/// with its channel count and sample rate.
///
/// A `growing` file is still being downloaded: its tail is a cut-off packet, so
/// any read or decode failure there ends the audio instead of failing it.
fn decode_packets(
    path: &str,
    growing: bool,
    mut on_packet: impl FnMut(&[i16], usize, u32),
) -> Result<(), String> {
    let file = File::open(path).map_err(|error| format!("open media: {error}"))?;
    let mut format = probe_audio(Path::new(path), file)?;
    let (track_id, mut decoder) = audio_decoder(format.as_ref())?;
    let mut interleaved: Vec<i16> = Vec::new();

    loop {
        let packet = match format.next_packet() {
            Ok(Some(packet)) => packet,
            Ok(None) | Err(SymphoniaError::IoError(_)) | Err(SymphoniaError::ResetRequired) => {
                break
            }
            Err(_) if growing => break,
            Err(error) => return Err(format!("read media: {error}")),
        };
        if packet.track_id != track_id {
            continue;
        }

        let decoded = match decoder.decode(&packet) {
            Ok(decoded) => decoded,
            // One corrupt packet must not discard every beat after it.
            Err(SymphoniaError::DecodeError(_)) => continue,
            Err(SymphoniaError::IoError(_)) => break,
            Err(_) if growing => break,
            Err(error) => return Err(format!("decode media: {error}")),
        };

        let channels = decoded.spec().channels().count().max(1);
        interleaved.clear();
        interleaved.resize(decoded.samples_interleaved(), 0);
        decoded.copy_to_slice_interleaved::<i16, _>(&mut interleaved[..]);
        on_packet(&interleaved, channels, decoded.spec().rate());
    }
    Ok(())
}

/// Decoded audio between progressive waveform events, and the shortest wall
/// time between them.
const WAVE_STEP_SAMPLES: usize = WAVEFORM_SAMPLE_RATE as usize * 2;
const WAVE_EMIT_INTERVAL: Duration = Duration::from_millis(90);
/// The first partial beat map waits for this much audio; later ones for the
/// decoded length to grow by half, so the total analysis stays linear.
const BEAT_FIRST_SECONDS: usize = 4;
const BEAT_EMIT_INTERVAL: Duration = Duration::from_millis(180);

/// One decode for both the seek-bar waveform and the beat map, sending each as
/// it becomes known.
///
/// Waveform events place bars by `durationMs`, so the first seconds of audio
/// paint the first bars at once. Beat events re-analyse the decoded prefix as
/// it grows, so the visualiser locks on within the first seconds of a track
/// instead of after the whole file. `partial` marks a file still being
/// downloaded: its final events are flagged incomplete and are not cached.
pub fn run_analyze(payload: &Value, emitter: &Emitter) -> Result<(), String> {
    let path = media_path(payload)?;
    let bars = payload
        .get("waveformBars")
        .and_then(Value::as_u64)
        .and_then(|value| usize::try_from(value).ok())
        .filter(|targets| (1..=8192).contains(targets));
    let beats = payload
        .get("beats")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let growing = payload
        .get("partial")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    if bars.is_none() && !beats {
        return Err("media analyze needs an output".to_string());
    }
    let expected_wave = usize::try_from(
        payload
            .get("durationMs")
            .and_then(Value::as_u64)
            .unwrap_or(0)
            .saturating_mul(u64::from(WAVEFORM_SAMPLE_RATE))
            / 1_000,
    )
    .unwrap_or(0);

    let mut wave_resampler = Resampler::new(WAVEFORM_SAMPLE_RATE);
    let mut wave: Vec<i16> = Vec::new();
    let mut beat_resampler = Resampler::new(beat::SAMPLE_RATE as u32);
    let mut beat_pcm: Vec<i16> = Vec::new();
    let mut wave_sent = 0usize;
    let mut wave_at: Option<Instant> = None;
    let mut beat_next = BEAT_FIRST_SECONDS * beat::SAMPLE_RATE;
    let mut beat_at: Option<Instant> = None;

    decode_packets(path, growing, |interleaved, channels, rate| {
        wave_resampler.set_source_rate(rate);
        beat_resampler.set_source_rate(rate);
        for frame in interleaved.chunks(channels) {
            let sample = mono(frame);
            if bars.is_some() {
                wave_resampler.push(sample, &mut wave);
            }
            if beats {
                beat_resampler.push(sample, &mut beat_pcm);
            }
        }

        if let Some(targets) = bars {
            if expected_wave > 0
                && wave.len() >= wave_sent + WAVE_STEP_SAMPLES
                && wave_at.is_none_or(|at| at.elapsed() >= WAVE_EMIT_INTERVAL)
            {
                wave_sent = wave.len();
                wave_at = Some(Instant::now());
                emitter.emit(Emit::Json(json!({
                    "kind": "waveform",
                    "bars": waveform::partial_peaks(&wave, targets, expected_wave),
                    "complete": false,
                })));
            }
        }
        if beats
            && beat_pcm.len() >= beat_next
            && beat_at.is_none_or(|at| at.elapsed() >= BEAT_EMIT_INTERVAL)
        {
            beat_next = beat_pcm.len() + beat_pcm.len() / 2;
            beat_at = Some(Instant::now());
            emitter.emit(Emit::Json(json!({
                "kind": "beats",
                "map": beat::analyze(&to_unit(&beat_pcm)),
                "complete": false,
            })));
        }
    })?;

    wave_resampler.flush(&mut wave);
    beat_resampler.flush(&mut beat_pcm);
    if wave.is_empty() && beat_pcm.is_empty() {
        return Err("media decode produced no audio".to_string());
    }

    if let Some(targets) = bars {
        let final_bars = if !growing {
            Some(waveform::peaks(&wave, targets, 0))
        } else if expected_wave > 0 {
            Some(waveform::partial_peaks(&wave, targets, expected_wave))
        } else {
            None
        };
        if let Some(final_bars) = final_bars {
            emitter.emit(Emit::Json(json!({
                "kind": "waveform",
                "bars": final_bars,
                "complete": !growing,
            })));
        }
    }
    if beats && !beat_pcm.is_empty() {
        emitter.emit(Emit::Json(json!({
            "kind": "beats",
            "map": beat::analyze(&to_unit(&beat_pcm)),
            "complete": !growing,
        })));
    }
    Ok(())
}

fn to_unit(samples: &[i16]) -> Vec<f32> {
    samples
        .iter()
        .map(|sample| f32::from(*sample) / 32768.0)
        .collect()
}

fn to_bytes(samples: &[i16]) -> Vec<u8> {
    let mut bytes = Vec::with_capacity(samples.len() * 2);
    for sample in samples {
        bytes.extend_from_slice(&sample.to_le_bytes());
    }
    bytes
}

/// Mono, resampled to the analyser's rate and fed one frame at a time so a
/// four minute track never sits in a second buffer.
///
/// Downsampling first averages whole groups of source frames, then interpolates
/// the remainder. The averaging is what keeps content above the output's
/// Nyquist out of the band the visuals read: point sampling a 48 kHz kick into
/// 22 kHz folds the cymbals down onto the hats.
struct Resampler {
    dst_rate: u32,
    source_rate: u32,
    pre: u32,
    pre_acc: f64,
    pre_count: u32,
    step: f64,
    index: u64,
    previous: f32,
    next_output: f64,
    window_start: f64,
    acc: f64,
    count: u32,
    anti_alias: Option<LowPass>,
}

impl Resampler {
    fn new(dst_rate: u32) -> Self {
        Self {
            dst_rate,
            source_rate: 0,
            pre: 1,
            pre_acc: 0.0,
            pre_count: 0,
            step: 1.0,
            index: 0,
            previous: 0.0,
            next_output: 0.0,
            window_start: 0.0,
            acc: 0.0,
            count: 0,
            anti_alias: None,
        }
    }

    fn set_source_rate(&mut self, src_rate: u32) {
        let src_rate = if src_rate == 0 {
            self.dst_rate
        } else {
            src_rate
        };
        let ratio = f64::from(src_rate) / f64::from(self.dst_rate);
        let pre = if ratio >= 2.0 {
            ratio.floor().max(1.0) as u32
        } else {
            1
        };
        // Called for every packet: only a change of rate may reset the state,
        // or each packet boundary would restart the filter and the phase.
        if src_rate == self.source_rate {
            return;
        }
        self.source_rate = src_rate;
        self.pre = pre;
        self.step = ratio / f64::from(pre);
        // A box window this narrow barely attenuates what folds back, so a
        // steep filter runs first. A wide window (the 4 kHz bar decode) already
        // averages a dozen frames and needs no help.
        self.anti_alias = if (1.1..4.0).contains(&ratio) {
            Some(LowPass::new(
                0.45 * f64::from(self.dst_rate) / f64::from(src_rate),
            ))
        } else {
            None
        };
        self.pre_acc = 0.0;
        self.pre_count = 0;
        self.index = 0;
        self.next_output = 0.0;
        self.window_start = 0.0;
        self.acc = 0.0;
        self.count = 0;
    }

    fn push(&mut self, sample: f32, out: &mut Vec<i16>) {
        let sample = match self.anti_alias.as_mut() {
            Some(filter) => filter.apply(sample),
            None => sample,
        };
        if self.pre > 1 {
            self.pre_acc += f64::from(sample);
            self.pre_count += 1;
            if self.pre_count < self.pre {
                return;
            }
            let averaged = (self.pre_acc / f64::from(self.pre)) as f32;
            self.pre_acc = 0.0;
            self.pre_count = 0;
            self.emit(averaged, out);
        } else {
            self.emit(sample, out);
        }
    }

    fn emit(&mut self, sample: f32, out: &mut Vec<i16>) {
        if self.step < 1.5 {
            self.emit_interpolated(sample, out);
        } else {
            self.emit_averaged(sample, out);
        }
        self.previous = sample;
        self.index += 1;
    }

    fn emit_interpolated(&mut self, sample: f32, out: &mut Vec<i16>) {
        let position = self.index as f64;
        // Only times already covered by [previous, sample] may be emitted;
        // sampling past the newest frame would clamp and staircase the output.
        while self.next_output <= position {
            let fraction = (self.next_output - position + 1.0).clamp(0.0, 1.0) as f32;
            out.push(to_sample(
                self.previous + (sample - self.previous) * fraction,
            ));
            self.next_output += self.step;
        }
    }

    fn emit_averaged(&mut self, sample: f32, out: &mut Vec<i16>) {
        let center = self.index as f64 + 0.5;
        while center >= self.window_start + self.step {
            out.push(self.take_window());
        }
        self.acc += f64::from(sample);
        self.count += 1;
    }

    fn take_window(&mut self) -> i16 {
        let value = if self.count == 0 {
            0.0
        } else {
            self.acc / f64::from(self.count)
        };
        self.window_start += self.step;
        self.acc = 0.0;
        self.count = 0;
        to_sample(value as f32)
    }

    fn flush(&mut self, out: &mut Vec<i16>) {
        if self.step > 1.0 && self.count > 0 {
            out.push(self.take_window());
        }
    }
}

/// Blackman-windowed sinc low-pass, run at the source rate before decimation.
struct LowPass {
    taps: Vec<f32>,
    history: [f32; 128],
    cursor: usize,
}

impl LowPass {
    fn new(cutoff: f64) -> Self {
        let count = 63usize;
        let middle = (count - 1) as f64 / 2.0;
        let mut taps = Vec::with_capacity(count);
        let mut sum = 0.0f64;
        for index in 0..count {
            let offset = index as f64 - middle;
            let angle = std::f64::consts::PI * 2.0 * cutoff * offset;
            let sinc = if angle.abs() < 1.0e-9 {
                1.0
            } else {
                angle.sin() / angle
            };
            let phase = 2.0 * std::f64::consts::PI * index as f64 / (count - 1) as f64;
            let window = 0.42 - 0.5 * phase.cos() + 0.08 * (2.0 * phase).cos();
            let value = 2.0 * cutoff * sinc * window;
            taps.push(value as f32);
            sum += value;
        }
        if sum.abs() > 1.0e-9 {
            for tap in &mut taps {
                *tap = (*tap as f64 / sum) as f32;
            }
        }
        Self {
            taps,
            history: [0.0; 128],
            cursor: 0,
        }
    }

    fn apply(&mut self, sample: f32) -> f32 {
        self.history[self.cursor] = sample;
        self.cursor = (self.cursor + 1) & 127;
        let start = (self.cursor + 128 - self.taps.len()) & 127;
        let mut sum = 0.0f32;
        for (index, tap) in self.taps.iter().enumerate() {
            sum += tap * self.history[(start + index) & 127];
        }
        sum
    }
}

fn to_sample(value: f32) -> i16 {
    (f64::from(value.clamp(-1.0, 1.0)) * 32767.0)
        .round()
        .clamp(-32768.0, 32767.0) as i16
}
