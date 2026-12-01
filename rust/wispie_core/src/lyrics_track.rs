use std::{fs, ops::Range, path::Path, sync::OnceLock};

use regex::Regex;
use roxmltree::{Document, Node};

use crate::{
    lyrics_files::{index_directories, is_ttml, lookup, timestamp_seconds, ttml_to_lrc},
    lyrics_view::resolve_timing,
};

#[derive(Default)]
pub struct TrackLyrics {
    pub lines: Vec<LyricLine>,
}

pub struct LyricLine {
    pub text: String,
    pub start_us: Option<i64>,
    pub words: Vec<TimedWord>,
}

#[derive(Clone)]
pub struct TimedWord {
    pub text_range: Range<usize>,
    pub start_us: i64,
    pub end_us: Option<i64>,
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub struct LyricCursor {
    pub line: usize,
    pub word: Option<usize>,
}

#[derive(Clone, PartialEq, Eq)]
pub struct WordHighlight {
    pub sung_end: usize,
    pub active: Option<Range<usize>>,
}

impl TrackLyrics {
    pub fn cursor(&self, position_us: i64) -> Option<LyricCursor> {
        let line = self
            .lines
            .partition_point(|line| line.start_us.is_some_and(|start| start <= position_us))
            .checked_sub(1)?;
        let words = &self.lines[line].words;
        let word = words
            .partition_point(|word| word.start_us <= position_us)
            .checked_sub(1)
            .filter(|&word| words[word].end_us.is_none_or(|end| position_us < end));
        Some(LyricCursor { line, word })
    }

    pub fn word_highlight(&self, line_index: usize, position_us: i64) -> Option<WordHighlight> {
        let line = self.lines.get(line_index)?;
        if line.words.is_empty() {
            return None;
        }
        let idx = line
            .words
            .partition_point(|word| word.start_us <= position_us)
            .checked_sub(1)?;
        let word = &line.words[idx];
        let finished = word.end_us.is_some_and(|end| position_us >= end);
        if finished {
            Some(WordHighlight {
                sung_end: word.text_range.end,
                active: None,
            })
        } else {
            Some(WordHighlight {
                sung_end: word.text_range.start,
                active: Some(word.text_range.clone()),
            })
        }
    }

    pub fn with_fallback_words(mut self) -> Self {
        let starts: Vec<Option<i64>> = self.lines.iter().map(|line| line.start_us).collect();
        for (i, line) in self.lines.iter_mut().enumerate() {
            if !line.words.is_empty() {
                continue;
            }
            let Some(start) = line.start_us else {
                continue;
            };
            let next_start = starts
                .get(i + 1)
                .and_then(|s| *s)
                .unwrap_or_else(|| start.saturating_add(5_000_000));
            let duration = next_start.saturating_sub(start).clamp(600_000, 10_000_000);
            line.words = split_words_evenly(&line.text, start, duration);
        }
        self
    }
}

fn split_words_evenly(text: &str, start_us: i64, duration_us: i64) -> Vec<TimedWord> {
    let mut ranges = Vec::new();
    let mut word_start = None;
    for (idx, ch) in text.char_indices() {
        if ch.is_whitespace() {
            if let Some(start) = word_start.take() {
                ranges.push(start..idx);
            }
        } else if word_start.is_none() {
            word_start = Some(idx);
        }
    }
    if let Some(start) = word_start {
        ranges.push(start..text.len());
    }
    let total_chars: usize = ranges.iter().map(|r| text[r.clone()].chars().count()).sum();
    if total_chars == 0 {
        return Vec::new();
    }
    let mut words = Vec::with_capacity(ranges.len());
    let mut elapsed_chars = 0usize;
    for range in ranges {
        let chars = text[range.clone()].chars().count();
        let w_start = start_us + (duration_us * elapsed_chars as i64) / total_chars as i64;
        elapsed_chars += chars;
        let w_end = start_us + (duration_us * elapsed_chars as i64) / total_chars as i64;
        words.push(TimedWord {
            text_range: range,
            start_us: w_start,
            end_us: Some(w_end.max(w_start + 1)),
        });
    }
    words
}

/// Prefer real word timing when both sidecar formats are present.
pub fn read_sidecar(song: &Path) -> TrackLyrics {
    let Some(directory) = song.parent().filter(|path| !path.as_os_str().is_empty()) else {
        return TrackLyrics::default();
    };
    let Some(filename) = song.file_name().and_then(|name| name.to_str()) else {
        return TrackLyrics::default();
    };
    read_indexed_sidecar(&index_directories([directory]), filename)
}

pub(crate) fn read_indexed_sidecar(
    index: &crate::lyrics_files::LyricsIndex,
    filename: &str,
) -> TrackLyrics {
    let mut best = TrackLyrics::default();
    for path in lookup(index, filename).into_iter().flatten() {
        let Ok(bytes) = fs::read(path) else {
            continue;
        };
        let raw = String::from_utf8_lossy(&bytes);
        let text = raw.trim_start_matches('\u{feff}');
        let lyrics = if is_ttml(path) {
            parse_ttml(text).unwrap_or_else(|| parse_lrc(&ttml_to_lrc(text)))
        } else {
            parse_lrc(text)
        };
        if lyrics.lines.iter().any(|line| !line.words.is_empty()) {
            return lyrics;
        }
        if !lyrics.lines.is_empty()
            && (best.lines.is_empty()
                || (best.lines[0].start_us.is_none() && lyrics.lines[0].start_us.is_some()))
        {
            best = lyrics;
        }
    }
    best
}

fn micros(seconds: f64) -> i64 {
    (seconds * 1_000_000.0).round() as i64
}

fn parse_lrc(text: &str) -> TrackLyrics {
    static LINE: OnceLock<Regex> = OnceLock::new();
    static WORD: OnceLock<Regex> = OnceLock::new();
    static OFFSET: OnceLock<Regex> = OnceLock::new();
    let line_tag = LINE.get_or_init(|| Regex::new(r"^\[((?:\d+:)+\d+(?:\.\d+)?)\]").unwrap());
    let word_tag = WORD.get_or_init(|| Regex::new(r"<((?:\d+:)+\d+(?:\.\d+)?)>").unwrap());
    let offset = OFFSET
        .get_or_init(|| Regex::new(r"(?im)^\s*\[offset:\s*([+-]?\d+)\s*\]").unwrap())
        .captures(text)
        .and_then(|m| m[1].parse::<i64>().ok())
        .unwrap_or_default()
        .saturating_mul(1_000);
    let time = |value: &str| {
        timestamp_seconds(value).map(|seconds| micros(seconds).saturating_sub(offset).max(0))
    };
    let mut synced = Vec::new();
    let mut plain = Vec::new();

    for row in text.lines().map(str::trim).filter(|row| !row.is_empty()) {
        let mut rest = row;
        let mut starts = Vec::new();
        while let Some(tag) = line_tag.captures(rest) {
            if let Some(start) = time(&tag[1]) {
                starts.push(start);
            }
            rest = &rest[tag.get(0).expect("matched line tag").end()..];
        }
        if starts.is_empty() {
            if !(row.starts_with('[') && row.ends_with(']') && row.contains(':')) {
                plain.push(LyricLine {
                    text: row.to_owned(),
                    start_us: None,
                    words: Vec::new(),
                });
            }
            continue;
        }
        let mut content = String::new();
        let mut words = Vec::new();
        let mut last = 0;
        let mut word_start = None;
        for tag in word_tag.captures_iter(rest) {
            let span = tag.get(0).expect("matched word tag");
            let next = time(&tag[1]);
            let effective_start = word_start.or_else(|| starts.first().copied());
            append_word(
                &mut content,
                &mut words,
                &rest[last..span.start()],
                effective_start,
                next,
            );
            word_start = next;
            last = span.end();
        }
        append_word(&mut content, &mut words, &rest[last..], word_start, None);
        if !content.trim().is_empty() {
            for start in starts {
                synced.push(timed_line(content.clone(), start, words.clone()));
            }
        }
    }
    synced.sort_by_key(|line| line.start_us);
    TrackLyrics {
        lines: if synced.is_empty() { plain } else { synced },
    }
}

fn append_word(
    text: &mut String,
    words: &mut Vec<TimedWord>,
    part: &str,
    start_us: Option<i64>,
    end_us: Option<i64>,
) {
    let range =
        text.len() + part.len() - part.trim_start().len()..text.len() + part.trim_end().len();
    text.push_str(part);
    if let Some(start_us) = start_us.filter(|_| !range.is_empty()) {
        words.push(TimedWord {
            text_range: range,
            start_us,
            end_us,
        });
    }
}

fn timed_line(text: String, start: i64, mut words: Vec<TimedWord>) -> LyricLine {
    let starts: Vec<_> = words.iter().map(|word| word.start_us).collect();
    let ends: Vec<_> = words
        .iter()
        .map(|word| {
            word.end_us
                .unwrap_or_else(|| word.start_us.saturating_add(1))
        })
        .collect();
    let timing = resolve_timing(start, true, Some(&starts), Some(&ends), false);
    if timing.word_start_us.is_none() {
        words.clear();
    }
    LyricLine {
        text,
        start_us: Some(start.min(timing.start_for(false))),
        words,
    }
}

fn parse_ttml(text: &str) -> Option<TrackLyrics> {
    let document = Document::parse(text).ok()?;
    let body = document
        .descendants()
        .find(|node| node.has_tag_name("body"))
        .unwrap_or_else(|| document.root_element());
    let mut lines = Vec::new();
    for node in body.descendants().filter(|node| node.has_tag_name("p")) {
        let base = node
            .ancestors()
            .skip(1)
            .collect::<Vec<_>>()
            .into_iter()
            .rev()
            .fold(0, |base, ancestor| {
                ttml_time(ancestor.attribute("begin"), base).unwrap_or(base)
            });
        let start = ttml_time(node.attribute("begin"), base);
        let mut content = String::new();
        let mut words = Vec::new();
        ttml_content(node, base, &mut content, &mut words);
        if content.trim().is_empty() {
            continue;
        }
        if let Some(start) = start.or_else(|| words.first().map(|word| word.start_us)) {
            lines.push(timed_line(content, start, words));
        } else {
            lines.push(LyricLine {
                text: content,
                start_us: None,
                words,
            });
        }
    }
    if lines.iter().any(|line| line.start_us.is_some()) {
        lines.retain(|line| line.start_us.is_some());
        lines.sort_by_key(|line| line.start_us);
    }
    Some(TrackLyrics { lines })
}

fn ttml_content(node: Node<'_, '_>, base: i64, text: &mut String, words: &mut Vec<TimedWord>) {
    if node.is_text() {
        for character in node.text().unwrap_or_default().chars() {
            if matches!(character, ' ' | '\t' | '\r' | '\n') {
                if !text.is_empty() && !text.ends_with(' ') {
                    text.push(' ');
                }
            } else {
                text.push(character);
            }
        }
        return;
    }
    if !node.is_element()
        || node.attributes().any(|attr| {
            attr.name() == "role"
                && matches!(attr.value(), "x-translation" | "x-roman" | "x-romanization")
        })
    {
        return;
    }
    if node.has_tag_name("br") {
        if !text.ends_with(' ') {
            text.push(' ');
        }
        return;
    }

    let begin = ttml_time(node.attribute("begin"), base);
    let before = text.len();
    let word_count = words.len();
    for child in node.children() {
        ttml_content(child, begin.unwrap_or(base), text, words);
    }
    if let Some(start_us) = begin.filter(|_| node.has_tag_name("span") && words.len() == word_count)
    {
        let segment = &text[before..];
        let text_range = text.len() - segment.trim_start().len()..before + segment.trim_end().len();
        if !text_range.is_empty() {
            let end_us = ttml_time(node.attribute("end"), base).or_else(|| {
                ttml_time(node.attribute("dur"), 0)
                    .map(|duration| start_us.saturating_add(duration))
            });
            words.push(TimedWord {
                text_range,
                start_us,
                end_us,
            });
        }
    }
}

fn ttml_time(value: Option<&str>, base: i64) -> Option<i64> {
    let value = value?.trim();
    // Apple Music uses clock times (including bare seconds) on the media timeline.
    for (unit, factor) in [("ms", 0.001), ("s", 1.0), ("m", 60.0), ("h", 3600.0)] {
        if let Some(value) = value.strip_suffix(unit) {
            let seconds = value.parse::<f64>().ok()? * factor;
            return (seconds.is_finite() && seconds >= 0.0)
                .then(|| base.saturating_add(micros(seconds)));
        }
    }
    timestamp_seconds(value).map(micros)
}
