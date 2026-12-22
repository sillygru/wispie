//! Picking several songs in a list to act on them together.

use std::collections::HashSet;

use gpui::{Context, Modifiers, Window};
use wispie_core::LibraryTrack;

use crate::{Desktop, Page};

/// Songs are held by path, since a browsed folder can hold one filename twice.
#[derive(Default)]
pub struct Selection {
    paths: HashSet<String>,
    /// The row a shift-click selects from.
    anchor: Option<String>,
}

impl Selection {
    pub fn is_empty(&self) -> bool {
        self.paths.is_empty()
    }

    pub fn len(&self) -> usize {
        self.paths.len()
    }

    pub fn contains(&self, track: &LibraryTrack) -> bool {
        self.paths.contains(&track.path)
    }
}

impl Desktop {
    /// Whether the page is a list of songs, which is where they can be selected.
    pub fn lists_tracks(&self) -> bool {
        match self.page {
            Page::Library
            | Page::Album(_)
            | Page::Artist(_)
            | Page::Favorites
            | Page::Playlist(_)
            | Page::MusicFolder(_)
            | Page::Folder => !self.lyrics_open,
            Page::Home
            | Page::Albums
            | Page::Artists
            | Page::Settings
            | Page::Stats
            | Page::History
            | Page::Merged => false,
        }
    }

    /// Whether a click picks a row instead of doing what it otherwise would.
    pub fn click_selects(&self, modifiers: Modifiers) -> bool {
        !self.selection.is_empty() || modifiers.shift || modifiers.secondary()
    }

    pub fn press_row(
        &mut self,
        index: usize,
        modifiers: Modifiers,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        if !self.click_selects(modifiers) {
            self.play_visible(index, window, cx);
        } else if modifiers.shift {
            self.select_through(index, cx);
        } else if let Some(path) = self.visible_path(index) {
            if !self.selection.paths.remove(&path) {
                self.selection.paths.insert(path.clone());
            }
            self.selection.anchor = Some(path);
            cx.notify();
        }
    }

    /// Selects every row between the last one picked and `index`.
    fn select_through(&mut self, index: usize, cx: &mut Context<Self>) {
        let anchor = self
            .selection
            .anchor
            .as_ref()
            .and_then(|anchor| {
                let tracks = &self.catalog().tracks;
                self.visible
                    .iter()
                    .position(|hit| &tracks[hit.index].path == anchor)
            })
            .unwrap_or(index);
        let paths: Vec<_> = (anchor.min(index)..=anchor.max(index))
            .filter_map(|index| self.visible_path(index))
            .collect();
        self.selection.paths.extend(paths);
        if self.selection.anchor.is_none() {
            self.selection.anchor = self.visible_path(index);
        }
        cx.notify();
    }

    fn visible_path(&self, index: usize) -> Option<String> {
        let hit = self.visible.get(index)?;
        Some(self.catalog().tracks[hit.index].path.clone())
    }

    pub fn select_track(&mut self, path: String, cx: &mut Context<Self>) {
        self.selection.paths.insert(path.clone());
        self.selection.anchor = Some(path);
        cx.notify();
    }

    /// Adds every row on screen, so searches can be picked one after another.
    pub fn select_all(&mut self, cx: &mut Context<Self>) {
        if !self.lists_tracks() {
            return;
        }
        let paths: Vec<_> = (0..self.visible.len())
            .filter_map(|index| self.visible_path(index))
            .collect();
        self.selection.paths.extend(paths);
        cx.notify();
    }

    /// Returns whether anything was selected.
    pub fn clear_selection(&mut self, cx: &mut Context<Self>) -> bool {
        let selected = !self.selection.is_empty();
        self.selection = Selection::default();
        if selected {
            cx.notify();
        }
        selected
    }

    /// The selected songs in the page's order, including any a search now hides.
    pub fn selected_tracks(&self) -> Vec<LibraryTrack> {
        let tracks = &self.catalog().tracks;
        self.search_scope
            .iter()
            .map(|&index| &tracks[index])
            .filter(|track| self.selection.contains(track))
            .cloned()
            .collect()
    }

    /// Lets go of songs that have left the page, such as deleted ones.
    pub fn prune_selection(&mut self) {
        if self.selection.is_empty() {
            return;
        }
        let paths = self
            .selected_tracks()
            .into_iter()
            .map(|track| track.path)
            .collect();
        self.selection.paths = paths;
    }
}
