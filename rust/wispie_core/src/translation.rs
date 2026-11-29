use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

fn script(text: &str) -> usize {
    let ranges = [
        '\u{3040}'..='\u{30ff}',
        '\u{ac00}'..='\u{d7af}',
        '\u{4e00}'..='\u{9faf}',
        '\u{0400}'..='\u{04ff}',
        '\u{0600}'..='\u{06ff}',
        '\u{0900}'..='\u{097f}',
        '\u{0370}'..='\u{03ff}',
        '\u{0e00}'..='\u{0e7f}',
    ];
    ranges
        .iter()
        .position(|range| text.chars().any(|c| range.contains(&c)))
        .unwrap_or(ranges.len())
}

pub fn batch_ends<'a>(lines: impl IntoIterator<Item = &'a str>) -> Vec<usize> {
    let mut ends = Vec::new();
    let mut current_script = None;
    let mut current_chars = 0;
    let mut count = 0;
    for line in lines {
        let script = script(line);
        let chars = line.encode_utf16().count() + 1;
        if current_script.is_some_and(|current| current != script || current_chars + chars > 1800) {
            ends.push(count);
            current_chars = 0;
        }
        current_script = Some(script);
        current_chars += chars;
        count += 1;
    }
    if count != 0 {
        ends.push(count);
    }
    ends
}

#[derive(Serialize)]
#[serde(tag = "provider", rename_all = "snake_case")]
pub enum Provider<'a> {
    GoogleGtx,
    GoogleClients5,
    Lingva { host: &'a str },
    MyMemory,
}

pub fn providers<'a>(query: &str, hosts: &'a [String]) -> Vec<Provider<'a>> {
    let mut providers = vec![Provider::GoogleGtx, Provider::GoogleClients5];
    providers.extend(hosts.iter().map(|host| Provider::Lingva { host }));
    if query.encode_utf16().take(451).count() <= 450 {
        providers.push(Provider::MyMemory);
    }
    providers
}

pub fn split_batch(text: &str, expected: usize) -> Option<Vec<String>> {
    let normalized = text.replace("\r\n", "\n").replace('\r', "\n");
    let lines: Vec<_> = normalized.split('\n').map(str::to_owned).collect();
    (lines.len() == expected).then_some(lines)
}

#[derive(Deserialize)]
#[serde(tag = "op", rename_all = "snake_case")]
enum Request {
    Batches {
        lines: Vec<String>,
    },
    Providers {
        query: String,
        hosts: Vec<String>,
    },
    SplitBatch {
        text: String,
        expected: usize,
    },
    Requests {
        query: String,
        source: String,
        target: String,
        hosts: Vec<String>,
    },
    ParseResponse {
        provider: String,
        body: String,
    },
    LyricsNeedTranslation {
        lyrics: String,
        target: String,
    },
    PlanLyrics {
        lyrics: String,
        target: String,
    },
    ReassembleLyrics {
        lyrics: String,
        target: String,
        translations: Vec<String>,
    },
}

pub(crate) fn run(payload: Value) -> Result<Value, String> {
    let request = serde_json::from_value(payload).map_err(|error| error.to_string())?;
    Ok(match request {
        Request::Requests {
            query,
            source,
            target,
            hosts,
        } => json!({"requests": requests(&query, &source, &target, &hosts)}),
        Request::ParseResponse { provider, body } => {
            let parsed = serde_json::from_str(&body).map_err(|error| error.to_string())?;
            json!({"result": parse_response(&provider, &parsed)})
        }
        Request::LyricsNeedTranslation { lyrics, target } => {
            json!({"needs": lyrics_need_translation(&lyrics, &target)})
        }
        Request::PlanLyrics { lyrics, target } => json!(plan_lyrics(&lyrics, &target)),
        Request::ReassembleLyrics {
            lyrics,
            target,
            translations,
        } => json!({"text": reassemble_lyrics(&lyrics, &target, &translations)}),
        Request::Batches { lines } => json!({"ends": batch_ends(lines.iter().map(String::as_str))}),
        Request::Providers { query, hosts } => json!({"attempts": providers(&query, &hosts)}),
        Request::SplitBatch { text, expected } => json!({"lines": split_batch(&text, expected)}),
    })
}

const USER_AGENT: &str = "WispieMusicPlayer/1.0";
const GOOGLE_AGENT: &str = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36";

#[derive(Serialize)]
pub struct TranslationRequest<'a> {
    #[serde(flatten)]
    pub provider: Provider<'a>,
    pub url: String,
    pub user_agent: &'static str,
    pub form: Option<String>,
}

fn encode(value: &str, form: bool) -> String {
    use std::fmt::Write;
    let mut encoded = String::new();
    for byte in value.bytes() {
        match byte {
            b' ' if form => encoded.push('+'),
            b if b.is_ascii_alphanumeric()
                || b"-_.~".contains(&b)
                || (!form && b"!*'()".contains(&b)) =>
            {
                encoded.push(char::from(b))
            }
            b => {
                let _ = write!(encoded, "%{b:02X}");
            }
        }
    }
    encoded
}

pub fn requests<'a>(
    query: &str,
    source: &str,
    target: &str,
    hosts: &'a [String],
) -> Vec<TranslationRequest<'a>> {
    let sl = encode(source, false);
    let tl = encode(target, false);
    providers(query, hosts).into_iter().map(|provider| {
        let (url, user_agent, form) = match provider {
            Provider::GoogleGtx => {
                let mut url = format!("https://translate.googleapis.com/translate_a/single?client=gtx&sl={sl}&tl={tl}&dt=t");
                let form = if query.encode_utf16().take(1201).count() > 1200 {
                    Some(format!("q={}", encode(query, true)))
                } else {
                    url.push_str("&q=");
                    url.push_str(&encode(query, false));
                    None
                };
                (url, GOOGLE_AGENT, form)
            }
            Provider::GoogleClients5 => (
                format!("https://clients5.google.com/translate_a/t?client=dict-chrome-ex&sl={sl}&tl={tl}"),
                GOOGLE_AGENT, Some(format!("q={}", encode(query, true)))
            ),
            Provider::Lingva {host} => (
                format!("https://{host}/api/v1/{sl}/{tl}/{}", encode(query, false)), USER_AGENT, None
            ),
            Provider::MyMemory => {
                let source = if source == "auto" { "Autodetect" } else { source };
                let langpair = encode(&format!("{source}|{target}"), true);
                (format!("https://api.mymemory.translated.net/get?q={}&langpair={langpair}", encode(query, true)), USER_AGENT, None)
            }
        };
        TranslationRequest { provider, url, user_agent, form }
    }).collect()
}

#[derive(Serialize, Deserialize)]
pub struct TranslationResult {
    pub text: String,
    pub detected: Option<String>,
}

pub fn parse_response(provider: &str, data: &Value) -> Option<TranslationResult> {
    let mut detected = None;
    let text = match provider {
        "lingva" => {
            detected = data["info"]["detectedSource"].as_str();
            data["translation"].as_str()?.to_owned()
        }
        "google_gtx" => {
            detected = data.get(2).and_then(Value::as_str);
            data.get(0)?
                .as_array()?
                .iter()
                .filter_map(|segment| segment.get(0).and_then(Value::as_str))
                .collect()
        }
        "google_clients5" => {
            let first = data.get(0)?;
            let mut text = String::new();
            if first.is_array() {
                for item in data.as_array()? {
                    if let Some(segment) = item.get(0).and_then(Value::as_str) {
                        text.push_str(segment);
                        detected = detected.or_else(|| item.get(1).and_then(Value::as_str));
                    }
                }
            } else if let Some(first) = first.as_str() {
                text.push_str(first);
            }
            detected = detected.or_else(|| data.get(1).and_then(Value::as_str));
            text
        }
        "my_memory" => {
            let reply = data["responseData"]["translatedText"].as_str()?;
            if reply.contains("MYMEMORY WARNING")
                || matches!(
                    reply,
                    "INVALID SOURCE LANGUAGE" | "PLEASE SELECT TWO DISTINCT LANGUAGES"
                )
            {
                return None;
            }
            reply.to_owned()
        }
        _ => return None,
    };
    if text.trim().is_empty() {
        return None;
    }
    Some(TranslationResult {
        text,
        detected: detected.map(str::to_owned),
    })
}

fn target_script(target: &str) -> Option<fn(char) -> bool> {
    Some(match target.to_ascii_lowercase().as_str() {
        "ja" => |c| matches!(c, '\u{3040}'..='\u{30ff}' | '\u{4e00}'..='\u{9faf}'),
        "ko" => |c| matches!(c, '\u{ac00}'..='\u{d7af}'),
        "zh" => |c| matches!(c, '\u{4e00}'..='\u{9faf}'),
        "ru" | "uk" => |c| matches!(c, '\u{0400}'..='\u{04ff}'),
        "ar" => |c| matches!(c, '\u{0600}'..='\u{06ff}'),
        "hi" => |c| matches!(c, '\u{0900}'..='\u{097f}'),
        "el" => |c| matches!(c, '\u{0370}'..='\u{03ff}'),
        "th" => |c| matches!(c, '\u{0e00}'..='\u{0e7f}'),
        _ => return None,
    })
}

fn target_needs(text: &str, script: fn(char) -> bool) -> bool {
    let count = text.chars().filter(|&c| script(c)).count();
    count == 0
        || count * 2
            < text
                .chars()
                .filter(|c| !c.is_whitespace())
                .map(char::len_utf16)
                .sum()
}

fn lyric_content(raw: &str) -> Option<(&str, &str)> {
    use std::sync::LazyLock;
    static TIME: LazyLock<regex::Regex> =
        LazyLock::new(|| regex::Regex::new(r"^((?:\[[0-9]+:[0-9]+\.?[0-9]*\])+)(.*)$").unwrap());
    static META: LazyLock<regex::Regex> =
        LazyLock::new(|| regex::Regex::new(r"^\[[a-zA-Z]+:.+\]$").unwrap());
    let line = raw.trim();
    if line.is_empty() || META.is_match(line) {
        return None;
    }
    let (prefix, text) = if let Some(caps) = TIME.captures(line) {
        (caps.get(1)?.as_str(), caps.get(2)?.as_str().trim())
    } else {
        ("", line)
    };
    (!text.is_empty()).then_some((prefix, text))
}

pub fn lyrics_need_translation(lyrics: &str, target: &str) -> bool {
    use std::sync::LazyLock;
    static FOREIGN: LazyLock<regex::Regex> =
        LazyLock::new(|| regex::Regex::new(r"[^\u{0}-\u{24F}\s0-9\p{P}\p{S}]").unwrap());
    let script = target_script(target);
    lyrics
        .split('\n')
        .filter_map(lyric_content)
        .any(|(_, content)| match script {
            Some(script) => target_needs(content, script),
            None => FOREIGN.find_iter(content).take(3).count() == 3,
        })
}

#[derive(Serialize)]
pub struct LyricTranslationPlan<'a> {
    pub batches: Vec<Vec<&'a str>>,
    pub detected: Option<String>,
}

pub fn plan_lyrics<'a>(lyrics: &'a str, target: &str) -> LyricTranslationPlan<'a> {
    let script = target_script(target);
    let content: Vec<_> = lyrics
        .split('\n')
        .filter_map(lyric_content)
        .map(|(_, text)| text)
        .collect();
    let lines: Vec<_> = content
        .iter()
        .copied()
        .filter(|text| script.is_none_or(|script| target_needs(text, script)))
        .collect();
    let mut start = 0;
    let batches = batch_ends(lines.iter().copied())
        .into_iter()
        .map(|end| {
            let batch = lines[start..end].to_vec();
            start = end;
            batch
        })
        .collect();
    let detected = (!content.is_empty() && lines.is_empty()).then(|| target.to_lowercase());
    LyricTranslationPlan { batches, detected }
}

pub fn reassemble_lyrics(lyrics: &str, target: &str, translated: &[String]) -> String {
    let script = target_script(target);
    let mut translations = translated.iter();
    lyrics
        .split('\n')
        .map(|raw| {
            let Some((prefix, text)) = lyric_content(raw) else {
                return raw.trim_end().to_owned();
            };
            let clean = if script.is_none_or(|script| target_needs(text, script)) {
                translations
                    .next()
                    .map(|translation| translation.split_whitespace().collect::<Vec<_>>().join(" "))
                    .filter(|translation| !translation.is_empty())
            } else {
                None
            };
            format!("{prefix}{}", clean.as_deref().unwrap_or(text))
        })
        .collect::<Vec<_>>()
        .join("\n")
}
