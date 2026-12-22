use std::{
    collections::{BTreeMap, HashMap, HashSet},
    path::{Path, PathBuf},
    sync::Arc,
};

use url::Url;
#[cfg(target_os = "macos")]
use wispie_core::{LIBRARY_DATA_FILE, LIBRARY_STATS_FILE};
use wispie_core::{
    Library, LibraryList, LibraryPlaylist, LibrarySearchIndex, LibraryTrack, MergeGroup,
    browse_audio_folder, browse_audio_folder_with_directories,
};

use crate::settings::Settings;

pub struct Playlist {
    pub id: String,
    pub name: String,
    pub tracks: Vec<usize>,
    pub editable: bool,
}

pub struct Album {
    pub key: String,
    pub title: String,
    pub artist: String,
    pub tracks: Vec<usize>,
    pub duration_ms: i64,
}

pub struct Artist {
    pub key: String,
    pub name: String,
    pub tracks: Vec<usize>,
    pub albums: Vec<usize>,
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
    pub merges: Vec<MergeGroup>,
    /// The group of every merged filename.
    pub merged: HashMap<String, String>,
    pub folder_roots: Vec<PathBuf>,
    pub folders: BTreeMap<PathBuf, MusicFolder>,
    pub search: Arc<LibrarySearchIndex>,
    pub albums: Vec<Album>,
    pub artists: Vec<Artist>,
    album_by_path: HashMap<String, usize>,
}

impl Catalog {
    pub fn open(directory: &Path, settings: &Settings) -> Result<Self, String> {
        let mut library = Library::open_local(directory)?;
        let filter = settings.library_filter();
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
            let result = browse_audio_folder_with_directories(
                &root,
                &excluded,
                filter.include_videos,
                |path| directories.push(path.to_path_buf()),
                |path| track_paths.contains(path),
            );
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
        let mut left_out = HashSet::new();
        for track in &tracks {
            let Some(path) = local_path(&track.path) else {
                continue;
            };
            let Some(size) = path
                .metadata()
                .ok()
                .filter(|metadata| metadata.is_file())
                .map(|metadata| metadata.len())
            else {
                left_out.insert(track.path.clone());
                continue;
            };
            // A filtered file still exists, so it keeps its identity and its listening data.
            if !filter.allows(&path, size, track.duration_ms) {
                left_out.insert(track.path.clone());
            }
            files
                .entry(track.filename.clone())
                .or_insert_with(|| path.to_string_lossy().into_owned());
        }
        library.reconcile_song_identity(files.into_iter().collect(), complete)?;
        let hidden: HashSet<_> = library
            .filenames(LibraryList::Hidden)?
            .into_iter()
            .collect();
        tracks.retain(|track| !hidden.contains(&track.filename) && !left_out.contains(&track.path));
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
        catalog.set_merges(library.merge_groups()?);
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

    pub fn set_merges(&mut self, merges: Vec<MergeGroup>) {
        self.merged = merges
            .iter()
            .flat_map(|group| {
                group
                    .filenames
                    .iter()
                    .map(|filename| (filename.clone(), group.id.clone()))
            })
            .collect();
        self.merges = merges;
    }

    /// The versions of a song, itself included.
    pub fn versions(&self, filename: &str) -> Option<&MergeGroup> {
        let id = self.merged.get(filename)?;
        self.merges.iter().find(|group| &group.id == id)
    }

    pub fn remove_tracks(&mut self, filenames: &HashSet<String>) {
        let keep = |index: &usize| !filenames.contains(&self.tracks[*index].filename);
        self.all_tracks.retain(keep);
        for playlist in &mut self.playlists {
            playlist.tracks.retain(keep);
        }
        for folder in self.folders.values_mut() {
            folder.tracks.retain(keep);
        }
        self.index_collections();
    }

    /// Groups the library into albums and artists. An album is its name within one
    /// folder, so two unrelated "Greatest Hits" never merge into one.
    fn index_collections(&mut self) {
        let mut albums: HashMap<String, Album> = HashMap::new();
        for &index in &self.all_tracks {
            let track = &self.tracks[index];
            let name = track.album.trim();
            if name.is_empty() {
                continue;
            }
            let folder = local_path(&track.path)
                .and_then(|path| path.parent().map(Path::to_path_buf))
                .unwrap_or_default();
            let key = format!("{}\u{1f}{}", name.to_lowercase(), folder.display());
            let album = albums.entry(key.clone()).or_insert_with(|| Album {
                key,
                title: name.to_owned(),
                artist: String::new(),
                tracks: Vec::new(),
                duration_ms: 0,
            });
            album.tracks.push(index);
            album.duration_ms += track.duration_ms.unwrap_or(0).max(0);
        }
        let mut albums: Vec<Album> = albums.into_values().collect();
        for album in &mut albums {
            // File order follows track numbers in nearly every ripped or bought album.
            album
                .tracks
                .sort_by(|&a, &b| self.tracks[a].path.cmp(&self.tracks[b].path));
            let mut counts: HashMap<&str, usize> = HashMap::new();
            for &index in &album.tracks {
                let artist = self.tracks[index].artist.trim();
                if !artist.is_empty() {
                    *counts.entry(artist).or_default() += 1;
                }
            }
            album.artist = counts
                .into_iter()
                .max_by(|a, b| a.1.cmp(&b.1).then(b.0.cmp(a.0)))
                .map(|(artist, _)| artist.to_owned())
                .unwrap_or_default();
        }
        albums
            .sort_by_cached_key(|album| (album.title.to_lowercase(), album.artist.to_lowercase()));

        let mut artists: HashMap<String, Artist> = HashMap::new();
        for &index in &self.all_tracks {
            let name = self.tracks[index].artist.trim();
            if name.is_empty() {
                continue;
            }
            let key = name.to_lowercase();
            artists
                .entry(key.clone())
                .or_insert_with(|| Artist {
                    key,
                    name: name.to_owned(),
                    tracks: Vec::new(),
                    albums: Vec::new(),
                })
                .tracks
                .push(index);
        }
        for (position, album) in albums.iter().enumerate() {
            let mut seen = HashSet::new();
            for &index in &album.tracks {
                let key = self.tracks[index].artist.trim().to_lowercase();
                if seen.insert(key.clone())
                    && let Some(artist) = artists.get_mut(&key)
                {
                    artist.albums.push(position);
                }
            }
        }
        let mut artists: Vec<Artist> = artists.into_values().collect();
        artists.sort_by_cached_key(|artist| artist.name.to_lowercase());
        let tracks = &self.tracks;
        let album_by_path = albums
            .iter()
            .enumerate()
            .flat_map(|(position, album)| {
                album
                    .tracks
                    .iter()
                    .map(move |&index| (tracks[index].path.clone(), position))
            })
            .collect();
        self.album_by_path = album_by_path;
        self.albums = albums;
        self.artists = artists;
    }

    pub fn album(&self, key: &str) -> Option<&Album> {
        self.albums.iter().find(|album| album.key == key)
    }

    pub fn artist(&self, key: &str) -> Option<&Artist> {
        self.artists.iter().find(|artist| artist.key == key)
    }

    /// The album a track belongs to, for links from rows and the transport.
    pub fn album_of(&self, track: &LibraryTrack) -> Option<&Album> {
        self.albums.get(*self.album_by_path.get(&track.path)?)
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
        let mut catalog = Self {
            tracks: tracks.into(),
            all_tracks,
            search,
            ..Self::default()
        };
        catalog.index_collections();
        catalog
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
