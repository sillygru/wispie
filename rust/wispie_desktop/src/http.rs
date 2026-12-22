//! The one HTTP client, and the plain threads that wait on it.

use std::{sync::OnceLock, time::Duration};

use crate::labels;

const CONNECT_TIMEOUT: Duration = Duration::from_secs(10);
/// Longest silence in the middle of a response.
const READ_TIMEOUT: Duration = Duration::from_secs(30);

pub struct Http {
    // Requests come from plain threads; the client still needs a runtime for its sockets.
    pub runtime: tokio::runtime::Runtime,
    pub client: reqwest::Client,
}

pub fn http() -> Result<&'static Http, String> {
    static HTTP: OnceLock<Result<Http, String>> = OnceLock::new();
    HTTP.get_or_init(|| {
        let runtime = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .map_err(|error| error.to_string())?;
        let version = labels::APP_VERSION
            .rsplit(' ')
            .next()
            .unwrap_or(labels::APP_VERSION);
        let client = reqwest::Client::builder()
            .user_agent(format!(
                "Wispie/{version} (https://github.com/sillygru/wispie)"
            ))
            .connect_timeout(CONNECT_TIMEOUT)
            .read_timeout(READ_TIMEOUT)
            .build()
            .map_err(|error| error.to_string())?;
        Ok(Http { runtime, client })
    })
    .as_ref()
    .map_err(Clone::clone)
}

/// An error without the address, which can hold what was asked for.
pub fn describe(error: reqwest::Error) -> String {
    error.without_url().to_string()
}

/// Runs work that waits on the network away from GPUI's few background threads.
pub async fn worker<T: Send + 'static>(
    work: impl FnOnce() -> Result<T, String> + Send + 'static,
) -> Result<T, String> {
    let (sender, result) = tokio::sync::oneshot::channel();
    std::thread::Builder::new()
        .name("wispie-network".into())
        .spawn(move || {
            let _ = sender.send(work());
        })
        .map_err(|error| error.to_string())?;
    result.await.unwrap_or_else(|error| Err(error.to_string()))
}
