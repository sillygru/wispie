//! The sync server's HTTP interface. `wispie_core::sync_transport` decides routes and retries.

use std::{
    fs::{self, OpenOptions},
    io::Write,
    path::Path,
    sync::Mutex,
    time::Duration,
};

use reqwest::{Method, Response, Url};
use serde_json::{Value, json};
use wispie_core::{
    sync_account::private_host,
    sync_transport::{
        Endpoint, ResponseAction, SnapshotStep, UploadAction, UploadEvent, advance_upload,
        delta_frames, response_action, route, snapshot_step,
    },
};

use crate::{
    http::{describe, http},
    labels,
};

const DELTA_PAGE_BYTES: &str = "8388608";

pub struct ApiError {
    /// Zero when no server answered.
    pub status: u16,
    pub code: String,
    pub message: String,
    /// The rest of the server's answer.
    pub extra: Box<Value>,
    retry_after: Option<i64>,
}

impl ApiError {
    pub fn new(status: u16, code: &str, message: impl Into<String>) -> Self {
        Self {
            status,
            code: code.into(),
            message: message.into(),
            extra: Box::default(),
            retry_after: None,
        }
    }

    fn network(error: reqwest::Error) -> Self {
        Self::new(
            0,
            "network",
            format!("{} {}", labels::SYNC_SERVER_UNREACHABLE, describe(error)),
        )
    }

    fn invalid() -> Self {
        Self::new(0, "bad_response", labels::SYNC_BAD_RESPONSE)
    }

    async fn read(response: Response) -> Self {
        let status = response.status().as_u16();
        let header = response
            .headers()
            .get("retry-after")
            .and_then(|value| value.to_str().ok()?.parse().ok());
        let body = response.bytes().await.unwrap_or_default();
        let extra: Value = serde_json::from_slice(&body).unwrap_or_default();
        let text = |key: &str| extra[key].as_str().map(str::to_owned);
        Self {
            status,
            code: text("error").unwrap_or_else(|| format!("http_{status}")),
            message: text("message").unwrap_or_else(|| {
                labels::SYNC_SERVER_ERROR.replace("{status}", &status.to_string())
            }),
            retry_after: extra["retry_after"].as_i64().or(header),
            extra: Box::new(extra),
        }
    }
}

impl From<String> for ApiError {
    fn from(message: String) -> Self {
        Self::new(0, "local", message)
    }
}

type Result<T> = std::result::Result<T, ApiError>;

#[derive(Clone, PartialEq)]
pub struct Tokens {
    pub access: String,
    pub refresh: String,
}

impl Tokens {
    pub fn read(reply: &Value) -> Result<Self> {
        Ok(Self {
            access: text(reply, "access_token")?,
            refresh: text(reply, "refresh_token")?,
        })
    }
}

pub struct ServerInfo {
    pub name: String,
    pub version: i64,
    pub registration_open: bool,
}

pub struct CloudState {
    pub epoch: i64,
    pub head: i64,
    /// Identifier and base sequence.
    pub snapshot: Option<(String, i64)>,
    pub compaction_recommended: bool,
    pub usage: i64,
    pub quota: i64,
}

impl CloudState {
    fn read(reply: &Value) -> Result<Self> {
        let snapshot = &reply["snapshot"];
        Ok(Self {
            epoch: number(reply, "epoch")?,
            head: number(reply, "head_seq")?,
            snapshot: snapshot["id"].as_str().map(|id| {
                let base = snapshot["base_seq"].as_i64().unwrap_or_default();
                (id.to_owned(), base)
            }),
            compaction_recommended: reply["compaction_recommended"] == true,
            usage: number(reply, "usage_bytes")?,
            quota: number(reply, "quota_bytes")?,
        })
    }
}

pub struct DeltaPage {
    pub frames: Vec<(i64, Vec<u8>)>,
    pub more: bool,
}

pub struct SnapshotMeta {
    pub base_seq: i64,
    pub epoch: i64,
}

/// Saves rotated tokens; `None` once the session is over.
pub type SaveTokens = Box<dyn Fn(Option<&Tokens>) -> std::result::Result<(), String> + Send + Sync>;

pub struct Api {
    base: Url,
    tokens: Mutex<Option<Tokens>>,
    refreshing: Mutex<()>,
    save: Option<SaveTokens>,
}

#[derive(Default)]
struct Call<'a> {
    id: Option<&'a str>,
    query: &'a [(&'a str, String)],
    headers: &'a [(&'a str, String)],
    json: Option<&'a Value>,
    body: Option<Vec<u8>>,
    bearer: Option<&'a str>,
}

impl Api {
    pub fn new(address: &str, tokens: Option<Tokens>, save: Option<SaveTokens>) -> Result<Self> {
        let mut base = Url::parse(address.trim())
            .ok()
            .filter(|url| url.host_str().is_some())
            .ok_or_else(|| ApiError::new(0, "bad_url", labels::SYNC_BAD_SERVER_URL))?;
        let private = base.host_str().is_some_and(private_host);
        if base.scheme() != "https" && !(base.scheme() == "http" && private) {
            return Err(ApiError::new(0, "insecure_url", labels::SYNC_INSECURE_URL));
        }
        base.set_query(None);
        base.set_fragment(None);
        let path = format!("{}/v1", base.path().trim_end_matches('/'));
        base.set_path(&path);
        Ok(Self {
            base,
            tokens: Mutex::new(tokens),
            refreshing: Mutex::default(),
            save,
        })
    }

    pub fn tokens(&self) -> Option<Tokens> {
        self.tokens.lock().expect("sync tokens").clone()
    }

    fn set_tokens(&self, tokens: Option<Tokens>) -> Result<()> {
        *self.tokens.lock().expect("sync tokens") = tokens.clone();
        if let Some(save) = &self.save {
            save(tokens.as_ref())?;
        }
        Ok(())
    }

    fn send(&self, endpoint: Endpoint, call: Call) -> Result<Response> {
        let http = http()?;
        let route = route(endpoint, call.id)?;
        let method = Method::from_bytes(route.method.as_bytes()).expect("sync route method");
        let mut url = self.base.clone();
        url.set_path(&format!("{}{}", self.base.path(), route.path));
        if !call.query.is_empty() {
            url.query_pairs_mut().extend_pairs(call.query);
        }
        let mut attempt = 0;
        let mut refreshed = false;
        loop {
            let tokens = route.auth.then(|| self.tokens()).flatten();
            let mut request = http.client.request(method.clone(), url.clone());
            for (name, value) in call.headers {
                request = request.header(*name, value);
            }
            if let Some(token) = call
                .bearer
                .or(tokens.as_ref().map(|tokens| tokens.access.as_str()))
            {
                request = request.bearer_auth(token);
            }
            if let Some(json) = call.json {
                request = request
                    .header("Content-Type", "application/json")
                    .body(json.to_string());
            } else if let Some(body) = &call.body {
                request = request
                    .header("Content-Type", "application/octet-stream")
                    .body(body.clone());
            }
            let error = match http.runtime.block_on(async {
                let response = request.send().await.map_err(ApiError::network)?;
                if response.status().as_u16() < 400 {
                    return Ok(response);
                }
                Err(ApiError::read(response).await)
            }) {
                Ok(response) => return Ok(response),
                Err(error) => error,
            };
            let can_refresh = call.bearer.is_none() && tokens.is_some();
            match response_action(
                error.status,
                can_refresh,
                refreshed,
                error.retry_after,
                attempt,
            ) {
                ResponseAction::Refresh => {
                    refreshed = true;
                    self.refresh(tokens.expect("tokens to refresh"))?;
                }
                ResponseAction::Wait => {
                    attempt += 1;
                    let seconds = error.retry_after.unwrap_or_default().max(0) as u64;
                    std::thread::sleep(Duration::from_secs(seconds));
                }
                ResponseAction::Raise => return Err(error),
            }
        }
    }

    /// A refresh token works once, so a second caller waits and takes the first one's result.
    fn refresh(&self, used: Tokens) -> Result<()> {
        let _refreshing = self.refreshing.lock().expect("sync token refresh");
        if self.tokens().is_some_and(|tokens| tokens != used) {
            return Ok(());
        }
        let body = json!({"refresh_token": used.refresh});
        match self.json(Endpoint::Refresh, Some(&body)) {
            Ok(reply) => self.set_tokens(Some(Tokens::read(&reply)?)),
            Err(error) if matches!(error.status, 400 | 401) => {
                self.set_tokens(None)?;
                Err(ApiError::new(
                    401,
                    "session_expired",
                    labels::SYNC_SESSION_EXPIRED,
                ))
            }
            Err(error) => Err(error),
        }
    }

    pub fn json(&self, endpoint: Endpoint, body: Option<&Value>) -> Result<Value> {
        self.exchange(endpoint, None, body, None)
    }

    pub fn exchange(
        &self,
        endpoint: Endpoint,
        id: Option<&str>,
        body: Option<&Value>,
        bearer: Option<&str>,
    ) -> Result<Value> {
        let empty = json!({});
        let get = route(endpoint, id)?.method == "GET";
        read_json(self.send(
            endpoint,
            Call {
                id,
                json: body.or((!get).then_some(&empty)),
                bearer,
                ..Call::default()
            },
        )?)
    }

    pub fn info(&self) -> Result<ServerInfo> {
        let reply = self.json(Endpoint::Info, None)?;
        if reply["name"] != "wispie-sync" {
            return Err(ApiError::new(0, "not_wispie", labels::SYNC_NOT_WISPIE));
        }
        Ok(ServerInfo {
            name: "wispie-sync".into(),
            version: reply["api"].as_i64().unwrap_or(1),
            registration_open: reply["registration_open"] == true,
        })
    }

    pub fn log_out(&self) -> Result<()> {
        self.json(Endpoint::Logout, None).map(drop)
    }

    pub fn state(&self) -> Result<CloudState> {
        CloudState::read(&self.json(Endpoint::State, None)?)
    }

    pub fn pull_deltas(&self, after: i64, progress: &dyn Fn(u64, u64)) -> Result<DeltaPage> {
        let query = [
            ("after", after.to_string()),
            ("max_bytes", DELTA_PAGE_BYTES.to_owned()),
        ];
        let response = self.send(
            Endpoint::PullDeltas,
            Call {
                query: &query,
                ..Call::default()
            },
        )?;
        let more = header(&response, "x-wispie-more").as_deref() == Some("1");
        let mut data = Vec::new();
        receive(response, progress, 0, |chunk| {
            data.extend_from_slice(chunk);
            Ok(())
        })?;
        let frames = delta_frames(&data)?
            .into_iter()
            .map(|frame| (frame.seq as i64, data[frame.start..frame.end].to_vec()))
            .collect();
        Ok(DeltaPage { frames, more })
    }

    /// Returns the sequence number the server gave the delta.
    pub fn push_delta(&self, blob: Vec<u8>, epoch: i64, head: i64) -> Result<i64> {
        let headers = [
            ("X-Wispie-Epoch", epoch.to_string()),
            ("X-Wispie-Expect-Head", head.to_string()),
        ];
        let reply = read_json(self.send(
            Endpoint::PushDelta,
            Call {
                headers: &headers,
                body: Some(blob),
                ..Call::default()
            },
        )?)?;
        number(&reply, "seq")
    }

    /// Fetches the snapshot into `path`, carrying on from a partial file.
    pub fn download_snapshot(
        &self,
        path: &Path,
        progress: &dyn Fn(u64, u64),
    ) -> Result<SnapshotMeta> {
        let mut have = fs::metadata(path).map_or(0, |file| file.len() as i64);
        let response = loop {
            let SnapshotStep::Request { range } = snapshot_step(have, None, -1) else {
                return Err(ApiError::invalid());
            };
            let headers: Vec<_> = range.into_iter().map(|range| ("Range", range)).collect();
            match self.send(
                Endpoint::Snapshot,
                Call {
                    headers: &headers,
                    ..Call::default()
                },
            ) {
                Ok(response) => break response,
                Err(error) => {
                    if !matches!(
                        snapshot_step(have, Some(error.status), -1),
                        SnapshotStep::Restart
                    ) {
                        return Err(error);
                    }
                    let _ = fs::remove_file(path);
                    have = 0;
                }
            }
        };
        let length = response.content_length().map_or(-1, |length| length as i64);
        let SnapshotStep::Receive(download) =
            snapshot_step(have, Some(response.status().as_u16()), length)
        else {
            return Err(ApiError::invalid());
        };
        let value = |name| {
            header(&response, name)
                .and_then(|value| value.parse().ok())
                .unwrap_or_default()
        };
        let meta = SnapshotMeta {
            base_seq: value("x-wispie-base-seq"),
            epoch: value("x-wispie-epoch"),
        };
        let file_error =
            |error: std::io::Error| ApiError::from(format!("{}: {error}", path.display()));
        let mut file = OpenOptions::new()
            .create(true)
            .write(true)
            .append(download.append)
            .truncate(!download.append)
            .open(path)
            .map_err(file_error)?;
        receive(response, progress, download.offset as u64, |chunk| {
            file.write_all(chunk).map_err(file_error)
        })?;
        Ok(meta)
    }

    pub fn upload(
        &self,
        blob: &[u8],
        kind: &str,
        epoch: i64,
        base_seq: i64,
        progress: &dyn Fn(u64, u64),
    ) -> Result<CloudState> {
        let size = blob.len() as i64;
        let mut action = None;
        let mut event = UploadEvent::Begin { resume_id: None };
        let mut failure = None;
        loop {
            let step = advance_upload(size, action.take(), event)?;
            if let Some(received) = step.progress {
                progress(received.max(0) as u64, size as u64);
            }
            event = match &step.action {
                UploadAction::Init => {
                    let body =
                        json!({"kind": kind, "size": size, "epoch": epoch, "base_seq": base_seq});
                    let reply = self.json(Endpoint::UploadInit, Some(&body))?;
                    UploadEvent::Init {
                        id: text(&reply, "upload_id")?,
                        chunk: number(&reply, "chunk_bytes")?,
                    }
                }
                UploadAction::ReadLimit { .. } => {
                    let reply = self.json(Endpoint::Info, None)?;
                    UploadEvent::Limit {
                        chunk: number(&reply["limits"], "chunk_bytes")?,
                    }
                }
                UploadAction::ReadOffset { id, .. } => {
                    let reply = self.exchange(Endpoint::UploadStatus, Some(id), None, None)?;
                    UploadEvent::Offset {
                        received: number(&reply, "received")?,
                    }
                }
                UploadAction::Send { id, start, end, .. } => {
                    let query = [("offset", start.to_string())];
                    let sent = self
                        .send(
                            Endpoint::UploadChunk,
                            Call {
                                id: Some(id),
                                query: &query,
                                body: Some(blob[*start as usize..*end as usize].to_vec()),
                                ..Call::default()
                            },
                        )
                        .and_then(read_json);
                    match sent {
                        Ok(reply) => UploadEvent::Offset {
                            received: number(&reply, "received")?,
                        },
                        Err(error) => {
                            let event = UploadEvent::Conflict {
                                status: error.status,
                                received: error.extra["received"].as_i64(),
                            };
                            failure = Some(error);
                            event
                        }
                    }
                }
                UploadAction::Commit { id } => {
                    return CloudState::read(&self.exchange(
                        Endpoint::UploadCommit,
                        Some(id),
                        None,
                        None,
                    )?);
                }
                UploadAction::InvalidRange => return Err(ApiError::invalid()),
                UploadAction::Raise => {
                    return Err(failure.take().unwrap_or_else(ApiError::invalid));
                }
            };
            action = Some(step.action);
        }
    }
}

fn read_json(response: Response) -> Result<Value> {
    let body = http()?
        .runtime
        .block_on(response.bytes())
        .map_err(ApiError::network)?;
    if body.is_empty() {
        return Ok(json!({}));
    }
    serde_json::from_slice(&body).map_err(|_| ApiError::invalid())
}

fn receive(
    mut response: Response,
    progress: &dyn Fn(u64, u64),
    offset: u64,
    mut take: impl FnMut(&[u8]) -> Result<()>,
) -> Result<()> {
    let total = response.content_length().map(|length| offset + length);
    let mut done = offset;
    http()?.runtime.block_on(async {
        while let Some(chunk) = response.chunk().await.map_err(ApiError::network)? {
            take(&chunk)?;
            done += chunk.len() as u64;
            progress(done, total.unwrap_or(done));
        }
        Ok(())
    })
}

fn header(response: &Response, name: &str) -> Option<String> {
    Some(response.headers().get(name)?.to_str().ok()?.to_owned())
}

pub fn text(reply: &Value, key: &str) -> Result<String> {
    reply[key]
        .as_str()
        .map(str::to_owned)
        .ok_or_else(ApiError::invalid)
}

fn number(reply: &Value, key: &str) -> Result<i64> {
    reply[key].as_i64().ok_or_else(ApiError::invalid)
}
