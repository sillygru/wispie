//! Which files are left out of the library, by the settings both clients share.

use std::path::Path;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct LibraryFilter {
    pub include_videos: bool,
    pub min_file_size: u64,
    pub min_duration_ms: i64,
}

impl Default for LibraryFilter {
    fn default() -> Self {
        Self {
            include_videos: true,
            min_file_size: 0,
            min_duration_ms: 0,
        }
    }
}

impl LibraryFilter {
    /// A song whose length is not known yet is kept, as a scan keeps it.
    pub fn allows(&self, path: &Path, file_size: u64, duration_ms: Option<i64>) -> bool {
        (self.include_videos || !crate::formats::is_video_path(path))
            && file_size >= self.min_file_size
            && duration_ms.is_none_or(|ms| ms >= self.min_duration_ms)
    }
}
