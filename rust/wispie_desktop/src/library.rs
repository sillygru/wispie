use std::{
    collections::{BTreeMap, HashMap, HashSet},
    path::{Path, PathBuf},
    sync::Arc,
};

use url::Url;
#[cfg(target_os = "macos")]
use wispie_core::{LIBRARY_DATA_FILE, LIBRARY_STATS_FILE};
use wispie_core::{
    Library, LibraryList, LibraryPlaylist, LibrarySearchIndex, LibraryTrack, browse_audio_folder,
    browse_audio_folder_with_directories,
};

use crate::settings::Settings;

pub struct Playlist {
    pub id: String,
    pub name: String,
    pub tracks: Vec<usize>,
    pub editable: bool,
}

#[derive(Default)]
pub struct MusicFolder {
    pub children: Vec<PathBuf>,
    pub tracks: Vec<usize>,
    pub error: Option<String>,
}

#[derive(Default)]
pub struct Catalog {
    pub tracks: Arc<[LibraryTrack]>,
    pub all_tracks: Vec<usize>,
    pub playlists: Vec<Playlist>,
    pub favorites: HashSet<String>,
    pub suggest_less: HashSet<String>,
    pub hidden: HashSet<String>,
    pub merged: HashMap<String, String>,
    pub folder_roots: Vec<PathBuf>,
    pub folders: BTreeMap<PathBuf, MusicFolder>,
    pub search: Arc<LibrarySearchIndex>,
}

impl Catalog {
    pub fn open(directory: &Path, settings: &Settings) -> Result<Self, String> {
        let mut library = Library::open_local(directory)?;
        let excluded = settings.excluded_folders();
        let is_excluded = |path: &Path| excluded.iter().any(|folder| path.starts_with(folder));
        let mut tracks = library.tracks()?;
        tracks.retain(|track| !local_path(&track.path).is_some_and(|path| is_excluded(&path)));
        let mut track_paths: HashSet<_> = tracks
            .iter()
            .filter_map(|track| local_path(&track.path))
            .collect();
        let mut folders = BTreeMap::<PathBuf, MusicFolder>::new();
        let mut seen_roots = HashSet::new();
        let mut roots = Vec::new();
        for root in settings.music_folders() {
            if is_excluded(&root) || !seen_roots.insert(root.clone()) {
                continue;
            }
            let mut directories = Vec::new();
            let result = browse_audio_folder_with_directories(&root, &excluded, |path| {
                directories.push(path.to_path_buf());
            });
            let folder = folders.entry(root.clone()).or_default();
            roots.push(root);
            match result {
                Ok(scanned) => {
                    tracks.extend(scanned.into_iter().filter(|track| {
                        local_path(&track.path).is_some_and(|path| track_paths.insert(path))
                    }));
                    for directory in directories {
                        folders.entry(directory).or_default();
                    }
                }
                Err(error) => folder.error = Some(error),
            }
        }
        let complete = !roots.is_empty() && folders.values().all(|folder| folder.error.is_none());
        let mut files = HashMap::new();
        for track in &tracks {
            if let Some(path) = local_path(&track.path).filter(|path| path.is_file()) {
                files
                    .entry(track.filename.clone())
                    .or_insert_with(|| path.to_string_lossy().into_owned());
            }
        }
        library.reconcile_song_identity(files.into_iter().collect(), complete)?;
        let hidden: HashSet<_> = library
            .filenames(LibraryList::Hidden)?
            .into_iter()
            .collect();
        tracks.retain(|track| {
            !hidden.contains(&track.filename)
                && local_path(&track.path).is_none_or(|path| path.is_file())
        });
        let mut catalog = Self::from_tracks(tracks, Some(directory));
        catalog.favorites = library
            .filenames(LibraryList::Favorites)?
            .into_iter()
            .collect();
        catalog.suggest_less = library
            .filenames(LibraryList::SuggestLess)?
            .into_iter()
            .collect();
        catalog.hidden = hidden;
        catalog.merged = library.merged_memberships()?;
        catalog.set_playlists(library.playlists()?);
        let paths: Vec<_> = folders.keys().cloned().collect();
        for path in paths {
            if let Some(parent) = path.parent().and_then(|parent| folders.get_mut(parent)) {
                parent.children.push(path);
            }
        }
        for (index, track) in catalog.tracks.iter().enumerate() {
            if let Some(path) = local_path(&track.path) {
                for parent in path.ancestors().skip(1) {
                    if let Some(folder) = folders.get_mut(parent) {
                        folder.tracks.push(index);
                    }
                }
            }
        }
        for folder in folders.values_mut() {
            let mut names = HashSet::new();
            folder
                .tracks
                .retain(|&index| names.insert(catalog.tracks[index].filename.as_str()));
        }
        catalog.folder_roots = roots;
        catalog.folders = folders;
        Ok(catalog)
    }

    pub fn set_playlists(&mut self, playlists: Vec<LibraryPlaylist>) {
        let by_name: HashMap<_, _> = self
            .all_tracks
            .iter()
            .map(|&index| (self.tracks[index].filename.as_str(), index))
            .collect();
        self.playlists = playlists
            .into_iter()
            .map(|playlist| Playlist {
                id: playlist.id,
                name: playlist.name,
                editable: playlist.is_recommendation == 0,
                tracks: playlist
                    .songs
                    .iter()
                    .filter_map(|song| by_name.get(song.song_filename.as_str()).copied())
                    .collect(),
            })
            .collect();
    }

    pub fn remove_track(&mut self, filename: &str) {
        let keep = |index: &usize| self.tracks[*index].filename != filename;
        self.all_tracks.retain(keep);
        for playlist in &mut self.playlists {
            playlist.tracks.retain(keep);
        }
        for folder in self.folders.values_mut() {
            folder.tracks.retain(keep);
        }
    }

    pub fn folder(path: &Path) -> Result<Self, String> {
        browse_audio_folder(path).map(|tracks| Self::from_tracks(tracks, None))
    }

    fn from_tracks(tracks: Vec<LibraryTrack>, directory: Option<&Path>) -> Self {
        let mut names = HashSet::new();
        let mut tracks: Vec<_> = tracks
            .into_iter()
            .map(|track| {
                let first = names.insert(track.filename.clone());
                (track, first)
            })
            .collect();
        tracks
            .sort_by_cached_key(|(track, _)| (title(track).to_lowercase(), track.filename.clone()));
        let all_tracks = tracks
            .iter()
            .enumerate()
            .filter_map(|(index, (_, first))| first.then_some(index))
            .collect();
        let tracks: Vec<_> = tracks.into_iter().map(|(track, _)| track).collect();
        let search = Arc::new(LibrarySearchIndex::new(&tracks, directory, local_path));
        Self {
            tracks: tracks.into(),
            all_tracks,
            search,
            ..Self::default()
        }
    }

    pub fn is_favorite(&self, index: usize) -> bool {
        self.favorites.contains(&self.tracks[index].filename)
    }
}

pub fn library_directory() -> Result<PathBuf, String> {
    #[cfg(target_os = "linux")]
    let documents = dirs::document_dir().or_else(dirs::home_dir);
    #[cfg(not(target_os = "linux"))]
    let documents = dirs::document_dir();
    let standard = documents.map(|dir| dir.join("wispie"));

    #[cfg(target_os = "macos")]
    if let Some(home) = dirs::home_dir() {
        let sandbox = home.join("Library/Containers/com.sillygru.wispie/Data/Documents/wispie");
        if db_exists(&sandbox.join(LIBRARY_DATA_FILE))? {
            return Ok(sandbox);
        }
        if db_exists(&sandbox.join(LIBRARY_STATS_FILE))? {
            let standard_has_data = standard
                .as_ref()
                .map(|dir| db_exists(&dir.join(LIBRARY_DATA_FILE)))
                .transpose()?
                .unwrap_or(false);
            if !standard_has_data {
                return Ok(sandbox);
            }
        }
    }

    standard.ok_or_else(|| crate::labels::DOCUMENTS_UNAVAILABLE.to_owned())
}

#[cfg(target_os = "macos")]
fn db_exists(path: &Path) -> Result<bool, String> {
    path.try_exists()
        .map_err(|error| format!("{}: {error}", path.display()))
}

pub fn local_path(value: &str) -> Option<PathBuf> {
    if value.starts_with("file:") {
        return Url::parse(value).ok()?.to_file_path().ok();
    }
    (!value.is_empty() && !value.contains("://")).then(|| PathBuf::from(value))
}

pub fn title(track: &LibraryTrack) -> &str {
    if track.title.trim().is_empty() {
        &track.filename
    } else {
        &track.title
    }
}
