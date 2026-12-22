use std::{fs::File, sync::Arc, time::Duration};

use rodio::{
    Decoder, DeviceSinkBuilder, DeviceTrait, MixerDeviceSink, Player, Source,
    cpal::{self, BufferSize, SupportedBufferSize, traits::HostTrait},
};
use wispie_core::LibraryTrack;

use crate::{
    fades::{Faded, Fades},
    library::local_path,
};

pub struct Audio {
    output: Option<MixerDeviceSink>,
    pub player: Option<Player>,
    pub duration: Option<Duration>,
    pub volume: f32,
    pub fades: Arc<Fades>,
    /// Fading to a pause: still sounding, but already paused as far as the app is concerned.
    pausing: bool,
}

impl Default for Audio {
    fn default() -> Self {
        Self {
            output: None,
            player: None,
            duration: None,
            volume: 0.8,
            fades: Arc::default(),
            pausing: false,
        }
    }
}

impl Audio {
    /// Starts `track`; part way through, it eases in over `resume_fade`.
    pub fn play(
        &mut self,
        track: &LibraryTrack,
        position: Duration,
        resume_fade: Duration,
    ) -> Result<bool, String> {
        let path = local_path(&track.path).ok_or_else(|| track.path.clone())?;
        let file = File::open(&path).map_err(|error| format!("{}: {error}", path.display()))?;
        let source = Decoder::try_from(file).map_err(|error| error.to_string())?;
        let duration = source.total_duration().or_else(|| {
            let ms = track.duration_ms.filter(|ms| *ms > 0)?;
            Some(Duration::from_millis(ms as u64))
        });
        if self.output.is_none() {
            self.output = Some(open_output()?);
        }
        let output = self.output.as_ref().expect("audio output opened");
        let player = Player::connect_new(output.mixer());
        player.set_volume(self.volume);
        let position = duration.map_or(position, |duration| position.min(duration));
        player.pause();
        self.fades.set_open(true, resume_fade);
        player.append(Faded::new(source, self.fades.clone(), duration, position));
        let seek_failed = !position.is_zero() && player.try_seek(position).is_err();
        self.player = Some(player);
        self.pausing = false;
        self.duration = duration;
        self.player.as_ref().expect("player connected").play();
        Ok(seek_failed)
    }

    pub fn playing(&self) -> bool {
        !self.pausing
            && self
                .player
                .as_ref()
                .is_some_and(|player| !player.is_paused())
    }

    /// The track has run out; nothing sounds until another one starts.
    pub fn ended(&self) -> bool {
        self.player.as_ref().is_some_and(Player::empty)
    }

    pub fn resume(&mut self, fade: Duration) {
        self.pausing = false;
        self.fades.set_open(true, fade);
        if let Some(player) = &self.player {
            player.play();
        }
    }

    /// Fades towards a pause. Call `finish_pause` once `fade` has passed.
    pub fn begin_pause(&mut self, fade: Duration) {
        self.pausing = true;
        self.fades.set_open(false, fade);
    }

    /// Stops the now silent track, unless it was resumed meanwhile.
    pub fn finish_pause(&mut self) {
        if std::mem::take(&mut self.pausing)
            && let Some(player) = &self.player
        {
            player.pause();
        }
    }

    pub fn unload(&mut self) {
        self.pausing = false;
        self.player = None;
    }

    pub fn position(&self) -> Duration {
        self.player
            .as_ref()
            .map(Player::get_pos)
            .unwrap_or_default()
    }

    pub fn set_volume(&mut self, value: f32) {
        self.volume = value;
        if let Some(player) = &self.player {
            player.set_volume(value);
        }
    }
}

// rodio asks for ~50 ms of buffer, which Bluetooth outputs (capped at 1024 frames) refuse.
fn open_output() -> Result<MixerDeviceSink, String> {
    let fitted = cpal::default_host()
        .default_output_device()
        .and_then(|device| {
            let config = device.default_output_config().ok()?;
            let target = (config.sample_rate() / 20).next_power_of_two();
            let frames = match *config.buffer_size() {
                SupportedBufferSize::Range { min, max } => target.clamp(min, max),
                SupportedBufferSize::Unknown => target,
            };
            DeviceSinkBuilder::from_device(device)
                .ok()?
                .with_buffer_size(BufferSize::Fixed(frames))
                .open_stream()
                .ok()
        });
    match fitted {
        Some(output) => Ok(output),
        None => DeviceSinkBuilder::open_default_sink().map_err(|error| error.to_string()),
    }
}
