//! Finding lyrics online and remembering which ones the listener picked.
//!
//! The caller supplies the transport. Which requests to make, how the answers are read and
//! ranked, and the saved file's shape are decided here.

use std::{
    fs, io,
    io::Write,
    path::{Path, PathBuf},
    sync::{mpsc, Arc},
    thread,
    time::{Duration, Instant},
};

use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

pub use crate::provider_requests::LyricsRequest;
use crate::{
    cache_layout::{CacheName, LYRICS_CHOICE_DIR},
    file_workflow::atomic_write,
    lrclib_match,
    lyrics_view::queries_for,
    provider_requests::{lyrics_requests, LyricsKind, LyricsQuery},
};

/// Ceiling on a whole search: partial results beat a spinner.
const SEARCH_BUDGET: Duration = Duration::from_secs(10);
const PLACEHOLDER_TAGS: [&str; 3] = ["unknown title", "unknown artist", "unknown album"];

/// Runs one request. `None` is a definite "nothing here"; an error means nobody answered.
pub type Fetch = Arc<dyn Fn(&LyricsRequest) -> Result<Option<Value>, String> + Send + Sync>;

/// The tags a search starts from.
#[derive(Clone, Default)]
pub struct LyricsSearch {
    pub title: String,
    pub artist: String,
    pub album: String,
    pub duration_ms: Option<i64>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LyricsSync {
    Word,
    Line,
    Plain,
    Instrumental,
}

/// Lyrics timed by word. Its JSON is the shape both clients keep on disk.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RichLyrics {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub title: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub artist: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub duration_ms: Option<i64>,
    pub lines: Vec<RichLine>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RichLine {
    pub start_ms: i64,
    pub end_ms: i64,
    pub text: String,
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub simulated: bool,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub words: Vec<RichWord>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RichWord {
    pub start_ms: i64,
    pub end_ms: i64,
    pub text: String,
}

/// Lyrics picked for a track. Empty text marks it as instrumental.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LyricsChoice {
    pub text: String,
    #[serde(default)]
    pub rich_sync: Option<RichLyrics>,
}

#[derive(Clone, Debug, PartialEq)]
pub struct OnlineLyrics {
    pub title: String,
    pub artist: String,
    pub album: String,
    pub duration_ms: Option<i64>,
    pub instrumental: bool,
    pub plain: Option<String>,
    pub synced: Option<String>,
    pub rich: Option<RichLyrics>,
}

/// A tag's value, or nothing for the scanner's placeholders, which match no real record.
pub fn clean_tag(value: &str) -> &str {
    let value = value.trim();
    if PLACEHOLDER_TAGS.contains(&value.to_lowercase().as_str()) {
        ""
    } else {
        value
    }
}

impl OnlineLyrics {
    fn parse(value: &Value) -> Option<Self> {
        let text = |key: &str| {
            value[key]
                .as_str()
                .filter(|text| !text.trim().is_empty())
                .map(str::to_owned)
        };
        let result = Self {
            title: text("trackName")
                .or_else(|| text("name"))
                .unwrap_or_default(),
            artist: text("artistName").unwrap_or_default(),
            album: text("albumName").unwrap_or_default(),
            // Providers disagree on whether numbers arrive as numbers.
            duration_ms: value["duration"]
                .as_f64()
                .or_else(|| value["duration"].as_str()?.trim().parse().ok())
                .filter(|seconds| seconds.is_finite() && *seconds > 0.0)
                .map(|seconds| (seconds * 1_000.0).round() as i64),
            instrumental: value["instrumental"].as_bool().unwrap_or(false),
            plain: text("plainLyrics"),
            synced: text("syncedLyrics"),
            rich: RichLyrics::from_api(&value["richSync"]),
        };
        (result.instrumental
            || result.plain.is_some()
            || result.synced.is_some()
            || result.rich.is_some())
        .then_some(result)
    }

    pub fn sync(&self, prefer_plain: bool) -> LyricsSync {
        if self.instrumental {
            LyricsSync::Instrumental
        } else if prefer_plain && self.plain.is_some() {
            LyricsSync::Plain
        } else if self.rich.as_ref().is_some_and(RichLyrics::has_words) {
            LyricsSync::Word
        } else if self.synced.is_some() || self.rich.is_some() {
            LyricsSync::Line
        } else {
            LyricsSync::Plain
        }
    }

    pub fn choice(&self, prefer_plain: bool) -> LyricsChoice {
        let text = |text: &str| LyricsChoice {
            text: text.to_owned(),
            rich_sync: None,
        };
        if self.instrumental {
            return text("");
        }
        if let Some(plain) = self.plain.as_deref().filter(|_| prefer_plain) {
            return text(plain);
        }
        if let Some(rich) = self
            .rich
            .as_ref()
            .filter(|rich| rich.has_words() || self.synced.is_none())
        {
            return LyricsChoice {
                text: rich.to_lrc(),
                rich_sync: Some(rich.clone()),
            };
        }
        text(
            self.synced
                .as_deref()
                .or(self.plain.as_deref())
                .unwrap_or_default(),
        )
    }

    /// The words themselves, for telling records apart whatever they are timed by.
    fn body(&self) -> &str {
        self.synced
            .as_deref()
            .or(self.plain.as_deref())
            .unwrap_or_default()
            .trim()
    }
}

impl RichLyrics {
    pub fn has_words(&self) -> bool {
        self.lines.iter().any(|line| !line.words.is_empty())
    }

    /// Reads the provider's tuples: `[start, end, text, [[start, end, syllable], ..]]`.
    fn from_api(value: &Value) -> Option<Self> {
        let content = &value["content"];
        let rows = content["lines"].as_array()?;
        let duration = content["duration"].as_f64();
        // Times come in seconds or milliseconds, and nothing in the payload says which.
        let milliseconds = duration.is_some_and(|duration| duration > 1_000.0)
            || rows.iter().any(|row| {
                row[0]
                    .as_f64()
                    .zip(row[1].as_f64())
                    .is_some_and(|(start, end)| {
                        start > 1_000.0 || end > 1_000.0 || end - start > 60.0
                    })
            });
        let scale = if milliseconds { 1.0 } else { 1_000.0 };
        let mut lines: Vec<_> = rows
            .iter()
            .filter_map(|row| {
                let (start_ms, end_ms, text) = span(row, scale)?;
                let segments: Vec<_> = row[3]
                    .as_array()
                    .into_iter()
                    .flatten()
                    .filter_map(|segment| span(segment, scale))
                    .map(|(start_ms, end_ms, text)| RichWord {
                        start_ms,
                        end_ms,
                        text: text.trim().to_owned(),
                    })
                    .collect();
                Some(RichLine {
                    start_ms,
                    end_ms,
                    text: text.to_owned(),
                    simulated: false,
                    words: merge_segments(text, &segments),
                })
            })
            .collect();
        if lines.is_empty() {
            return None;
        }
        lines.sort_by_key(|line| line.start_ms);
        let tag = |key: &str| {
            content[key]
                .as_str()
                .filter(|tag| !tag.is_empty())
                .map(str::to_owned)
        };
        Some(Self {
            title: tag("title"),
            artist: tag("artist"),
            duration_ms: duration.map(|duration| (duration * scale).round() as i64),
            lines,
        })
    }

    fn to_lrc(&self) -> String {
        self.lines
            .iter()
            .map(|line| {
                let centis = line.start_ms.max(0) / 10;
                format!(
                    "[{:02}:{:02}.{:02}]{}",
                    centis / 6_000,
                    centis / 100 % 60,
                    centis % 100,
                    line.text
                )
            })
            .collect::<Vec<_>>()
            .join("\n")
    }
}

/// The start, end and text that open a timed tuple.
fn span(row: &Value, scale: f64) -> Option<(i64, i64, &str)> {
    let start = (row[0].as_f64()? * scale).round() as i64;
    let end = (row[1].as_f64()? * scale).round() as i64;
    let text = row[2].as_str().filter(|text| !text.trim().is_empty())?;
    (end > start).then_some((start, end, text))
}

/// Providers time syllables while the line holds whole words. The line's own words are kept,
/// each spanning the syllables that spell it.
fn merge_segments(text: &str, segments: &[RichWord]) -> Vec<RichWord> {
    let letters = |text: &str| {
        text.chars()
            .filter(|ch| ch.is_alphanumeric())
            .flat_map(char::to_lowercase)
            .collect::<String>()
    };
    if segments.is_empty() {
        return Vec::new();
    }
    let mut merged: Vec<RichWord> = Vec::new();
    let mut rest = segments;
    for word in text.split_whitespace() {
        let expected = letters(word);
        let (start_ms, end_ms) = match rest.first() {
            Some(first) if !expected.is_empty() => {
                let mut spelled = String::new();
                let mut end = first.end_ms;
                while let Some((segment, tail)) = rest.split_first() {
                    spelled.push_str(&letters(&segment.text));
                    end = segment.end_ms;
                    rest = tail;
                    if spelled.chars().count() >= expected.chars().count() {
                        break;
                    }
                }
                (first.start_ms, end)
            }
            next => {
                let at = merged
                    .last()
                    .map(|word| word.end_ms)
                    .or(next.map(|segment| segment.start_ms))
                    .unwrap_or_default();
                (at, at)
            }
        };
        merged.push(RichWord {
            start_ms,
            end_ms,
            text: word.to_owned(),
        });
    }
    merged
}

/// Every usable record for a track, best first. An error means no provider could be reached.
pub fn search_lyrics(search: &LyricsSearch, fetch: &Fetch) -> Result<Vec<OnlineLyrics>, String> {
    let deadline = Instant::now() + SEARCH_BUDGET;
    let album = clean_tag(&search.album).to_owned();
    let queries = queries_for(clean_tag(&search.title), clean_tag(&search.artist), false);
    let Some(primary) = queries.first() else {
        return Ok(Vec::new());
    };
    let mut lookups = Vec::new();
    for query in &queries {
        for kind in [LyricsKind::Exact, LyricsKind::Fields] {
            let exact = matches!(kind, LyricsKind::Exact);
            lookups.push((
                exact,
                lyrics_requests(LyricsQuery {
                    kind,
                    track: Some(query.title.clone()),
                    artist: query.artist.clone(),
                    album: exact.then(|| album.clone()),
                    video_id: None,
                    duration: search.duration_ms.map(|duration| duration / 1_000),
                    text: None,
                }),
            ));
        }
    }
    let (mut found, mut failure) = collect(lookups, fetch, deadline);
    if found.is_empty() {
        let text = [Some(primary.title.as_str()), primary.artist.as_deref()]
            .into_iter()
            .flatten()
            .collect::<Vec<_>>()
            .join(" ");
        let requests = lyrics_requests(LyricsQuery {
            kind: LyricsKind::Text,
            track: None,
            artist: None,
            album: None,
            video_id: None,
            duration: None,
            text: Some(text),
        });
        let (more, error) = collect(vec![(true, requests)], fetch, deadline);
        found = more;
        failure = failure.and(error);
    }
    if let Some(error) = failure.filter(|_| found.is_empty()) {
        return Err(error);
    }
    let target = LyricsSearch {
        title: primary.title.clone(),
        artist: primary.artist.clone().unwrap_or_default(),
        album,
        duration_ms: search.duration_ms,
    };
    Ok(rank(found, &target, false))
}

/// Best match first; `prefer_plain` lifts records with untimed text over synced ones.
pub fn rank(
    results: Vec<OnlineLyrics>,
    search: &LyricsSearch,
    prefer_plain: bool,
) -> Vec<OnlineLyrics> {
    let micros = |ms: Option<i64>| ms.map(|ms| ms * 1_000);
    let request = json!({
        "song": {
            "title": search.title,
            "artist": search.artist,
            "album": search.album,
            "durationUs": micros(search.duration_ms),
        },
        "preferPlain": prefer_plain,
        "results": results.iter().map(|result| json!({
            "trackName": result.title,
            "artistName": result.artist,
            "albumName": result.album,
            "durationUs": micros(result.duration_ms),
            "instrumental": result.instrumental,
            "hasPlain": result.plain.is_some(),
            "hasSynced": result.synced.is_some(),
            "hasRichSync": result.rich.is_some(),
        })).collect::<Vec<_>>(),
    });
    lrclib_match::rank(&request)["indices"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|index| results.get(index.as_u64()? as usize).cloned())
        .collect()
}

type Answer = Result<Vec<OnlineLyrics>, String>;

/// Runs the lookups side by side and keeps whatever arrives in time. The error is set only
/// when none of them got an answer.
fn collect(
    lookups: Vec<(bool, Vec<LyricsRequest>)>,
    fetch: &Fetch,
    deadline: Instant,
) -> (Vec<OnlineLyrics>, Option<String>) {
    let (sender, receiver) = mpsc::channel::<(usize, Answer)>();
    let mut answers: Vec<Option<Answer>> = lookups.iter().map(|_| None).collect();
    for (index, (first_only, requests)) in lookups.into_iter().enumerate() {
        let sender = sender.clone();
        let fetch = fetch.clone();
        thread::spawn(move || {
            let _ = sender.send((index, look_up(first_only, &requests, &fetch)));
        });
    }
    drop(sender);
    while let Ok((index, answer)) =
        receiver.recv_timeout(deadline.saturating_duration_since(Instant::now()))
    {
        answers[index] = Some(answer);
    }
    let mut found: Vec<OnlineLyrics> = Vec::new();
    let mut failure = None;
    let mut answered = false;
    // Read in the order asked, so equal scores always rank the same way.
    for answer in answers {
        match answer {
            Some(Ok(results)) => {
                answered = true;
                for result in results {
                    if !found.contains(&result) {
                        found.push(result);
                    }
                }
            }
            Some(Err(error)) => failure = Some(error),
            None => failure = Some(io::Error::from(io::ErrorKind::TimedOut).to_string()),
        }
    }
    (found, failure.filter(|_| !answered))
}

/// One question put to each provider in turn: until one knows (`first_only`), or to all of
/// them, keeping only words that no earlier provider offered.
fn look_up(first_only: bool, requests: &[LyricsRequest], fetch: &Fetch) -> Answer {
    let mut found: Vec<OnlineLyrics> = Vec::new();
    let mut failure = None;
    let mut answered = requests.is_empty();
    for request in requests {
        match fetch(request) {
            Ok(value) => {
                answered = true;
                let results = match &value {
                    Some(Value::Array(rows)) => {
                        rows.iter().filter_map(OnlineLyrics::parse).collect()
                    }
                    Some(value) => OnlineLyrics::parse(value).into_iter().collect::<Vec<_>>(),
                    None => Vec::new(),
                };
                if found.is_empty() {
                    found = results;
                } else {
                    for result in results {
                        if !result.body().is_empty()
                            && found.iter().all(|known| known.body() != result.body())
                        {
                            found.push(result);
                        }
                    }
                }
            }
            Err(error) => failure = Some(error),
        }
        if first_only && !found.is_empty() {
            break;
        }
    }
    match failure {
        Some(error) if !answered => Err(error),
        _ => Ok(found),
    }
}

/// Where the lyrics picked for a song are kept, shared with the Flutter app.
pub fn choice_path(support: &Path, filename: &str) -> PathBuf {
    support
        .join(LYRICS_CHOICE_DIR)
        .join(CacheName::LyricsChoice.filename(filename))
}

pub fn read_choice(path: &Path) -> Result<Option<LyricsChoice>, String> {
    let value: Value = match fs::read(path) {
        Ok(bytes) => serde_json::from_slice(&bytes).map_err(|error| error.to_string())?,
        Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(None),
        Err(error) => return Err(error.to_string()),
    };
    // Unreadable word timing must not cost the listener the words.
    Ok(value["text"].as_str().map(|text| LyricsChoice {
        text: text.to_owned(),
        rich_sync: RichLyrics::deserialize(&value["richSync"]).ok(),
    }))
}

/// Saves the pick, or with `None` goes back to the lyrics that came with the song.
pub fn save_choice(path: &Path, choice: Option<&LyricsChoice>) -> Result<(), String> {
    let Some(choice) = choice else {
        return match fs::remove_file(path) {
            Err(error) if error.kind() != io::ErrorKind::NotFound => Err(error.to_string()),
            _ => Ok(()),
        };
    };
    let parent = path.parent().ok_or("missing lyrics choice directory")?;
    fs::create_dir_all(parent).map_err(|error| error.to_string())?;
    let bytes = serde_json::to_vec(choice).map_err(|error| error.to_string())?;
    atomic_write(path, |_, file| {
        file.write_all(&bytes).map_err(|error| error.to_string())
    })
}
