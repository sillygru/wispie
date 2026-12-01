use std::{
    borrow::Cow,
    collections::{HashMap, HashSet},
    path::{Path, PathBuf},
};

use crate::{
    db::{search_index::indexed_lyrics, LibraryTrack},
    lyrics_files::index_directories,
    lyrics_track::read_indexed_sidecar,
    meta::read_lyrics_tag,
};

use super::{fuzzy_index::FuzzyIndex, match_position, word_match_score, FUZZY_LIMIT};

const LYRICS_PRIORITY: usize = 4;

#[derive(Clone, Copy, Default, PartialEq, Eq)]
pub enum SearchFilter {
    #[default]
    All,
    Songs,
    Artists,
    Albums,
    Lyrics,
}

impl SearchFilter {
    fn metadata(self) -> [bool; 3] {
        [Self::Songs, Self::Artists, Self::Albums].map(|field| self == Self::All || self == field)
    }
}

#[derive(Clone, Copy)]
pub struct LibrarySearchHit {
    pub index: usize,
    lyric_position: Option<usize>,
}

impl From<usize> for LibrarySearchHit {
    fn from(index: usize) -> Self {
        Self {
            index,
            lyric_position: None,
        }
    }
}

#[derive(Default)]
pub struct LibrarySearchIndex {
    tracks: Vec<SearchTrack>,
    metadata: SubstringIndex,
    lyrics: SubstringIndex,
    fuzzy: FuzzyIndex,
}

struct SearchTrack {
    fields: [String; 3],
    filename: String,
    lyrics: String,
}

impl LibrarySearchIndex {
    pub fn new(
        tracks: &[LibraryTrack],
        library_directory: Option<&Path>,
        local_path: impl Fn(&str) -> Option<PathBuf>,
    ) -> Self {
        // The persisted index is optional. Fresh libraries can still index local lyrics.
        let indexed = library_directory
            .and_then(|directory| indexed_lyrics(directory).ok())
            .unwrap_or_default();
        let paths: Vec<_> = tracks
            .iter()
            .map(|track| {
                (!indexed.contains_key(&track.filename))
                    .then(|| local_path(&track.path))
                    .flatten()
            })
            .collect();
        let directories: HashSet<_> = paths
            .iter()
            .filter_map(|path| path.as_deref().and_then(Path::parent))
            .collect();
        let sidecars: HashMap<_, _> = directories
            .into_iter()
            .map(|path| (path, index_directories([path])))
            .collect();

        let tracks: Vec<_> = tracks
            .iter()
            .zip(&paths)
            .map(|(track, path)| {
                let lyrics = indexed.get(&track.filename).map_or_else(
                    || {
                        path.as_deref()
                            .and_then(|path| {
                                let sidecar = path
                                    .parent()
                                    .and_then(|dir| sidecars.get(dir))
                                    .zip(path.file_name().and_then(|name| name.to_str()))
                                    .map(|(index, filename)| read_indexed_sidecar(index, filename));
                                if let Some(sidecar) =
                                    sidecar.filter(|lyrics| !lyrics.lines.is_empty())
                                {
                                    return Some(
                                        sidecar
                                            .lines
                                            .into_iter()
                                            .map(|line| line.text)
                                            .collect::<Vec<_>>()
                                            .join("\n"),
                                    );
                                }
                                track.has_lyrics.then(|| read_lyrics_tag(path)).flatten()
                            })
                            .map(Cow::Owned)
                            .unwrap_or_default()
                    },
                    |text| Cow::Borrowed(text.as_str()),
                );
                let title = if track.title.trim().is_empty() {
                    &track.filename
                } else {
                    &track.title
                };
                SearchTrack {
                    fields: [title, &track.artist, &track.album].map(|field| field.to_lowercase()),
                    filename: track.filename.to_lowercase(),
                    lyrics: lyrics.to_lowercase(),
                }
            })
            .collect();
        let fuzzy = FuzzyIndex::new(
            tracks
                .iter()
                .map(|track| track.fields.each_ref().map(String::as_str)),
        );
        let mut metadata = SubstringIndex::default();
        let mut lyrics = SubstringIndex::default();
        for (index, track) in tracks.iter().enumerate() {
            for field in track.fields.iter().chain([&track.filename]) {
                metadata.insert(index, field);
            }
            lyrics.insert(index, &track.lyrics);
        }

        Self {
            tracks,
            metadata,
            lyrics,
            fuzzy,
        }
    }

    pub fn lyric_line(&self, hit: LibrarySearchHit) -> Option<&str> {
        let position = hit.lyric_position?;
        let lyrics = &self.tracks.get(hit.index)?.lyrics;
        let before = lyrics.get(..position)?;
        let after = lyrics.get(position..)?;
        let start = before.rfind('\n').map_or(0, |line| line + 1);
        let end = position + after.find('\n').unwrap_or(after.len());
        Some(lyrics[start..end].trim())
    }

    /// The caller supplies the current page's membership. Returned indices address
    /// the original track slice, with exact matches ahead of typo suggestions.
    pub fn search(
        &self,
        query: &str,
        filter: SearchFilter,
        include: impl Fn(usize) -> bool,
    ) -> Vec<LibrarySearchHit> {
        let query = query.trim().to_lowercase();
        let tokens: Vec<_> = query.split_whitespace().collect();
        if tokens.is_empty() {
            return Vec::new();
        }

        let enabled = filter.metadata();
        let mut exact = Vec::new();
        if filter != SearchFilter::Lyrics {
            for index in self.metadata.candidates(tokens.iter().copied()) {
                if !include(index) {
                    continue;
                }
                let track = &self.tracks[index];
                let field = track
                    .fields
                    .iter()
                    .zip(enabled)
                    .position(|(text, enabled)| {
                        enabled && tokens.iter().all(|token| text.contains(token))
                    });
                if let Some(field) = field {
                    let text = &track.fields[field];
                    exact.push((
                        field,
                        word_match_score(text, &tokens),
                        match_position(text, &query),
                        index,
                    ));
                } else if filter == SearchFilter::All
                    && tokens.iter().all(|token| {
                        track.filename.contains(token)
                            || track.fields.iter().any(|text| text.contains(token))
                    })
                {
                    exact.push((3, 2, usize::MAX, index));
                }
            }
        }

        if matches!(filter, SearchFilter::All | SearchFilter::Lyrics) && !query.contains('\n') {
            // Postings and the metadata hits both arrive in catalogue order.
            let metadata_count = exact.len();
            let mut metadata_at = 0;
            for index in self.lyrics.candidates([query.as_str()]) {
                if !include(index) {
                    continue;
                }
                while metadata_at < metadata_count && exact[metadata_at].3 < index {
                    metadata_at += 1;
                }
                if metadata_at < metadata_count && exact[metadata_at].3 == index {
                    continue;
                }
                let text = &self.tracks[index].lyrics;
                if let Some(position) = text.find(&query) {
                    exact.push((LYRICS_PRIORITY, 2, position, index));
                }
            }
        }

        exact.sort_unstable();
        let mut results: Vec<_> = exact
            .into_iter()
            .map(|(field, _, position, index)| LibrarySearchHit {
                index,
                lyric_position: (field == LYRICS_PRIORITY).then_some(position),
            })
            .collect();
        if results.len() < 12 && filter != SearchFilter::Lyrics && query.encode_utf16().count() >= 4
        {
            let mut fuzzy: Vec<_> = self
                .fuzzy
                .query(tokens.iter().copied())
                .matches(enabled, |index| {
                    include(index) && !results.iter().any(|hit| hit.index == index)
                })
                .map(|(index, _, cost)| (cost, index))
                .collect();
            if fuzzy.len() > FUZZY_LIMIT {
                fuzzy.select_nth_unstable(FUZZY_LIMIT);
                fuzzy.truncate(FUZZY_LIMIT);
            }
            fuzzy.sort_unstable();
            results.extend(
                fuzzy
                    .into_iter()
                    .map(|(_, index)| LibrarySearchHit::from(index)),
            );
        }
        results
    }
}

#[derive(Default)]
struct SubstringIndex(HashMap<u32, Vec<u32>>);

impl SubstringIndex {
    fn insert(&mut self, index: usize, text: &str) {
        let index = index as u32;
        for start in 0..text.len() {
            let mut key = 1u32;
            for byte in text.as_bytes()[start..].iter().take(3) {
                key = (key << 8) | u32::from(*byte);
                let postings = self.0.entry(key).or_default();
                if postings.last() != Some(&index) {
                    postings.push(index);
                }
            }
        }
    }

    fn indices(postings: &[u32]) -> impl Iterator<Item = usize> + '_ {
        postings.iter().map(|&index| index as usize)
    }

    fn candidates<'a>(
        &self,
        tokens: impl IntoIterator<Item = &'a str>,
    ) -> impl Iterator<Item = usize> + '_ {
        let mut shortest: Option<&[u32]> = None;
        for token in tokens {
            let bytes = token.as_bytes();
            for gram in bytes.windows(bytes.len().min(3)) {
                let key = gram
                    .iter()
                    .fold(1, |key, byte| (key << 8) | u32::from(*byte));
                let Some(postings) = self.0.get(&key) else {
                    return Self::indices(&[]);
                };
                if shortest.is_none_or(|current| postings.len() < current.len()) {
                    shortest = Some(postings);
                }
            }
        }
        Self::indices(shortest.unwrap_or_default())
    }
}
