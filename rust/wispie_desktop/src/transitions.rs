//! How playback starts, stops and moves on: fades, gaps, pausing on mute, and the sleep timer.

use std::{
    cell::Cell,
    rc::Rc,
    time::{Duration, Instant},
};

use gpui::{AppContext, Context, Entity, Pixels, Subscription, Task, Timer, Window};
use gpui_component::slider::{SliderEvent, SliderState, SliderValue};

use crate::{
    Desktop, Playback, labels,
    settings::{Repeat, Settings, Transitions},
};

/// How often the transport looks at the player while nothing is about to happen.
pub const TICK: Duration = Duration::from_millis(250);
/// The shortest wait before looking again near the end of a track.
const TICK_AT_END: Duration = Duration::from_millis(16);
const TRACK_STEP: f32 = 0.5;
const PLAY_STEP: f32 = 0.05;

/// One of the lengths on the playback settings page.
#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Length {
    FadeOut,
    FadeIn,
    Gap,
    PlayFade,
    PauseFade,
}

impl Length {
    const ALL: [Self; 5] = [
        Self::FadeOut,
        Self::FadeIn,
        Self::Gap,
        Self::PlayFade,
        Self::PauseFade,
    ];

    pub fn of(self, values: &Transitions) -> f32 {
        match self {
            Self::FadeOut => values.fade_out,
            Self::FadeIn => values.fade_in,
            Self::Gap => values.gap,
            Self::PlayFade => values.play_fade,
            Self::PauseFade => values.pause_fade,
        }
    }

    /// Sets one length. A gap and track fades cancel each other out, as in the Flutter app.
    fn set(self, values: &mut Transitions, seconds: f32) {
        match self {
            Self::FadeOut => values.fade_out = seconds,
            Self::FadeIn => values.fade_in = seconds,
            Self::Gap => values.gap = seconds,
            Self::PlayFade => values.play_fade = seconds,
            Self::PauseFade => values.pause_fade = seconds,
        }
        if seconds > 0.0 {
            match self {
                Self::FadeOut | Self::FadeIn => values.gap = 0.0,
                Self::Gap => {
                    values.fade_out = 0.0;
                    values.fade_in = 0.0;
                }
                Self::PlayFade | Self::PauseFade => {}
            }
        }
    }

    fn range(self) -> (f32, f32) {
        match self {
            Self::FadeOut | Self::FadeIn | Self::Gap => (Transitions::LONGEST_TRACK, TRACK_STEP),
            Self::PlayFade | Self::PauseFade => (Transitions::LONGEST_PLAY, PLAY_STEP),
        }
    }
}

#[derive(Clone)]
pub struct LengthSlider {
    pub state: Entity<SliderState>,
    /// Width the slider was last laid out at.
    pub width: Rc<Cell<Pixels>>,
}

pub struct TransitionControls {
    pub values: Transitions,
    sliders: [LengthSlider; Length::ALL.len()],
    pub pending_save: Option<Task<()>>,
    /// Pauses the player once its fade has run.
    pausing: Option<Task<()>>,
    paused_by_mute: bool,
    pub sleep: Option<SleepTimer>,
    /// Whether a timed stop waits for the track that is playing.
    pub sleep_lets_finish: bool,
}

impl TransitionControls {
    pub fn new(values: Transitions, cx: &mut Context<Desktop>) -> Self {
        Self {
            values,
            sliders: Length::ALL.map(|length| {
                let (max, step) = length.range();
                LengthSlider {
                    state: cx.new(|_| {
                        SliderState::new()
                            .min(0.0)
                            .max(max)
                            .step(step)
                            .default_value(length.of(&values))
                    }),
                    width: Rc::default(),
                }
            }),
            pending_save: None,
            pausing: None,
            paused_by_mute: false,
            sleep: None,
            sleep_lets_finish: true,
        }
    }

    pub fn subscribe(&self, window: &Window, cx: &mut Context<Desktop>) -> Vec<Subscription> {
        Length::ALL
            .into_iter()
            .zip(&self.sliders)
            .map(|(length, slider)| {
                cx.subscribe_in(&slider.state, window, move |app, _, event, window, cx| {
                    let SliderEvent::Change(SliderValue::Single(seconds)) = event else {
                        return;
                    };
                    let mut values = app.transitions.values;
                    length.set(&mut values, *seconds);
                    // GPUI leaves the thumb at the raw pointer position, and a gap or a fade
                    // may just have cleared the other's sliders.
                    for (length, slider) in Length::ALL.into_iter().zip(&app.transitions.sliders) {
                        let seconds = length.of(&values);
                        slider
                            .state
                            .update(cx, |slider, cx| slider.set_value(seconds, window, cx));
                    }
                    app.set_transitions(values, cx);
                })
            })
            .collect()
    }

    pub fn slider(&self, length: Length) -> &LengthSlider {
        &self.sliders[length as usize]
    }

    pub fn apply(&self, playback: &mut Playback) {
        let Transitions {
            fade_in,
            fade_out,
            play_fade,
            ..
        } = self.values;
        playback.audio.fades.set_track(
            Duration::from_secs_f32(fade_in),
            Duration::from_secs_f32(fade_out),
        );
        playback.resume_fade = Duration::from_secs_f32(play_fade);
    }
}

/// When listening should end by itself.
pub struct SleepTimer {
    end: SleepEnd,
    /// The repeat mode to go back to, if the timer loops the track until it ends.
    repeat: Option<Repeat>,
}

#[derive(Clone, Copy)]
enum SleepEnd {
    At {
        deadline: Instant,
        finish: bool,
    },
    /// After this many more tracks have played out, counting the current one.
    AfterTracks(usize),
}

impl SleepTimer {
    /// What is left, in words.
    pub fn remaining(&self) -> String {
        match self.end {
            SleepEnd::At { deadline, .. } => {
                let left = deadline.saturating_duration_since(Instant::now());
                let minutes = left.as_secs().div_ceil(60).max(1);
                labels::SLEEP_STOPS_IN.replace("{count}", &minutes.to_string())
            }
            SleepEnd::AfterTracks(1) => labels::SLEEP_STOPS_AFTER_TRACK.to_owned(),
            SleepEnd::AfterTracks(count) => {
                labels::SLEEP_STOPS_AFTER_TRACKS.replace("{count}", &count.to_string())
            }
        }
    }
}

impl Desktop {
    /// Takes over values another device set, which are saved already.
    pub fn adopt_transitions(
        &mut self,
        values: Transitions,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        if self.transitions.values == values || self.transitions.pending_save.is_some() {
            return;
        }
        self.transitions.values = values;
        self.transitions.apply(&mut self.playback);
        for (length, slider) in Length::ALL.into_iter().zip(&self.transitions.sliders) {
            slider.state.update(cx, |slider, cx| {
                slider.set_value(length.of(&values), window, cx)
            });
        }
        cx.notify();
    }

    pub fn set_transitions(&mut self, values: Transitions, cx: &mut Context<Self>) {
        if self.transitions.values == values {
            return;
        }
        self.transitions.values = values;
        self.transitions.apply(&mut self.playback);
        self.transitions.pending_save = Some(cx.spawn(async move |this, cx| {
            Timer::after(Duration::from_millis(220)).await;
            let _ = this.update(cx, |this, cx| {
                this.transitions.pending_save = None;
                this.settings_error = Settings::save_transitions(this.transitions.values)
                    .err()
                    .map(|error| format!("{} {error}", labels::SETTINGS_ERROR));
                cx.notify();
            });
        }));
        cx.notify();
    }

    pub fn cycle_repeat(&mut self, cx: &mut Context<Self>) {
        let repeat = self.playback.repeat.next();
        self.playback.repeat = repeat;
        // Choosing a mode by hand outranks the one a looping timer would have put back.
        if let Some(sleep) = &mut self.transitions.sleep {
            sleep.repeat = None;
        }
        self.settings_error = Settings::save_repeat(repeat)
            .err()
            .map(|error| format!("{} {error}", labels::SETTINGS_ERROR));
        cx.notify();
    }

    pub fn resume(&mut self, cx: &mut Context<Self>) {
        self.transitions.pausing = None;
        self.transitions.paused_by_mute = false;
        self.playback.audio.resume(self.playback.resume_fade);
        if let Some(stats) = &mut self.playback.stats {
            stats.resume(Instant::now());
        }
        cx.notify();
    }

    pub fn pause(&mut self, cx: &mut Context<Self>) {
        self.transitions.paused_by_mute = false;
        // Silence needs no fade.
        let fade = if self.playback.audio.volume > 0.0 {
            Duration::from_secs_f32(self.transitions.values.pause_fade)
        } else {
            Duration::ZERO
        };
        self.playback.audio.begin_pause(fade);
        if fade.is_zero() {
            self.playback.audio.finish_pause();
        } else {
            self.transitions.pausing = Some(cx.spawn(async move |this, cx| {
                Timer::after(fade).await;
                let _ = this.update(cx, |this, _| this.playback.audio.finish_pause());
            }));
        }
        let position = self.playback.position();
        if let Some(stats) = &mut self.playback.stats {
            stats.pause();
            stats.checkpoint(Instant::now(), false, Some(position));
        }
        self.checkpoint(cx);
        cx.notify();
    }

    /// Pauses when the volume reaches zero and resumes when it comes back, if asked to.
    pub fn volume_changed(&mut self, volume: f32, cx: &mut Context<Self>) {
        let values = self.transitions.values;
        if volume == 0.0 {
            if values.pause_on_mute && self.playback.playing() {
                self.pause(cx);
                self.transitions.paused_by_mute = true;
            }
        } else if std::mem::take(&mut self.transitions.paused_by_mute)
            && values.pause_on_mute
            && values.resume_on_unmute
            && self.playback.audio.player.is_some()
            && !self.playback.playing()
        {
            self.resume(cx);
        }
    }

    /// Moves on from a track that has run out. Returns false while a gap is still running.
    pub fn track_ended(&mut self, cx: &mut Context<Self>) -> bool {
        let now = Instant::now();
        if let Some(until) = self.playback.gap_until {
            if now < until {
                return false;
            }
        } else {
            if self.sleep_after_track() {
                self.playback.park();
                self.end_sleep_timer(cx);
                self.seek_needs_sync = true;
                return true;
            }
            let gap = self.transitions.values.gap;
            if gap > 0.0 && !self.playback.following().is_empty() {
                // The silence is not part of the listen, so the listen ends here.
                self.playback.finish_listen();
                self.playback.gap_until = Some(now + Duration::from_secs_f32(gap));
                return false;
            }
        }
        self.playback.advance();
        true
    }

    /// How long the transport can wait before it has to look at the player again. Close to the
    /// end of a track it wakes right on it, so the next one follows without a pause.
    pub fn next_tick(&self) -> Duration {
        if !self.playback.playing() {
            return TICK;
        }
        if let Some(until) = self.playback.gap_until {
            let left = until.saturating_duration_since(Instant::now());
            return left.clamp(TICK_AT_END, TICK);
        }
        let Some(duration) = self.playback.audio.duration else {
            return TICK;
        };
        let position = self.playback.position();
        // Well past its stated length, the length was wrong and says nothing about the end.
        if position > duration + TICK {
            return TICK;
        }
        duration.saturating_sub(position).clamp(TICK_AT_END, TICK)
    }

    pub fn sleep_in(&mut self, minutes: u64, cx: &mut Context<Self>) {
        let end = SleepEnd::At {
            deadline: Instant::now() + Duration::from_secs(minutes * 60),
            finish: self.transitions.sleep_lets_finish,
        };
        self.set_sleep_timer(SleepTimer { end, repeat: None }, cx);
    }

    /// Counts the current track, so one track stops once it has played out.
    pub fn sleep_after(&mut self, tracks: usize, cx: &mut Context<Self>) {
        let end = SleepEnd::AfterTracks(tracks.max(1));
        self.set_sleep_timer(SleepTimer { end, repeat: None }, cx);
    }

    pub fn sleep_looping(&mut self, minutes: u64, cx: &mut Context<Self>) {
        self.end_sleep_timer(cx);
        let repeat = std::mem::replace(&mut self.playback.repeat, Repeat::One);
        let end = SleepEnd::At {
            deadline: Instant::now() + Duration::from_secs(minutes * 60),
            finish: false,
        };
        let repeat = Some(repeat);
        self.transitions.sleep = Some(SleepTimer { end, repeat });
        cx.notify();
    }

    fn set_sleep_timer(&mut self, timer: SleepTimer, cx: &mut Context<Self>) {
        self.end_sleep_timer(cx);
        self.transitions.sleep = Some(timer);
        cx.notify();
    }

    pub fn end_sleep_timer(&mut self, cx: &mut Context<Self>) {
        if let Some(repeat) = self.transitions.sleep.take().and_then(|timer| timer.repeat) {
            self.playback.repeat = repeat;
        }
        cx.notify();
    }

    /// Acts on a timed stop that is due.
    pub fn check_sleep_timer(&mut self, cx: &mut Context<Self>) {
        let Some(SleepTimer {
            end: SleepEnd::At { deadline, finish },
            ..
        }) = self.transitions.sleep
        else {
            return;
        };
        if Instant::now() < deadline {
            return;
        }
        if !self.playback.playing() {
            self.end_sleep_timer(cx);
        } else if finish && self.playback.gap_until.is_none() {
            self.sleep_after(1, cx);
        } else {
            self.pause(cx);
            self.end_sleep_timer(cx);
        }
    }

    /// Counts a finished track; true when the timer wanted it to be the last.
    fn sleep_after_track(&mut self) -> bool {
        match &mut self.transitions.sleep {
            Some(SleepTimer {
                end: SleepEnd::AfterTracks(left),
                ..
            }) => {
                *left = left.saturating_sub(1);
                *left == 0
            }
            _ => false,
        }
    }
}
