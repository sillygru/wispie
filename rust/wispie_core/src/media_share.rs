use std::fs::{self, File};
use std::path::{Path, PathBuf};

use mp3lame_encoder::{
    max_required_buffer_size, Bitrate, Builder, Encoder, FlushGap, InterleavedPcm, MonoPcm, Quality,
};
use serde::Deserialize;
use serde_json::{json, Value};
use symphonia::core::audio::{Channels, Position};
use symphonia::core::codecs::audio::well_known::CODEC_ID_ALAC;
use symphonia::core::errors::Error as SymphoniaError;
use symphonia::core::formats::TrackType;

use crate::emitter::{Emit, Emitter};
use crate::{formats, media};

const LARGE_FILE_BYTES: u64 = 25 * 1024 * 1024;
const HIGH_BITRATE_KBPS: u64 = 256;
const SHARE_BUFFER_BYTES: u64 = 128 * 1024 * 1024;

#[derive(Deserialize)]
#[serde(rename_all = "snake_case")]
enum ShareMode {
    Ask,
    Original,
    Mp3,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Track {
    path: PathBuf,
    duration_ms: Option<u64>,
}

#[derive(Deserialize)]
#[serde(tag = "op", rename_all = "snake_case")]
enum Request {
    Plan {
        mode: ShareMode,
        tracks: Vec<Track>,
    },
    Convert {
        path: PathBuf,
        #[serde(default, rename = "encodedBytes")]
        encoded_bytes: u64,
    },
}

pub(crate) fn run(payload: Value, emitter: &Emitter) -> Result<(), String> {
    let request = serde_json::from_value(payload).map_err(|error| error.to_string())?;
    match request {
        Request::Plan { mode, tracks } => {
            let files = tracks
                .iter()
                .map(|track| plan(track, &mode))
                .collect::<Result<Vec<_>, _>>()?;
            emitter.emit(Emit::Json(json!({ "files": files })));
        }
        Request::Convert {
            path,
            encoded_bytes,
        } => {
            emitter.emit(Emit::Bytes(encode_mp3(&path, encoded_bytes, emitter)?));
        }
    }
    Ok(())
}

fn plan(track: &Track, mode: &ShareMode) -> Result<Value, String> {
    let size = source_size(fs::metadata(&track.path))?;
    let convert = match mode {
        _ if !formats::is_supported_path(&track.path) || formats::is_video_path(&track.path) => {
            false
        }
        ShareMode::Original => false,
        ShareMode::Mp3 if formats::extension(&track.path).as_deref() != Some(".mp3") => true,
        ShareMode::Ask | ShareMode::Mp3 => {
            size >= LARGE_FILE_BYTES
                || track.duration_ms.is_some_and(|duration| {
                    duration > 0 && size.saturating_mul(8) / duration >= HIGH_BITRATE_KBPS
                })
                || is_lossless(&track.path)
        }
    };
    Ok(json!({ "size": size, "convert": convert }))
}

fn is_lossless(path: &Path) -> bool {
    match formats::extension(path).as_deref() {
        Some(".flac" | ".wav") => true,
        Some(".m4a" | ".m4b") => File::open(path)
            .ok()
            .and_then(|file| media::probe_audio(path, file).ok())
            .is_some_and(|format| {
                format
                    .default_track(TrackType::Audio)
                    .and_then(|track| track.codec_params.as_ref())
                    .and_then(|params| params.audio())
                    .is_some_and(|audio| audio.codec == CODEC_ID_ALAC)
            }),
        _ => false,
    }
}

fn source_size(metadata: std::io::Result<fs::Metadata>) -> Result<u64, String> {
    let metadata = metadata.map_err(|error| format!("read share source: {error}"))?;
    if !metadata.is_file() {
        return Err("share source is not a file".into());
    }
    Ok(metadata.len())
}

fn encode_mp3(path: &Path, encoded_bytes: u64, emitter: &Emitter) -> Result<Vec<u8>, String> {
    let input = File::open(path).map_err(|error| format!("open share source: {error}"))?;
    let original_size = source_size(input.metadata())?;
    let byte_budget = SHARE_BUFFER_BYTES.saturating_sub(encoded_bytes);
    let mut format = media::probe_audio(path, input)?;
    let (track_id, mut decoder) = media::audio_decoder(format.as_ref())?;

    let mut encoder = None;
    let mut pcm = Vec::<i16>::new();
    let mut output = Vec::new();
    let mut read = 0u64;
    let mut reported = 0u64;

    loop {
        let packet = match format.next_packet() {
            Ok(Some(packet)) => packet,
            Ok(None) | Err(SymphoniaError::IoError(_)) | Err(SymphoniaError::ResetRequired) => {
                break
            }
            Err(error) => return Err(format!("read audio packet: {error}")),
        };
        read += packet.data.len() as u64;
        let percent = read.saturating_mul(100) / original_size.max(1);
        if percent > reported {
            reported = percent;
            emitter.emit(Emit::Progress {
                done: percent.min(100),
                total: 100,
            });
        }
        if packet.track_id != track_id {
            continue;
        }
        let audio = decoder.decode(&packet).map_err(|error| error.to_string())?;
        if audio.samples_interleaved() == 0 {
            continue;
        }

        let spec = audio.spec();
        let layout = spec.channels();
        if encoder.is_none() {
            encoder = Some(ShareEncoder::new(spec.rate(), layout)?);
        }
        let encoder = encoder.as_mut().expect("encoder initialized");
        if encoder.rate != spec.rate() || &encoder.layout != layout {
            return Err("audio format changed during MP3 conversion".into());
        }

        pcm.resize(audio.samples_interleaved(), 0);
        audio.copy_to_slice_interleaved::<i16, _>(&mut pcm[..]);
        if let Some(mix) = &encoder.downmix {
            mix.apply(&mut pcm);
        }

        let frames = pcm.len() / usize::from(encoder.channels);
        output.reserve(max_required_buffer_size(frames));
        let result = if encoder.channels == 1 {
            encoder.inner.encode_to_vec(MonoPcm(&pcm), &mut output)
        } else {
            encoder
                .inner
                .encode_to_vec(InterleavedPcm(&pcm), &mut output)
        };
        result.map_err(|error| error.to_string())?;
        if !is_smaller(output.len(), original_size, byte_budget)? {
            return Ok(Vec::new());
        }
    }

    let mut encoder = encoder.ok_or_else(|| "share source has no audio samples".to_string())?;
    output.reserve(max_required_buffer_size(0));
    encoder
        .inner
        .flush_to_vec::<FlushGap>(&mut output)
        .map_err(|error| error.to_string())?;
    if !is_smaller(output.len(), original_size, byte_budget)? {
        return Ok(Vec::new());
    }

    // LAME reserves a frame for the seek and gapless metadata when encoding.
    let mut tag = Vec::with_capacity(encoder.inner.lame_tag_size());
    if encoder.inner.lame_tag_encode_to_vec(&mut tag).is_some() {
        let start = encoder.inner.id3v2_tag_size();
        let frame = output
            .get_mut(start..start + tag.len())
            .ok_or_else(|| "missing MP3 seek frame".to_string())?;
        frame.copy_from_slice(&tag);
    }
    Ok(output)
}

fn is_smaller(length: usize, original_size: u64, byte_budget: u64) -> Result<bool, String> {
    let length = length as u64;
    if length >= original_size {
        return Ok(false);
    }
    if length > byte_budget {
        return Err("MP3 share exceeded its in-memory output budget".into());
    }
    Ok(true)
}

struct ShareEncoder {
    inner: Encoder,
    rate: u32,
    layout: Channels,
    channels: u8,
    downmix: Option<StereoMix>,
}

impl ShareEncoder {
    fn new(rate: u32, layout: &Channels) -> Result<Self, String> {
        let (channels, downmix) = match layout.count() {
            1 => (1, None),
            2 => (2, None),
            3.. => (2, Some(StereoMix::new(layout)?)),
            _ => return Err("audio stream has no channels".into()),
        };
        let bitrate = if channels == 1 {
            Bitrate::Kbps96
        } else {
            Bitrate::Kbps160
        };
        let inner = Builder::new()
            .ok_or_else(|| "create MP3 encoder".to_string())?
            .with_num_channels(channels)
            .and_then(|builder| builder.with_sample_rate(rate))
            .and_then(|builder| builder.with_brate(bitrate))
            .and_then(|builder| builder.with_quality(Quality::Good))
            .and_then(|builder| builder.with_to_write_vbr_tag(true))
            .and_then(Builder::build)
            .map_err(|error| error.to_string())?;
        Ok(Self {
            inner,
            rate,
            layout: layout.clone(),
            channels,
            downmix,
        })
    }
}

struct StereoMix(Vec<(f32, f32)>);

impl StereoMix {
    fn new(layout: &Channels) -> Result<Self, String> {
        let Channels::Positioned(positions) = layout else {
            return Err("cannot downmix unpositioned surround channels".into());
        };
        use Position as P;
        let left = P::REAR_LEFT
            | P::SIDE_LEFT
            | P::FRONT_LEFT_CENTER
            | P::TOP_FRONT_LEFT
            | P::TOP_REAR_LEFT
            | P::TOP_SIDE_LEFT
            | P::BOTTOM_FRONT_LEFT
            | P::FRONT_LEFT_WIDE;
        let right = P::REAR_RIGHT
            | P::SIDE_RIGHT
            | P::FRONT_RIGHT_CENTER
            | P::TOP_FRONT_RIGHT
            | P::TOP_REAR_RIGHT
            | P::TOP_SIDE_RIGHT
            | P::BOTTOM_FRONT_RIGHT
            | P::FRONT_RIGHT_WIDE;
        let shared = std::f32::consts::FRAC_1_SQRT_2;
        let mut weights = positions
            .iter()
            .map(|position| match position {
                P::FRONT_LEFT => (1.0, 0.0),
                P::FRONT_RIGHT => (0.0, 1.0),
                P::LFE1 | P::LFE2 => (0.0, 0.0),
                p if left.contains(p) => (shared, 0.0),
                p if right.contains(p) => (0.0, shared),
                _ => (shared, shared),
            })
            .collect::<Vec<_>>();
        let total_left: f32 = weights.iter().map(|(left, _)| left).sum();
        let total_right: f32 = weights.iter().map(|(_, right)| right).sum();
        let headroom = total_left.max(total_right).max(1.0);
        for (left, right) in &mut weights {
            *left /= headroom;
            *right /= headroom;
        }
        Ok(Self(weights))
    }

    fn apply(&self, pcm: &mut Vec<i16>) {
        let frames = pcm.len() / self.0.len();
        for frame in 0..frames {
            let start = frame * self.0.len();
            let (left, right) = pcm[start..start + self.0.len()].iter().zip(&self.0).fold(
                (0.0, 0.0),
                |(left, right), (&sample, &(l, r))| {
                    (left + l * f32::from(sample), right + r * f32::from(sample))
                },
            );
            pcm[2 * frame] = left.round() as i16;
            pcm[2 * frame + 1] = right.round() as i16;
        }
        pcm.truncate(frames * 2);
    }
}
