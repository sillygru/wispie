use std::{
    collections::{HashMap, HashSet},
    path::{Path, PathBuf},
};

use url::Url;
#[cfg(target_os = "macos")]
use wispie_core::{LIBRARY_DATA_FILE, LIBRARY_STATS_FILE};
use wispie_core::{
    Library, LibraryList, LibraryTrack, browse_audio_folder, browse_audio_folder_excluding,
};

use crate::settings::Settings;

pub struct Playlist {
    pub id: String,
    pub name: String,
    pub tracks: Vec<usize>,
}

pub struct MusicFolder {
    pub path: PathBuf,
    pub tracks: Vec<usize>,
    pub error: Option<String>,
}

#[derive(Default)]
pub struct Catalog {
    pub tracks: Vec<LibraryTrack>,
    pub playlists: Vec<Playlist>,
    pub favorites: Vec<usize>,
    pub folders: Vec<MusicFolder>,
    search_text: Vec<String>,
}

impl Catalog {
    pub fn open(directory: &Path, settings: &Settings) -> Result<Self, String> {
        let library = Library::open_local(directory)?;
        let hidden: HashSet<_> = library
            .filenames(LibraryList::Hidden)?
            .into_iter()
            .collect();
        let mut tracks = library.tracks()?;
        tracks.retain(|track| !hidden.contains(&track.filename));
        let mut names: HashSet<_> = tracks.iter().map(|track| track.filename.clone()).collect();
        let mut paths = HashSet::new();
        let excluded = settings.excluded_folders();
        let folders: Vec<_> = settings
            .music_folders()
            .filter(|path| paths.insert(path.clone()))
            .map(|path| {
                let result = browse_audio_folder_excluding(&path, &excluded).map(|scanned| {
                    let mut filenames = Vec::new();
                    for track in scanned {
                        if hidden.contains(&track.filename) {
                            continue;
                        }
                        filenames.push(track.filename.clone());
                        if names.insert(track.filename.clone()) {
                            tracks.push(track);
                        }
                    }
                    filenames
                });
                (path, result)
            })
            .collect();
        let mut catalog = Self::from_tracks(tracks);
        let by_name: HashMap<_, _> = catalog
            .tracks
            .iter()
            .enumerate()
            .map(|(index, track)| (track.filename.as_str(), index))
            .collect();
        let favorites: HashSet<_> = library
            .filenames(LibraryList::Favorites)?
            .into_iter()
            .collect();
        catalog.favorites = catalog
            .tracks
            .iter()
            .enumerate()
            .filter_map(|(index, track)| favorites.contains(&track.filename).then_some(index))
            .collect();
        catalog.playlists = library
            .playlists()?
            .into_iter()
            .map(|playlist| Playlist {
                id: playlist.id,
                name: playlist.name,
                tracks: playlist
                    .songs
                    .iter()
                    .filter_map(|song| by_name.get(song.song_filename.as_str()).copied())
                    .collect(),
            })
            .collect();
        catalog.folders = folders
            .into_iter()
            .map(|(path, result)| {
                let (mut tracks, error) = match result {
                    Ok(filenames) => (
                        filenames
                            .iter()
                            .filter_map(|name| by_name.get(name.as_str()).copied())
                            .collect::<Vec<_>>(),
                        None,
                    ),
                    Err(error) => (Vec::new(), Some(error)),
                };
                tracks.sort_unstable();
                MusicFolder {
                    path,
                    tracks,
                    error,
                }
            })
            .collect();
        Ok(catalog)
    }

    pub fn folder(path: &Path) -> Result<Self, String> {
        browse_audio_folder(path).map(Self::from_tracks)
    }

    fn from_tracks(mut tracks: Vec<LibraryTrack>) -> Self {
        tracks.sort_by_cached_key(|track| (title(track).to_lowercase(), track.filename.clone()));
        let search_text = tracks
            .iter()
            .map(|track| {
                format!(
                    "{} {} {} {}",
                    track.title, track.artist, track.album, track.filename
                )
                .to_lowercase()
            })
            .collect();
        Self {
            tracks,
            search_text,
            ..Self::default()
        }
    }

    pub fn matches(&self, index: usize, tokens: &[&str]) -> bool {
        tokens
            .iter()
            .all(|token| self.search_text[index].contains(token))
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
