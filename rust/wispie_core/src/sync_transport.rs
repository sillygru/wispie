use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

#[derive(Clone, Copy, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum ResponseAction {
    Refresh,
    Wait,
    Raise,
}

pub fn response_action(
    status: u16,
    can_refresh: bool,
    refreshed: bool,
    retry_after: Option<i64>,
    attempt: usize,
) -> ResponseAction {
    if status == 401 && can_refresh && !refreshed {
        ResponseAction::Refresh
    } else if matches!(status, 429 | 503)
        && attempt < 2
        && retry_after.is_some_and(|seconds| (0..=30).contains(&seconds))
    {
        ResponseAction::Wait
    } else {
        ResponseAction::Raise
    }
}

pub fn chunk_end(offset: i64, size: i64, chunk: i64) -> Option<i64> {
    (offset >= 0 && offset < size && chunk > 0).then(|| offset.saturating_add(chunk).min(size))
}

pub fn upload_conflict(status: u16, received: Option<i64>, size: i64) -> Option<i64> {
    received.filter(|&offset| status == 409 && (0..=size).contains(&offset))
}

#[derive(Serialize)]
#[serde(tag = "step", rename_all = "snake_case")]
pub enum UploadStep {
    Commit,
    Send { start: i64, end: i64 },
    InvalidRange,
}

pub fn upload_step(offset: i64, size: i64, chunk: i64) -> UploadStep {
    if offset == size && size >= 0 {
        UploadStep::Commit
    } else if let Some(end) = chunk_end(offset, size, chunk) {
        UploadStep::Send { start: offset, end }
    } else {
        UploadStep::InvalidRange
    }
}

pub fn range(have: i64) -> Option<String> {
    (have > 0).then(|| format!("bytes={have}-"))
}

#[derive(Serialize)]
pub struct Download {
    pub offset: i64,
    pub total: Option<i64>,
    pub append: bool,
}

pub fn download(have: i64, status: u16, length: i64) -> Download {
    let append = status == 206;
    let offset = if append { have } else { 0 };
    Download {
        offset,
        total: (length >= 0).then(|| offset.saturating_add(length)),
        append,
    }
}

#[derive(Serialize)]
#[serde(tag = "step", rename_all = "snake_case")]
pub enum SnapshotStep {
    Request { range: Option<String> },
    Restart,
    Receive(Download),
    Raise,
}

pub fn snapshot_step(have: i64, status: Option<u16>, length: i64) -> SnapshotStep {
    match status {
        None => SnapshotStep::Request { range: range(have) },
        Some(416) if have > 0 => SnapshotStep::Restart,
        Some(status) if status < 400 => SnapshotStep::Receive(download(have, status, length)),
        Some(_) => SnapshotStep::Raise,
    }
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Endpoint {
    Info,
    Refresh,
    Prelogin,
    RegisterBegin,
    RegisterFinish,
    Login,
    Logout,
    RecoverBegin,
    RecoverFinish,
    ChangePassword,
    ReplaceRecovery,
    Account,
    DeleteAccount,
    State,
    PullDeltas,
    PushDelta,
    Snapshot,
    UploadInit,
    UploadStatus,
    UploadChunk,
    UploadCommit,
    UploadAbort,
}

#[derive(Serialize)]
pub struct Route {
    pub method: &'static str,
    pub path: String,
    pub auth: bool,
}

pub fn route(endpoint: Endpoint, id: Option<&str>) -> Result<Route, String> {
    let (method, path, auth) = match endpoint {
        Endpoint::Info => ("GET", "/info", false),
        Endpoint::Refresh => ("POST", "/auth/refresh", false),
        Endpoint::Prelogin => ("POST", "/auth/prelogin", false),
        Endpoint::RegisterBegin => ("POST", "/auth/register/begin", false),
        Endpoint::RegisterFinish => ("POST", "/auth/register/finish", false),
        Endpoint::Login => ("POST", "/auth/login", false),
        Endpoint::Logout => ("POST", "/auth/logout", true),
        Endpoint::RecoverBegin => ("POST", "/auth/recover/begin", false),
        Endpoint::RecoverFinish => ("POST", "/auth/recover/finish", true),
        Endpoint::ChangePassword => ("POST", "/account/password", true),
        Endpoint::ReplaceRecovery => ("POST", "/account/recovery-key", true),
        Endpoint::Account => ("GET", "/account", true),
        Endpoint::DeleteAccount => ("DELETE", "/account", true),
        Endpoint::State => ("GET", "/sync/state", true),
        Endpoint::PullDeltas => ("GET", "/sync/deltas", true),
        Endpoint::PushDelta => ("POST", "/sync/deltas", true),
        Endpoint::Snapshot => ("GET", "/sync/snapshot", true),
        Endpoint::UploadInit => ("POST", "/sync/uploads", true),
        Endpoint::UploadStatus => ("GET", "/sync/uploads/{id}", true),
        Endpoint::UploadChunk => ("PUT", "/sync/uploads/{id}", true),
        Endpoint::UploadCommit => ("POST", "/sync/uploads/{id}/commit", true),
        Endpoint::UploadAbort => ("DELETE", "/sync/uploads/{id}", true),
    };
    let path = if path.contains("{id}") {
        path.replace(
            "{id}",
            id.filter(|id| !id.is_empty())
                .ok_or("upload id is missing")?,
        )
    } else {
        path.to_string()
    };
    Ok(Route { method, path, auth })
}

#[derive(Serialize)]
pub struct DeltaFrame {
    pub seq: u64,
    pub start: usize,
    pub end: usize,
}

pub fn delta_frames(data: &[u8]) -> Result<Vec<DeltaFrame>, String> {
    let mut position = 0;
    let mut frames = Vec::new();
    while position < data.len() {
        let header = data
            .get(position..)
            .and_then(|tail| tail.get(..12))
            .ok_or("Truncated delta stream")?;
        let seq = u64::from_be_bytes(header[..8].try_into().expect("sequence header width"));
        let size = u32::from_be_bytes(header[8..].try_into().expect("size header width")) as usize;
        let start = position + header.len();
        let end = start
            .checked_add(size)
            .filter(|&end| end <= data.len())
            .ok_or("Truncated delta frame")?;
        frames.push(DeltaFrame { seq, start, end });
        position = end;
    }
    Ok(frames)
}

#[derive(Deserialize)]
#[serde(tag = "op", rename_all = "snake_case")]
enum Request {
    Route {
        endpoint: Endpoint,
        id: Option<String>,
    },
    DeltaFrames,
    Error {
        status: u16,
        #[serde(default)]
        can_refresh: bool,
        #[serde(default)]
        refreshed: bool,
        retry_after: Option<i64>,
        #[serde(default)]
        attempt: usize,
    },
    Chunk {
        offset: i64,
        size: i64,
        chunk: i64,
    },
    AdvanceUpload {
        size: i64,
        current: Option<UploadAction>,
        event: UploadEvent,
    },
    UploadStep {
        offset: i64,
        size: i64,
        chunk: i64,
    },
    UploadConflict {
        status: u16,
        received: Option<i64>,
        size: i64,
    },
    Range {
        have: i64,
    },
    SnapshotStep {
        have: i64,
        status: Option<u16>,
        length: Option<i64>,
    },
    Download {
        have: i64,
        status: u16,
        length: i64,
    },
}

pub(crate) fn run(payload: Value, bytes: Option<&[u8]>) -> Result<Value, String> {
    let request: Request = serde_json::from_value(payload).map_err(|error| error.to_string())?;
    let result = match request {
        Request::Route { endpoint, id } => json!(route(endpoint, id.as_deref())?),
        Request::DeltaFrames => json!(delta_frames(bytes.ok_or("delta stream needs bytes")?)?),
        Request::Error {
            status,
            can_refresh,
            refreshed,
            retry_after,
            attempt,
        } => json!(response_action(
            status,
            can_refresh,
            refreshed,
            retry_after,
            attempt
        )),
        Request::Chunk {
            offset,
            size,
            chunk,
        } => json!(chunk_end(offset, size, chunk)),
        Request::AdvanceUpload {
            size,
            current,
            event,
        } => json!(advance_upload(size, current, event)?),
        Request::UploadStep {
            offset,
            size,
            chunk,
        } => json!(upload_step(offset, size, chunk)),
        Request::UploadConflict {
            status,
            received,
            size,
        } => json!(upload_conflict(status, received, size)),
        Request::Range { have } => json!(range(have)),
        Request::SnapshotStep {
            have,
            status,
            length,
        } => json!(snapshot_step(have, status, length.unwrap_or(-1))),
        Request::Download {
            have,
            status,
            length,
        } => json!(download(have, status, length)),
    };
    Ok(json!({ "result": result }))
}

#[derive(Deserialize, Serialize)]
#[serde(tag = "step", rename_all = "snake_case")]
pub enum UploadAction {
    Init,
    ReadLimit {
        id: String,
    },
    ReadOffset {
        id: String,
        chunk: i64,
    },
    Send {
        id: String,
        chunk: i64,
        start: i64,
        end: i64,
    },
    Commit {
        id: String,
    },
    InvalidRange,
    Raise,
}

#[derive(Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum UploadEvent {
    Begin { resume_id: Option<String> },
    Init { id: String, chunk: i64 },
    Limit { chunk: i64 },
    Offset { received: i64 },
    Conflict { status: u16, received: Option<i64> },
}

#[derive(Serialize)]
pub struct UploadTransition {
    pub action: UploadAction,
    pub initialized: Option<String>,
    pub progress: Option<i64>,
}

pub fn advance_upload(
    size: i64,
    current: Option<UploadAction>,
    event: UploadEvent,
) -> Result<UploadTransition, String> {
    use UploadAction as Action;
    use UploadEvent as Event;
    let send = |id, chunk, offset| match upload_step(offset, size, chunk) {
        UploadStep::Commit => Action::Commit { id },
        UploadStep::Send { start, end } => Action::Send {
            id,
            chunk,
            start,
            end,
        },
        UploadStep::InvalidRange => Action::InvalidRange,
    };
    let mut initialized = None;
    let mut progress = None;
    let action = match (current, event) {
        (None, Event::Begin { resume_id: None }) => Action::Init,
        (
            None,
            Event::Begin {
                resume_id: Some(id),
            },
        ) => Action::ReadLimit { id },
        (Some(Action::ReadLimit { id }), Event::Limit { chunk }) => {
            Action::ReadOffset { id, chunk }
        }
        (Some(Action::Init), Event::Init { id, chunk }) => {
            initialized = Some(id.clone());
            send(id, chunk, 0)
        }
        (Some(Action::ReadOffset { id, chunk }), Event::Offset { received }) => {
            send(id, chunk, received)
        }
        (
            Some(Action::Send {
                id,
                chunk,
                start,
                end,
            }),
            Event::Offset { received },
        ) => {
            if received <= start || received > end {
                Action::InvalidRange
            } else {
                progress = Some(received);
                send(id, chunk, received)
            }
        }
        (
            Some(Action::Send {
                id, chunk, start, ..
            }),
            Event::Conflict { status, received },
        ) => {
            // Repeating the exact same range after a conflict cannot advance.
            match upload_conflict(status, received, size) {
                Some(received) if received != start => send(id, chunk, received),
                _ => Action::Raise,
            }
        }
        _ => return Err("upload event does not match the current action".into()),
    };
    Ok(UploadTransition {
        action,
        initialized,
        progress,
    })
}
