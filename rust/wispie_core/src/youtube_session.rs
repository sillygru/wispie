use serde::Deserialize;
use serde_json::{json, Value};
use sha1::{Digest, Sha1};

pub const AUTH_COOKIES: [&str; 2] = ["SAPISID", "__Secure-3PAPISID"];

pub fn is_youtube_domain(domain: &str) -> bool {
    let domain = domain.trim().to_lowercase().replacen("#httponly_", "", 1);
    domain == "youtube.com" || domain.ends_with(".youtube.com")
}

pub fn session_secret(cookies: &[(String, String)]) -> Option<&str> {
    AUTH_COOKIES.into_iter().find_map(|name| {
        cookies
            .iter()
            .find_map(|(key, value)| (key == name && !value.is_empty()).then_some(value.as_str()))
    })
}

pub fn cookie_header(cookies: &[(String, String)]) -> String {
    cookies
        .iter()
        .map(|(name, value)| format!("{name}={value}"))
        .collect::<Vec<_>>()
        .join("; ")
}

pub fn authorization(secret: &str, seconds: i64, origin: &str) -> String {
    let digest = Sha1::digest(format!("{seconds} {secret} {origin}"));
    format!("SAPISIDHASH {seconds}_{digest:x}")
}

fn add_cookie(cookies: &mut Vec<(String, String)>, name: &str, value: &str) {
    let (name, value) = (name.trim(), value.trim());
    if name.is_empty() || value.is_empty() {
        return;
    }
    if let Some((_, old)) = cookies.iter_mut().find(|(key, _)| key == name) {
        value.clone_into(old);
    } else {
        cookies.push((name.into(), value.into()));
    }
}

pub fn clean_cookies(entries: Vec<(String, String)>) -> Vec<(String, String)> {
    let mut cookies = Vec::new();
    for (name, value) in entries {
        add_cookie(&mut cookies, &name, &value);
    }
    cookies
}

pub fn parse_cookies(raw: &str) -> Vec<(String, String)> {
    let text = raw.trim();
    if text.is_empty() {
        return Vec::new();
    }
    if text.starts_with(['[', '{']) {
        let cookies = parse_json(text);
        if !cookies.is_empty() {
            return cookies;
        }
    }
    let lines = || text.split(['\n', '\r']);
    let first = lines().map(str::trim).find(|line| {
        !line.is_empty() && (!line.starts_with('#') || line.starts_with("#HttpOnly_"))
    });
    if first.is_some_and(|line| line.split('\t').count() >= 7) {
        let mut cookies = Vec::new();
        for line in lines() {
            let line = match line.strip_prefix("#HttpOnly_") {
                Some(row) => row,
                None if line.starts_with('#') => continue,
                None => line,
            };
            let fields: Vec<_> = line.split('\t').collect();
            if fields.len() >= 7 && is_youtube_domain(fields[0]) {
                add_cookie(&mut cookies, fields[5], fields[6]);
            }
        }
        if !cookies.is_empty() {
            return cookies;
        }
    }

    let mut cookies = Vec::new();
    let header = if text
        .get(..7)
        .is_some_and(|prefix| prefix.eq_ignore_ascii_case("cookie:"))
    {
        &text[7..]
    } else {
        text
    };
    for (name, value) in header.split(';').filter_map(|part| part.split_once('=')) {
        if !matches!(
            name.trim().to_ascii_lowercase().as_str(),
            "path"
                | "domain"
                | "expires"
                | "max-age"
                | "secure"
                | "httponly"
                | "samesite"
                | "priority"
                | "version"
                | "comment"
        ) {
            add_cookie(&mut cookies, name, value);
        }
    }
    cookies
}

fn parse_json(source: &str) -> Vec<(String, String)> {
    let Ok(root) = serde_json::from_str::<Value>(source) else {
        return Vec::new();
    };
    let Some(entries) = root.as_array().or_else(|| root["cookies"].as_array()) else {
        return Vec::new();
    };
    fn text(value: &Value) -> std::borrow::Cow<'_, str> {
        match value {
            Value::Null => "".into(),
            Value::String(text) => text.as_str().into(),
            value => value.to_string().into(),
        }
    }
    let mut cookies = Vec::new();
    for entry in entries {
        let domain = text(&entry["domain"]);
        if domain.is_empty() || is_youtube_domain(&domain) {
            add_cookie(&mut cookies, &text(&entry["name"]), &text(&entry["value"]));
        }
    }
    cookies
}

#[derive(Deserialize)]
#[serde(tag = "op", rename_all = "snake_case")]
enum Request {
    Domain {
        domain: String,
    },
    Parse {
        raw: String,
    },
    Clean {
        cookies: Vec<(String, String)>,
    },
    Headers {
        cookies: Vec<(String, String)>,
        seconds: i64,
        origin: String,
    },
}

pub(crate) fn run(payload: Value) -> Result<Value, String> {
    let request: Request = serde_json::from_value(payload).map_err(|error| error.to_string())?;
    Ok(match request {
        Request::Domain { domain } => json!({"matches": is_youtube_domain(&domain)}),
        Request::Parse { raw } => json!({"cookies": parse_cookies(&raw)}),
        Request::Clean { cookies } => {
            let cookies = clean_cookies(cookies);
            json!({"usable": session_secret(&cookies).is_some(), "cookies": cookies})
        }
        Request::Headers {
            cookies,
            seconds,
            origin,
        } => json!({
            "authorization": session_secret(&cookies).map(|secret| authorization(secret, seconds, &origin)).unwrap_or_default(),
            "cookie": cookie_header(&cookies),
            "secret": session_secret(&cookies),
        }),
    })
}
