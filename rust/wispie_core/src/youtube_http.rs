use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::BTreeMap;

pub const VERSION_MAX_AGE_SECONDS: u64 = 24 * 60 * 60;
pub const USER_AGENT: &str = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36";

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CatalogueClient {
    Web,
    Music,
}

#[derive(Clone, Copy, Serialize)]
pub struct ClientProfile {
    pub host: &'static str,
    pub origin: &'static str,
    pub name: &'static str,
    pub header_id: u16,
    pub key: &'static str,
    pub fallback_version: &'static str,
    pub needs_session: bool,
}

#[derive(Serialize)]
pub struct CatalogueRoute {
    pub path: String,
    pub query: BTreeMap<&'static str, &'static str>,
    pub cache_key: String,
    pub allowed: bool,
}

impl CatalogueClient {
    pub(crate) fn from_payload(payload: &Value) -> Result<Self, String> {
        serde_json::from_value(payload["client"].clone()).map_err(|error| error.to_string())
    }

    pub fn profile(self) -> ClientProfile {
        match self {
            Self::Web => ClientProfile {
                host: "www.youtube.com",
                origin: "https://www.youtube.com",
                name: "WEB",
                header_id: 1,
                key: "AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8",
                fallback_version: "2.20261026.01.00",
                needs_session: true,
            },
            Self::Music => ClientProfile {
                host: "music.youtube.com",
                origin: "https://music.youtube.com",
                name: "WEB_REMIX",
                header_id: 67,
                key: "AIzaSyC9XL3ZjWddXya6X74dJoCTL-WEYFDNX30",
                fallback_version: "1.20261020.01.00",
                needs_session: false,
            },
        }
    }

    pub fn route(
        self,
        base_path: &str,
        endpoint: &str,
        encoded_body: &str,
        has_session: bool,
    ) -> CatalogueRoute {
        let profile = self.profile();
        let slash = if base_path.ends_with('/') { "" } else { "/" };
        CatalogueRoute {
            path: format!("{base_path}{slash}{endpoint}"),
            query: BTreeMap::from([("key", profile.key), ("prettyPrint", "false")]),
            cache_key: format!("{}:{endpoint}:{encoded_body}", profile.host),
            allowed: has_session || !profile.needs_session,
        }
    }

    pub fn headers(self, version: &str) -> BTreeMap<&'static str, String> {
        let client = self.profile();
        BTreeMap::from([
            ("Content-Type", "application/json".into()),
            ("X-YouTube-Client-Name", client.header_id.to_string()),
            ("X-YouTube-Client-Version", version.into()),
            ("X-Goog-Api-Key", client.key.into()),
            ("Origin", client.origin.into()),
            ("X-Origin", client.origin.into()),
            ("Referer", format!("{}/", client.origin)),
            ("User-Agent", USER_AGENT.into()),
            ("Accept-Language", "en-US,en;q=0.9".into()),
        ])
    }

    pub fn version_sources(self, configured: Option<&str>) -> Vec<String> {
        configured.map_or_else(
            || {
                let origin = self.profile().origin;
                vec![format!("{origin}/"), format!("{origin}/sw.js_data")]
            },
            |url| vec![url.to_owned()],
        )
    }
}

#[derive(Serialize)]
#[serde(rename_all = "snake_case")]
pub enum CatalogueAction {
    Accept,
    RetryVersion,
    Unauthorized,
    NotFound,
    RateLimited,
    InvalidResponse,
    Other,
}

pub fn catalogue_status(status: u16, attempt: usize, pinned: bool) -> CatalogueAction {
    match status {
        200..=299 => CatalogueAction::Accept,
        status if crate::youtube_stream::retry_catalogue_version(status, attempt, pinned) => {
            CatalogueAction::RetryVersion
        }
        401 | 403 => CatalogueAction::Unauthorized,
        404 => CatalogueAction::NotFound,
        429 => CatalogueAction::RateLimited,
        400 => CatalogueAction::InvalidResponse,
        _ => CatalogueAction::Other,
    }
}

pub const PLAYER_COOLDOWN_MS: i64 = 60_000;
pub const PLAYER_PROFILE_PENALTY_MS: i64 = 600_000;

pub struct PlaybackProfile {
    pub name: &'static str,
    pub header_id: u16,
    pub version: &'static str,
    pub user_agent: &'static str,
    pub android_sdk: Option<u16>,
    pub device: &'static [(&'static str, &'static str)],
}

pub const PLAYBACK_PROFILES: &[PlaybackProfile] = &[
    PlaybackProfile {
        name: "ANDROID",
        header_id: 3,
        version: "21.26.364",
        android_sdk: Some(30),
        user_agent: "com.google.android.youtube/21.26.364 (Linux; U; Android 11) gzip",
        device: &[("osName", "Android"), ("osVersion", "11")],
    },
    PlaybackProfile {
        name: "ANDROID_VR",
        header_id: 28,
        version: "1.65.10",
        android_sdk: Some(32),
        user_agent: "com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip",
        device: &[("osName", "Android"), ("osVersion", "12L"), ("deviceMake", "Oculus"), ("deviceModel", "Quest 3")],
    },
    PlaybackProfile {
        name: "IOS",
        header_id: 5,
        version: "21.26.4",
        android_sdk: None,
        user_agent: "com.google.ios.youtube/21.26.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
        device: &[("osName", "iPhone"), ("osVersion", "18.3.2.22D82"), ("deviceMake", "Apple"), ("deviceModel", "iPhone16,2")],
    },
    PlaybackProfile {
        name: "TVHTML5",
        header_id: 7,
        version: "7.20260707.07.00",
        android_sdk: None,
        user_agent: "Mozilla/5.0 (ChromiumStylePlatform) Cobalt/29.0-29.prod (unlike Gecko) v8/8.8.278.8-jit gles Starboard/17.0",
        device: &[("osName", "Cobalt"), ("osVersion", "29.0")],
    },
];

pub const PLAYBACK_WEB: PlaybackProfile = PlaybackProfile {
    name: "WEB",
    header_id: 1,
    version: "2.20260707.12.00",
    android_sdk: None,
    user_agent: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/127.0.0.0 Safari/537.36",
    device: &[],
};

impl PlaybackProfile {
    pub fn request_metadata(&self) -> Value {
        use serde_json::json;
        let mut client = json!({
            "clientName": self.name, "clientVersion": self.version,
            "hl": "en", "gl": "US", "userAgent": self.user_agent,
        });
        if let Some(sdk) = self.android_sdk {
            client["androidSdkVersion"] = json!(sdk);
        }
        for (key, value) in self.device {
            client[*key] = json!(value);
        }
        json!({
            "client": client,
            "headers": {
                "Content-Type": "application/json",
                "Accept-Language": "en-US,en;q=0.9",
                "X-YouTube-Client-Name": self.header_id.to_string(),
                "X-YouTube-Client-Version": self.version,
                "User-Agent": self.user_agent,
            }
        })
    }
}

#[derive(Serialize)]
#[serde(rename_all = "snake_case")]
pub enum PlaybackStatus {
    Accept,
    RateLimited,
    Forbidden,
    Blocked,
    Unavailable,
    Other,
}

pub fn playback_status(status: u16) -> PlaybackStatus {
    match status {
        200..=299 => PlaybackStatus::Accept,
        429 => PlaybackStatus::RateLimited,
        403 => PlaybackStatus::Forbidden,
        401 => PlaybackStatus::Blocked,
        404 => PlaybackStatus::Unavailable,
        _ => PlaybackStatus::Other,
    }
}

pub fn search_profile(previous_error: Option<&str>) -> Option<&'static str> {
    match previous_error {
        None => Some("web"),
        Some("rateLimited") => None,
        Some(_) => Some("primary"),
    }
}
