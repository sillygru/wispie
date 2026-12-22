//! Asking the lyrics providers, and saving what the listener picked.

use std::{
    sync::{Arc, OnceLock},
    time::Duration,
};

use gpui::{App, AppContext, Context, Task, Window};
use serde_json::Value;
use wispie_core::{
    Library, LibraryTrack,
    lyrics_online::{
        LyricsChoice, LyricsRequest, LyricsSearch, OnlineLyrics, choice_path, save_choice,
        search_lyrics,
    },
};

use crate::{Desktop, labels, lyrics::LyricsTimed, settings::support_directory, view};

const UNIFIED_API: &str = match option_env!("WISPIE_MUSIC_UTILS_BASE_URL") {
    Some(url) => url,
    None => "https://music.gru0.dev/api",
};
const LRCLIB: &str = "https://lrclib.net";
const REQUEST_TIMEOUT: Duration = Duration::from_secs(8);

struct Transport {
    // Requests come from plain threads; the client still needs a runtime for its sockets.
    runtime: tokio::runtime::Runtime,
    client: reqwest::Client,
}

fn transport() -> Result<&'static Transport, String> {
    static TRANSPORT: OnceLock<Result<Transport, String>> = OnceLock::new();
    TRANSPORT
        .get_or_init(|| {
            let runtime = tokio::runtime::Builder::new_current_thread()
                .enable_all()
                .build()
                .map_err(|error| error.to_string())?;
            let version = labels::APP_VERSION
                .rsplit(' ')
                .next()
                .unwrap_or(labels::APP_VERSION);
            let client = reqwest::Client::builder()
                .user_agent(format!(
                    "Wispie/{version} (https://github.com/sillygru/wispie)"
                ))
                .timeout(REQUEST_TIMEOUT)
                .build()
                .map_err(|error| error.to_string())?;
            Ok(Transport { runtime, client })
        })
        .as_ref()
        .map_err(Clone::clone)
}

fn fetch(request: &LyricsRequest) -> Result<Option<Value>, String> {
    let Transport { runtime, client } = transport()?;
    let base = if request.unified { UNIFIED_API } else { LRCLIB };
    let call = client
        .get(format!("{base}{}", request.path))
        .header("Accept", "application/json")
        .query(&request.params);
    runtime.block_on(async {
        // The address holds the track's tags, which do not belong in an error message.
        let describe = |error: reqwest::Error| error.without_url().to_string();
        let response = call.send().await.map_err(describe)?;
        if response.status() == reqwest::StatusCode::NOT_FOUND {
            return Ok(None);
        }
        let body = response
            .error_for_status()
            .map_err(describe)?
            .bytes()
            .await
            .map_err(describe)?;
        serde_json::from_slice(&body)
            .map(Some)
            .map_err(|error| error.to_string())
    })
}

pub fn search(search: LyricsSearch, cx: &App) -> Task<Result<Vec<OnlineLyrics>, String>> {
    cx.background_spawn(async move { search_lyrics(&search, &(Arc::new(fetch) as _)) })
}

impl Desktop {
    pub fn find_playing_lyrics(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if let Some(track) = self.playback.current().cloned() {
            self.find_lyrics(track, window, cx);
        }
    }

    pub fn find_lyrics(
        &mut self,
        track: LibraryTrack,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        let app = cx.entity().downgrade();
        // The dialog opens once this update has finished with the app.
        window.defer(cx, move |window, cx| {
            view::LyricsSearchView::open(app, track, window, cx)
        });
    }

    /// Saves lyrics for a track; `None` goes back to the ones that came with it.
    pub fn choose_lyrics(
        &mut self,
        filename: String,
        choice: Option<LyricsChoice>,
        cx: &mut Context<Self>,
    ) {
        let written = filename.clone();
        self.write_lyrics(
            labels::LYRICS_SAVE_ERROR,
            move || {
                let support = support_directory().ok_or(labels::DOCUMENTS_UNAVAILABLE)?;
                save_choice(&choice_path(&support, &written), choice.as_ref())
            },
            move |app, cx| {
                if app
                    .playback
                    .current()
                    .is_some_and(|track| track.filename == filename)
                {
                    app.lyrics.update(cx, |lyrics, cx| lyrics.invalidate(cx));
                    app.sync_lyrics(true, cx);
                }
            },
            cx,
        );
    }

    pub fn save_lyrics_offset(&mut self, timed: &LyricsTimed, cx: &mut Context<Self>) {
        let Some(directory) = self.saved_directory.clone() else {
            return;
        };
        let filename = timed.filename.clone();
        let seconds = timed.seconds;
        self.write_lyrics(
            labels::LYRICS_TIMING_ERROR,
            move || Library::open_local(&directory)?.set_lyrics_offset(&filename, seconds),
            |_, _| {},
            cx,
        );
    }

    fn write_lyrics(
        &mut self,
        error_label: &'static str,
        write: impl FnOnce() -> Result<(), String> + Send + 'static,
        done: impl FnOnce(&mut Self, &mut Context<Self>) + 'static,
        cx: &mut Context<Self>,
    ) {
        let previous = self.lyrics_write.take();
        let (sender, written) = tokio::sync::oneshot::channel();
        self.lyrics_write = Some(cx.background_spawn(async move {
            if let Some(previous) = previous {
                previous.await;
            }
            let _ = sender.send(write());
        }));
        cx.spawn(async move |this, cx| {
            let Ok(result) = written.await else {
                return;
            };
            let _ = this.update(cx, |this, cx| {
                match result {
                    Ok(()) => done(this, cx),
                    Err(error) => this.settings_error = Some(format!("{error_label} {error}")),
                }
                cx.notify();
            });
        })
        .detach();
    }
}
