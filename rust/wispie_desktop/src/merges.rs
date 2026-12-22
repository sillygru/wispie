//! Songs merged as versions of one another, and songs that look like they could be.

use std::collections::HashMap;

use gpui::{AppContext, Context, Task};
use wispie_core::{Library, LibraryTrack, MergeGroup, suggest_merges};

use crate::{Desktop, labels, library::title};

/// One line of the merged tracks page.
pub enum MergeRow {
    Merged,
    Group {
        title: String,
        filenames: Vec<String>,
    },
    Version {
        group: String,
        filename: String,
        preferred: bool,
        /// Missing when the file is not in this library.
        track: Option<Box<LibraryTrack>>,
    },
    Suggestions {
        count: usize,
    },
    Suggestion {
        title: String,
        filenames: Vec<String>,
    },
    Candidate(Box<LibraryTrack>),
}

#[derive(Default)]
pub struct Merges {
    /// `None` until the first read.
    pub rows: Option<Vec<MergeRow>>,
    loading: Option<Task<()>>,
}

impl Merges {
    /// The filenames of every suggested group.
    pub fn suggested(&self) -> Vec<Vec<String>> {
        self.rows
            .iter()
            .flatten()
            .filter_map(|row| match row {
                MergeRow::Suggestion { filenames, .. } => Some(filenames.clone()),
                _ => None,
            })
            .collect()
    }
}

fn rows(
    tracks: &[LibraryTrack],
    groups: Vec<MergeGroup>,
    merged: &HashMap<String, String>,
) -> Vec<MergeRow> {
    let by_name: HashMap<&str, &LibraryTrack> = tracks
        .iter()
        .map(|track| (track.filename.as_str(), track))
        .collect();
    let mut groups: Vec<(String, MergeGroup)> = groups
        .into_iter()
        .map(|group| {
            let name = group
                .preferred
                .iter()
                .chain(&group.filenames)
                .find_map(|filename| by_name.get(filename.as_str()))
                .map_or_else(
                    || group.filenames[0].clone(),
                    |track| title(track).to_owned(),
                );
            (name, group)
        })
        .collect();
    groups.sort_by_cached_key(|(name, _)| name.to_lowercase());

    let mut rows = Vec::new();
    if !groups.is_empty() {
        rows.push(MergeRow::Merged);
    }
    for (title, group) in groups {
        rows.push(MergeRow::Group {
            title,
            filenames: group.filenames.clone(),
        });
        rows.extend(group.filenames.into_iter().map(|filename| {
            let track = by_name.get(filename.as_str());
            MergeRow::Version {
                group: group.id.clone(),
                preferred: group.preferred.as_ref() == Some(&filename),
                track: track.map(|&track| Box::new(track.clone())),
                filename,
            }
        }));
    }
    let suggestions = suggest_merges(tracks, merged);
    if !suggestions.is_empty() {
        rows.push(MergeRow::Suggestions {
            count: suggestions.len(),
        });
    }
    for suggestion in suggestions {
        let found = || suggestion.indices.iter().map(|&index| &tracks[index]);
        rows.push(MergeRow::Suggestion {
            title: suggestion.title.clone(),
            filenames: found().map(|track| track.filename.clone()).collect(),
        });
        rows.extend(found().map(|track| MergeRow::Candidate(Box::new(track.clone()))));
    }
    rows
}

impl Desktop {
    /// Rebuilds the page's rows. The old ones stay up meanwhile.
    pub fn load_merges(&mut self, cx: &mut Context<Self>) {
        let tracks = self.saved.tracks.clone();
        let present = self.saved.all_tracks.clone();
        let groups = self.saved.merges.clone();
        let merged = self.saved.merged.clone();
        let build = cx.background_spawn(async move {
            let tracks: Vec<_> = present
                .into_iter()
                .map(|index| tracks[index].clone())
                .collect();
            rows(&tracks, groups, &merged)
        });
        self.merges.loading = Some(cx.spawn(async move |this, cx| {
            let rows = build.await;
            let _ = this.update(cx, |this, cx| {
                this.merges.loading = None;
                this.merges.rows = Some(rows);
                cx.notify();
            });
        }));
    }

    pub fn merge_tracks(&mut self, sets: Vec<Vec<String>>, cx: &mut Context<Self>) -> bool {
        self.edit_merges(move |library| library.merge_songs(&sets), cx)
    }

    pub fn unmerge_tracks(&mut self, filenames: Vec<String>, cx: &mut Context<Self>) -> bool {
        self.edit_merges(move |library| library.unmerge_songs(&filenames), cx)
    }

    /// Makes shuffle always pick `filename` out of its group, or any version for `None`.
    pub fn prefer_version(
        &mut self,
        group: String,
        filename: Option<String>,
        cx: &mut Context<Self>,
    ) {
        self.edit_merges(
            move |library| library.set_preferred_version(&group, filename.as_deref()),
            cx,
        );
    }

    fn edit_merges(
        &mut self,
        edit: impl FnOnce(&mut Library) -> Result<(), String> + Send + 'static,
        cx: &mut Context<Self>,
    ) -> bool {
        self.write_library(
            labels::MERGE_ERROR,
            move |library| {
                edit(library)?;
                library.merge_groups()
            },
            |app, merges, _| app.saved.set_merges(merges),
            cx,
        )
    }
}
