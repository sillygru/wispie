use std::{
    collections::{BTreeMap, HashMap, HashSet},
    path::{Path, PathBuf},
    sync::Arc,
};

use gpui::{App, Asset, RenderImage};
use url::Url;
#[cfg(target_os = "macos")]
use wispie_core::{LIBRARY_DATA_FILE, LIBRARY_STATS_FILE};
use wispie_core::{
    Library, LibraryList, LibraryTrack, browse_audio_folder, browse_audio_folder_with_directories,
    load_cover_thumbnail,
};

use crate::settings::{APP_ID, Settings};

pub struct TrackArtwork;

pub type ArtworkSource = (String, Option<String>);

impl TrackArtwork {
    pub fn source(track: &LibraryTrack) -> ArtworkSource {
        (track.path.clone(), track.cover.clone())
    }
}

impl Asset for TrackArtwork {
    type Source = ArtworkSource;
    type Output = Option<Arc<RenderImage>>;

    #[allow(
        clippy::manual_async_fn,
        reason = "The future must not capture the GPUI app"
    )]
    fn load(
        (track, cover): Self::Source,
        _: &mut App,
    ) -> impl Future<Output = Self::Output> + Send + 'static {
        async move {
            let track = local_path(&track);
            let cover = cover.as_deref().and_then(local_path);
            let cache = dirs::cache_dir().map(|directory| directory.join(APP_ID));
            let mut pixels =
                load_cover_thumbnail(track.as_deref(), cover.as_deref(), cache.as_deref(), 384)?;
            for pixel in pixels.pixels_mut() {
                pixel.0.swap(0, 2);
            }
            Some(Arc::new(RenderImage::new([image::Frame::new(pixels)])))
        }
    }
}

pub struct Playlist {
    pub id: String,
    pub name: String,
    pub tracks: Vec<usize>,
}

#[derive(Default)]
pub struct MusicFolder {
    pub children: Vec<PathBuf>,
    pub tracks: Vec<usize>,
    pub error: Option<String>,
}

#[derive(Default)]
pub struct Catalog {
    pub tracks: Vec<LibraryTrack>,
    pub all_tracks: Vec<usize>,
    pub playlists: Vec<Playlist>,
    pub favorites: HashSet<String>,
    pub folder_roots: Vec<PathBuf>,
    pub folders: BTreeMap<PathBuf, MusicFolder>,
    search_text: Vec<String>,
}

impl Catalog {
    pub fn open(directory: &Path, settings: &Settings) -> Result<Self, String> {
        let library = Library::open_local(directory)?;
        let hidden: HashSet<_> = library
            .filenames(LibraryList::Hidden)?
            .into_iter()
            .collect();
        let excluded = settings.excluded_folders();
        let is_excluded = |path: &Path| excluded.iter().any(|folder| path.starts_with(folder));
        let mut tracks = library.tracks()?;
        tracks.retain(|track| {
            !hidden.contains(&track.filename)
                && !local_path(&track.path).is_some_and(|path| is_excluded(&path))
        });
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
                        !hidden.contains(&track.filename)
                            && local_path(&track.path).is_some_and(|path| track_paths.insert(path))
                    }));
                    for directory in directories {
                        folders.entry(directory).or_default();
                    }
                }
                Err(error) => folder.error = Some(error),
            }
        }
        let mut catalog = Self::from_tracks(tracks);
        let by_name: HashMap<_, _> = catalog
            .all_tracks
            .iter()
            .map(|&index| (catalog.tracks[index].filename.as_str(), index))
            .collect();
        catalog.favorites = library
            .filenames(LibraryList::Favorites)?
            .into_iter()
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

    pub fn folder(path: &Path) -> Result<Self, String> {
        browse_audio_folder(path).map(Self::from_tracks)
    }

    fn from_tracks(tracks: Vec<LibraryTrack>) -> Self {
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
            all_tracks,
            search_text,
            ..Self::default()
        }
    }

    pub fn matches(&self, index: usize, tokens: &[&str]) -> bool {
        tokens
            .iter()
            .all(|token| self.search_text[index].contains(token))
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
