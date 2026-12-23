use std::{
    fs::{self, OpenOptions},
    path::{Path, PathBuf},
};

use rusqlite::params;

use super::{local_timestamp, Library, LibraryTrack};
use crate::{
    cover, file_workflow, hlc, lyrics_files,
    meta::{self, TagEdit},
    scan::mtime_secs,
    song_edit::{CoverEdit, SongEdit, SongEditError},
};

const UNKNOWN_ARTIST: &str = "Unknown Artist";
const UNKNOWN_ALBUM: &str = "Unknown Album";

impl Library {
    /// Writes an edit to a song's file and carries it into the library.
    ///
    /// Tags go to a hidden copy first and the copy replaces the file in one step, so a failure
    /// leaves the file as it was and a player keeps reading the version it has open.
    pub fn edit_song(
        &mut self,
        track: &LibraryTrack,
        path: &Path,
        edit: &SongEdit,
    ) -> Result<LibraryTrack, SongEditError> {
        let tags = edit.tag_edit()?;
        let filename = edit.filename(path)?;
        let renamed = path.file_name().and_then(|name| name.to_str()) != Some(&filename);
        let target = path.with_file_name(&filename);
        if renamed {
            self.check_name_free(path, &target, &track.filename, &filename)?;
        }

        let image = match &edit.cover {
            CoverEdit::Replace(image) => Some(image.as_slice()),
            _ => None,
        };
        let cover_changed = !matches!(edit.cover, CoverEdit::Keep);
        let date_changed = tags.extra.date.is_some();
        if !tags.is_empty() || cover_changed {
            let staged = stage(path, tags, image)?;
            if let Err(error) = fs::rename(&staged, path) {
                discard(&staged);
                return Err(error.to_string().into());
            }
        } else if !renamed {
            return Ok(track.clone());
        }

        // The rename comes last, so a failed one leaves the file and its row agreeing.
        let mut updated = track.clone();
        let read = meta::read_tags(path, false)?;
        updated.title = read.title.unwrap_or_else(|| {
            target
                .file_stem()
                .unwrap_or_default()
                .to_string_lossy()
                .into_owned()
        });
        updated.artist = read.artist.unwrap_or_else(|| UNKNOWN_ARTIST.into());
        updated.album = read.album.unwrap_or_else(|| UNKNOWN_ALBUM.into());
        updated.genres = read.genres;
        let mut mtime = fs::metadata(path).ok().as_ref().and_then(mtime_secs);
        if cover_changed {
            let covers = self.covers_directory(track)?;
            if let Some(covers) = &covers {
                // Covers cached under the filename would win over the new picture.
                for cached in cover::cover_candidate_paths(covers, &track.filename) {
                    let _ = fs::remove_file(cached);
                }
            }
            updated.cover = image
                .zip(covers)
                .and_then(|(image, covers)| cover::save_optimized_cover(image, &covers, None).ok());
            if image.is_some() && updated.cover.is_none() {
                // An unknown time makes the next scan read the picture from the file.
                mtime = None;
            }
        }
        self.data
            .execute(
                "UPDATE song SET title = ?2, artist = ?3, album = ?4, genres = ?5, cover_url = ?6,
                 mtime = ?7, song_date_epoch_sec = CASE WHEN ?9 THEN ?8
                     ELSE COALESCE(song_date_epoch_sec, ?8) END
                 WHERE filename = ?1",
                params![
                    track.filename,
                    updated.title,
                    updated.artist,
                    updated.album,
                    serde_json::json!(updated.genres).to_string(),
                    updated.cover,
                    mtime,
                    read.year.and_then(meta::year_start_epoch_sec),
                    date_changed,
                ],
            )
            .map_err(|error| error.to_string())?;
        if renamed {
            self.rename_song(path, &track.filename, &filename)?;
            updated.path = Path::new(&track.path)
                .with_file_name(&filename)
                .to_string_lossy()
                .into_owned();
            updated.filename = filename;
        }
        Ok(updated)
    }

    /// Filenames identify songs across every folder, so a clash anywhere mixes up their data.
    fn check_name_free(
        &self,
        path: &Path,
        target: &Path,
        from: &str,
        to: &str,
    ) -> Result<(), SongEditError> {
        // On a case-insensitive volume a change of case finds the file itself.
        let case_only =
            path.to_string_lossy().to_lowercase() == target.to_string_lossy().to_lowercase();
        let known: bool = self
            .data
            .query_row(
                "SELECT EXISTS (SELECT 1 FROM song WHERE filename = ?1 AND filename <> ?2)",
                [to, from],
                |row| row.get(0),
            )
            .map_err(|error| error.to_string())?;
        if known || (!case_only && target.exists()) {
            return Err(SongEditError::FilenameTaken);
        }
        Ok(())
    }

    fn rename_song(&mut self, path: &Path, from: &str, to: &str) -> Result<(), String> {
        let sidecars = path
            .parent()
            .map(|folder| lyrics_files::index_directories([folder]))
            .and_then(|index| lyrics_files::lookup(&index, from).map(<[PathBuf]>::to_vec))
            .unwrap_or_default();
        let target = path.with_file_name(to);
        file_workflow::move_song(path, to)?;
        if let Err(error) = self.apply_renames(&[(from, to)], hlc::now(), local_timestamp()) {
            let _ = fs::rename(&target, path);
            return Err(error);
        }
        file_workflow::rename_sidecars(&target, &sidecars);
        Ok(())
    }

    /// Where extracted covers are kept, judged by the covers the library already has.
    fn covers_directory(&self, track: &LibraryTrack) -> Result<Option<PathBuf>, String> {
        let folder_of = |cover: &str| {
            let path = Path::new(cover);
            path.file_name()?
                .to_str()?
                .starts_with("c_")
                .then_some(())?;
            path.parent()
                .filter(|folder| folder.is_dir())
                .map(Path::to_owned)
        };
        if let Some(folder) = track.cover.as_deref().and_then(folder_of) {
            return Ok(Some(folder));
        }
        let mut statement = self
            .data
            .prepare(r"SELECT cover_url FROM song WHERE cover_url LIKE '%c\_%' ESCAPE '\' LIMIT 64")
            .map_err(|error| error.to_string())?;
        let covers = statement
            .query_map([], |row| row.get::<_, String>(0))
            .map_err(|error| error.to_string())?;
        let found = covers.flatten().find_map(|cover| folder_of(&cover));
        Ok(found)
    }
}

/// An edited copy beside the song, under a hidden name no scan picks up.
fn stage(path: &Path, tags: TagEdit, image: Option<&[u8]>) -> Result<PathBuf, String> {
    let mut random = [0; 8];
    getrandom::getrandom(&mut random).map_err(|error| error.to_string())?;
    let extension = path.extension().unwrap_or_default().to_string_lossy();
    let staged = path.with_file_name(format!(
        ".wispie-{:016x}.{extension}",
        u64::from_le_bytes(random)
    ));
    let write = || {
        fs::copy(path, &staged).map_err(|error| error.to_string())?;
        meta::edit_tags(&staged, tags, image)?;
        let length = |path: &Path| meta::read_tags(path, false).map(|tags| tags.duration_secs);
        if length(path)?.is_some() && length(&staged)?.is_none() {
            return Err("the edited copy has no audio".to_owned());
        }
        OpenOptions::new()
            .write(true)
            .open(&staged)
            .and_then(|file| file.sync_all())
            .map_err(|error| error.to_string())
    };
    if let Err(error) = write() {
        discard(&staged);
        return Err(error);
    }
    Ok(staged)
}

fn discard(staged: &Path) {
    let _ = fs::remove_file(staged);
}
