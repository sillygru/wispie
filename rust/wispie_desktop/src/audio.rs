use std::{fs::File, time::Duration};

use rodio::{Decoder, DeviceSinkBuilder, MixerDeviceSink, Player, Source};
use wispie_core::LibraryTrack;

use crate::library::local_path;

pub struct Audio {
    output: Option<MixerDeviceSink>,
    pub player: Option<Player>,
    pub duration: Option<Duration>,
    pub volume: f32,
}

impl Default for Audio {
    fn default() -> Self {
        Self {
            output: None,
            player: None,
            duration: None,
            volume: 0.8,
        }
    }
}

impl Audio {
    pub fn play(&mut self, track: &LibraryTrack, position: Duration) -> Result<bool, String> {
        let path = local_path(&track.path).ok_or_else(|| track.path.clone())?;
        let file = File::open(&path).map_err(|error| format!("{}: {error}", path.display()))?;
        let source = Decoder::try_from(file).map_err(|error| error.to_string())?;
        let duration = source.total_duration().or_else(|| {
            let ms = track.duration_ms.filter(|ms| *ms > 0)?;
            Some(Duration::from_millis(ms as u64))
        });
        if self.output.is_none() {
            self.output = Some(DeviceSinkBuilder::open_default_sink().map_err(|e| e.to_string())?);
        }
        let output = self.output.as_ref().expect("audio output opened");
        let player = Player::connect_new(output.mixer());
        player.set_volume(self.volume);
        let position = duration.map_or(position, |duration| position.min(duration));
        player.pause();
        player.append(source);
        let seek_failed = !position.is_zero() && player.try_seek(position).is_err();
        self.player = Some(player);
        self.duration = duration;
        self.player.as_ref().expect("player connected").play();
        Ok(seek_failed)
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
