use std::{
    collections::{HashMap, HashSet},
    fs,
    io::{ErrorKind, Write},
    path::Path,
    time::Duration,
};

use serde_json::{json, Value};

use crate::{
    file_workflow::atomic_write,
    queue_ops::{
        plan_jump, plan_move_upcoming_to_top, plan_play_next, plan_reorder, restore_cursor,
    },
    LibraryTrack,
};

const DESKTOP_SESSION: &str = "desktop_playback_state.json";
const FLUTTER_SESSION: &str = "playback_state.json";

pub struct RestoredQueue {
    pub tracks: Vec<LibraryTrack>,
    pub index: usize,
    pub position: Duration,
    pub smart_shuffle: bool,
    /// The queue-history entry this queue was saved under.
    pub snapshot_id: Option<String>,
}

pub fn restore_local_queue(
    directory: &Path,
    library: &[LibraryTrack],
    playable: impl Fn(&str) -> bool,
) -> Result<Option<RestoredQueue>, String> {
    let bytes = match fs::read(directory.join(DESKTOP_SESSION)) {
        Err(error) if error.kind() == ErrorKind::NotFound => {
            fs::read(directory.join(FLUTTER_SESSION))
        }
        result => result,
    };
    let state: Value = match bytes {
        Ok(bytes) => serde_json::from_slice(&bytes).map_err(|error| error.to_string())?,
        Err(error) if error.kind() == ErrorKind::NotFound => return Ok(None),
        Err(error) => return Err(error.to_string()),
    };
    let entries = state["last_effective_queue"]
        .as_array()
        .or_else(|| state["last_original_queue"].as_array());
    let by_path: HashMap<_, _> = library
        .iter()
        .map(|track| (track.path.as_str(), track))
        .collect();
    let by_filename: HashMap<_, _> = library
        .iter()
        .rev()
        .map(|track| (track.filename.as_str(), track))
        .collect();
    let saved_id = state["last_queue_id"].as_str().filter(|id| !id.is_empty());
    let mut current_id = None;
    let mut ids = Vec::new();
    let mut names = Vec::new();
    let mut surviving = Vec::new();
    let mut tracks = Vec::new();
    let mut paths = HashMap::new();
    for (index, entry) in entries.into_iter().flatten().enumerate() {
        let song = &entry["song"];
        let Some(filename) = song["filename"].as_str().filter(|name| !name.is_empty()) else {
            continue;
        };
        // The cursor is keyed per entry, including repeated filenames and malformed IDs.
        let id = index.to_string();
        if current_id.is_none() && saved_id.is_some() && entry["queueId"].as_str() == saved_id {
            current_id = Some(id.clone());
        }
        ids.push(id.clone());
        names.push(filename);
        if song["source"]
            .as_str()
            .is_some_and(|source| source != "local")
        {
            continue;
        }
        let text = |key: &str| song[key].as_str().unwrap_or_default();
        let fallback = || LibraryTrack {
            filename: filename.to_owned(),
            title: text("title").to_owned(),
            artist: text("artist").to_owned(),
            album: text("album").to_owned(),
            genres: song["genres"]
                .as_array()
                .into_iter()
                .flatten()
                .filter_map(|genre| genre.as_str().map(str::to_owned))
                .collect(),
            path: text("url").to_owned(),
            cover: song["cover_url"].as_str().map(str::to_owned),
            has_lyrics: song["has_lyrics"].as_bool().unwrap_or_default(),
            duration_ms: song["duration"]
                .as_f64()
                .filter(|value| *value > 0.0)
                .map(|value| (value * 1000.0).round() as i64),
        };
        let mut exists = |path: &str| {
            *paths
                .entry(path.to_owned())
                .or_insert_with(|| playable(path))
        };
        let saved_path = text("url");
        let track = if exists(saved_path) {
            by_path
                .get(saved_path)
                .filter(|track| track.filename == filename)
                .map_or_else(fallback, |&track| track.clone())
        } else if let Some(&track) = by_filename
            .get(filename)
            .filter(|track| exists(&track.path))
        {
            track.clone()
        } else {
            continue;
        };
        surviving.push(id);
        tracks.push(track);
    }
    if tracks.is_empty() {
        return Ok(None);
    }
    let cursor = restore_cursor(&json!({
        "queueIds": ids,
        "filenames": names,
        "survivingIds": surviving,
        "currentId": current_id,
        "currentFilename": state["last_song_filename"],
    }));
    let index = cursor["index"].as_u64().unwrap_or_default() as usize;
    let position = if cursor["resume"] == true {
        Duration::from_millis(state["last_position_ms"].as_u64().unwrap_or_default())
    } else {
        Duration::ZERO
    };
    Ok(Some(RestoredQueue {
        tracks,
        index,
        position,
        smart_shuffle: state["smart_shuffle"].as_bool().unwrap_or(false),
        snapshot_id: state["queue_snapshot_id"].as_str().map(str::to_owned),
    }))
}

pub fn queue_local_track(
    queue: &[LibraryTrack],
    current: Option<usize>,
    track: LibraryTrack,
    play_next: bool,
    merged: &HashMap<String, String>,
) -> Vec<LibraryTrack> {
    let mut queue = queue.to_vec();
    if !play_next {
        queue.push(track);
        return queue;
    }

    let names: Vec<_> = queue.iter().map(|track| &track.filename).collect();
    let siblings: Vec<_> = merged
        .get(&track.filename)
        .into_iter()
        .flat_map(|group| {
            names
                .iter()
                .filter(|&&name| merged.get(name) == Some(group))
        })
        .collect();
    let plan = plan_play_next(&json!({
        "queueIds": names,
        "filenames": names,
        "currentIndex": current.map_or(-1, |index| index as i64),
        "candidateFilename": track.filename,
        "mergedSiblings": siblings,
    }));
    if let Some(removed) = plan["remove"].as_array() {
        for index in removed.iter().filter_map(Value::as_u64) {
            queue.remove(index as usize);
        }
    }
    let track = match plan["from"].as_u64() {
        Some(index) => queue.remove(index as usize),
        None => track,
    };
    queue.insert(plan["to"].as_u64().unwrap_or_default() as usize, track);
    queue
}

/// Queues several tracks in their own order, by the same rules as `queue_local_track`: played
/// next, they replace their own upcoming copies and other versions of the same song.
pub fn queue_local_tracks(
    queue: &[LibraryTrack],
    current: Option<usize>,
    tracks: &[LibraryTrack],
    play_next: bool,
    merged: &HashMap<String, String>,
) -> Vec<LibraryTrack> {
    if !play_next {
        return queue.iter().chain(tracks).cloned().collect();
    }
    let song = |track: &LibraryTrack| {
        merged
            .get(&track.filename)
            .unwrap_or(&track.filename)
            .clone()
    };
    let mut songs = HashSet::new();
    let added: Vec<_> = tracks
        .iter()
        .filter(|track| songs.insert(song(track)))
        .collect();
    let start = current.map_or(0, |index| index + 1).min(queue.len());
    let (played, upcoming) = queue.split_at(start);
    played
        .iter()
        .chain(added)
        .chain(
            upcoming
                .iter()
                .filter(|track| !songs.contains(&song(track))),
        )
        .cloned()
        .collect()
}

/// Moves an upcoming track from `from` to sit at `to` (the index before removal).
/// Only rows after the current track move, so the current index stays valid.
pub fn move_local_track(
    queue: &[LibraryTrack],
    current: Option<usize>,
    from: usize,
    to: usize,
) -> Option<Vec<LibraryTrack>> {
    let start = current.map_or(0, |index| index + 1);
    if from < start || to < start {
        return None;
    }
    let plan = plan_reorder(&json!({"length": queue.len(), "oldIndex": from, "newIndex": to}));
    reorder(queue, &plan)
}

/// Moves an upcoming track to the front of the tracks after the current one.
pub fn move_local_track_to_top(
    queue: &[LibraryTrack],
    current: Option<usize>,
    index: usize,
) -> Option<Vec<LibraryTrack>> {
    let Some(current) = current else {
        return move_local_track(queue, None, index, 0);
    };
    let ids: Vec<_> = (0..queue.len()).map(|index| index.to_string()).collect();
    let plan = plan_move_upcoming_to_top(&json!({
        "queueIds": ids,
        "currentIndex": current,
        "queueId": index.to_string(),
    }));
    reorder(queue, &plan)
}

/// Removes an upcoming track; the playing track and history stay put.
pub fn remove_local_track(
    queue: &[LibraryTrack],
    current: Option<usize>,
    index: usize,
) -> Option<Vec<LibraryTrack>> {
    if index >= queue.len() || current.is_some_and(|current| index <= current) {
        return None;
    }
    let mut queue = queue.to_vec();
    queue.remove(index);
    Some(queue)
}

/// Plays a queued entry next without skipping the tracks in between: an upcoming entry
/// moves to just after the current one, a played one is copied there so history stays.
/// Returns the new queue and the index to start.
pub fn jump_local_track(
    queue: &[LibraryTrack],
    current: Option<usize>,
    index: usize,
) -> Option<(Vec<LibraryTrack>, usize)> {
    let ids: Vec<_> = (0..queue.len()).map(|index| index.to_string()).collect();
    let plan = plan_jump(&json!({
        "queueIds": ids,
        "currentIndex": current.map_or(-1, |index| index as i64),
        "queueId": index.to_string(),
    }));
    if plan["valid"] != true {
        // Already next, or nothing is current: no reordering is needed.
        return (index < queue.len() && current != Some(index)).then(|| (queue.to_vec(), index));
    }
    let to = plan["to"].as_u64()? as usize;
    let mut queue = queue.to_vec();
    let track = match plan["from"].as_u64() {
        Some(from) => queue.remove(from as usize),
        None => queue.get(plan["source"].as_u64()? as usize)?.clone(),
    };
    queue.insert(to.min(queue.len()), track);
    Some((queue, to))
}

/// Replaces everything after the current track with `tracks`, so they play once it ends.
pub fn follow_with_tracks(
    queue: &[LibraryTrack],
    current: Option<usize>,
    tracks: &[LibraryTrack],
) -> Vec<LibraryTrack> {
    let keep = current.map_or(0, |index| index + 1).min(queue.len());
    queue[..keep].iter().chain(tracks).cloned().collect()
}

/// Drops every track after the current one.
pub fn clear_local_upcoming(
    queue: &[LibraryTrack],
    current: Option<usize>,
) -> Option<Vec<LibraryTrack>> {
    let keep = current.map_or(0, |index| index + 1);
    (keep < queue.len()).then(|| queue[..keep].to_vec())
}

fn reorder(queue: &[LibraryTrack], plan: &Value) -> Option<Vec<LibraryTrack>> {
    if plan["valid"] != true {
        return None;
    }
    let from = plan["from"].as_u64()? as usize;
    let to = plan["to"].as_u64()? as usize;
    let mut queue = queue.to_vec();
    let track = queue.remove(from);
    queue.insert(to.min(queue.len()), track);
    Some(queue)
}

pub fn save_local_queue(
    directory: &Path,
    tracks: &[LibraryTrack],
    index: usize,
    position: Duration,
    smart_shuffle: bool,
    snapshot_id: Option<&str>,
) -> Result<(), String> {
    let entries: Vec<_> = tracks
        .iter()
        .enumerate()
        .map(|(index, track)| {
            json!({
                "queueId": index.to_string(),
                "song": {
                    "filename": track.filename,
                    "title": track.title,
                    "artist": track.artist,
                    "album": track.album,
                    "genres": track.genres,
                    "url": track.path,
                    "cover_url": track.cover,
                    "duration": track.duration_ms.map(|ms| ms as f64 / 1000.0),
                    "source": "local",
                },
            })
        })
        .collect();
    let state = json!({
        "last_effective_queue": entries,
        "last_queue_id": index.to_string(),
        "last_song_filename": tracks.get(index).map(|track| &track.filename),
        "last_position_ms": position.as_millis().min(u128::from(u64::MAX)) as u64,
        "smart_shuffle": smart_shuffle,
        "queue_snapshot_id": snapshot_id,
    });
    atomic_write(&directory.join(DESKTOP_SESSION), |_, file| {
        let bytes = serde_json::to_vec(&state).map_err(|error| error.to_string())?;
        file.write_all(&bytes).map_err(|error| error.to_string())
    })
}
