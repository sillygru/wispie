//! Registration and recovery exchanges over an injected authenticated transport.

use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AccountMode {
    Register,
    Recover,
}

#[derive(Deserialize, Serialize)]
pub struct PendingAccount {
    pub account_id: String,
    pub account_key_hex: String,
    pub recovery_key: Option<String>,
}

#[derive(Serialize)]
#[serde(tag = "step", rename_all = "snake_case")]
pub enum AccountStep {
    Exchange {
        endpoint: &'static str,
        body: Option<Value>,
        bearer: Option<String>,
        pending: Option<PendingAccount>,
    },
    Complete {
        account: PendingAccount,
        access_token: String,
        refresh_token: String,
    },
    RegistrationClosed,
    InvalidServer,
}

#[derive(Deserialize)]
pub struct AccountInput {
    pub mode: AccountMode,
    pub username: String,
    pub password: String,
    pub recovery_key: Option<String>,
    pub kdf: Value,
    pub device_label: Option<String>,
    pub completed_endpoint: Option<String>,
    pub response: Option<Value>,
    pub pending: Option<PendingAccount>,
}

pub fn advance(input: AccountInput) -> Result<AccountStep, String> {
    let exchange = |endpoint, body, bearer, pending| AccountStep::Exchange {
        endpoint,
        body,
        bearer,
        pending,
    };
    let reply = input.response.unwrap_or(Value::Null);
    match (input.mode, input.completed_endpoint.as_deref()) {
        (AccountMode::Register, None) => Ok(exchange("info", None, None, None)),
        (AccountMode::Register, Some("info")) => {
            if reply["name"] != "wispie-sync" {
                return Ok(AccountStep::InvalidServer);
            }
            if reply["registration_open"] != true {
                return Ok(AccountStep::RegistrationClosed);
            }
            Ok(exchange(
                "register_begin",
                Some(json!({"username": input.username})),
                None,
                None,
            ))
        }
        (AccountMode::Register, Some("register_begin")) => {
            let id = field(&reply, "account_id")?;
            let challenge = field(&reply["pow"], "challenge")?;
            let keys = crate::sync::register_account(&json!({
                "accountId": id, "challenge": challenge, "bits": reply["pow"]["bits"],
                "password": input.password, "mKiB": input.kdf["m_kib"],
                "iterations": input.kdf["t"], "parallelism": input.kdf["p"],
            }))?;
            let mut body = json!({
                "account_id": id, "username": input.username, "pow_nonce": keys["proof"],
                "pow_challenge": challenge, "kdf": input.kdf,
                "salt": wire_hex(&keys, "saltHex")?, "auth_key": wire_hex(&keys, "authKeyHex")?,
                "recovery_auth": wire_hex(&keys, "recoveryAuthHex")?,
                "wrapped_by_pw": wire_hex(&keys, "wrappedByPasswordHex")?,
                "wrapped_by_rk": wire_hex(&keys, "wrappedByRecoveryHex")?,
            });
            if let Some(label) = input.device_label {
                body["device_label"] = json!(label);
            }
            Ok(exchange(
                "register_finish",
                Some(body),
                None,
                Some(PendingAccount {
                    account_id: id.into(),
                    account_key_hex: field(&keys, "accountKeyHex")?.into(),
                    recovery_key: Some(field(&keys, "recoveryText")?.into()),
                }),
            ))
        }
        (AccountMode::Recover, None) => {
            let keys = crate::sync::prepare_recovery(
                input
                    .recovery_key
                    .as_deref()
                    .ok_or("missing recovery key")?,
            )?;
            Ok(exchange(
                "recover_begin",
                Some(json!({
                    "username": input.username,
                    "recovery_auth": wire_hex(&keys, "authHex")?,
                })),
                None,
                None,
            ))
        }
        (AccountMode::Recover, Some("recover_begin")) => {
            let id = field(&reply, "account_id")?;
            let recovery = crate::sync::prepare_recovery(
                input
                    .recovery_key
                    .as_deref()
                    .ok_or("missing recovery key")?,
            )?;
            let wrapped = URL_SAFE_NO_PAD
                .decode(field(&reply, "wrapped_by_rk")?.trim_end_matches('='))
                .map_err(|_| "invalid recovery account wrap")?;
            let keys = crate::sync::recover_account(&json!({
                "accountId": id, "sealedHex": crate::sync::hex(&wrapped),
                "recoveryKeyHex": recovery["keyHex"], "password": input.password,
                "mKiB": input.kdf["m_kib"], "iterations": input.kdf["t"],
                "parallelism": input.kdf["p"],
            }))?;
            Ok(exchange(
                "recover_finish",
                Some(json!({
                    "salt": wire_hex(&keys, "saltHex")?, "kdf": input.kdf,
                    "auth_key": wire_hex(&keys, "authKeyHex")?,
                    "wrapped_by_pw": wire_hex(&keys, "wrappedHex")?,
                })),
                Some(field(&reply, "recover_token")?.into()),
                Some(PendingAccount {
                    account_id: id.into(),
                    account_key_hex: field(&keys, "accountKeyHex")?.into(),
                    recovery_key: None,
                }),
            ))
        }
        (AccountMode::Register, Some("register_finish"))
        | (AccountMode::Recover, Some("recover_finish")) => Ok(AccountStep::Complete {
            account: input.pending.ok_or("missing pending sync account")?,
            access_token: field(&reply, "access_token")?.into(),
            refresh_token: field(&reply, "refresh_token")?.into(),
        }),
        _ => Err("unexpected sync account exchange".into()),
    }
}

fn field<'a>(value: &'a Value, key: &str) -> Result<&'a str, String> {
    value[key]
        .as_str()
        .ok_or_else(|| format!("missing sync account field {key}"))
}

fn wire_hex(value: &Value, key: &str) -> Result<String, String> {
    Ok(URL_SAFE_NO_PAD.encode(crate::sync::unhex(field(value, key)?)?))
}

const PASSWORD_MIN: usize = 10;
const COMMON_PASSWORDS: &[&str] = &[
    "password",
    "password1",
    "password123",
    "1234567890",
    "0123456789",
    "12345678910",
    "qwertyuiop",
    "qwerty12345",
    "qwerty123456",
    "iloveyou123",
    "letmein1234",
    "welcome1234",
    "admin12345",
    "abc1234567",
    "abcdefghij",
    "passw0rd123",
    "changeme123",
    "trustno1234",
    "monkey12345",
    "dragon12345",
    "football123",
    "baseball123",
    "superman123",
    "master12345",
    "princess123",
    "sunshine123",
    "1q2w3e4r5t",
    "1qaz2wsx3edc",
    "asdfghjkl1",
    "zxcvbnm1234",
];

pub enum PasswordProblem {
    TooShort,
    TooCommon,
}

/// Why a new password is refused; the server never sees it, so only the client can check.
pub fn password_problem(password: &str) -> Option<PasswordProblem> {
    if password.encode_utf16().count() < PASSWORD_MIN {
        return Some(PasswordProblem::TooShort);
    }
    let mut letters = password.chars();
    let first = letters.next();
    let repeated = letters.all(|letter| Some(letter) == first);
    (repeated || COMMON_PASSWORDS.contains(&password.to_lowercase().as_str()))
        .then_some(PasswordProblem::TooCommon)
}

/// Checks a name that `normalize_username` already cleaned.
pub fn valid_username(name: &str) -> bool {
    (3..=32).contains(&name.len())
        && name
            .bytes()
            .all(|byte| matches!(byte, b'a'..=b'z' | b'0'..=b'9' | b'.' | b'_' | b'-'))
}

/// Hosts that may be reached over plain http: this machine and private networks.
pub fn private_host(host: &str) -> bool {
    use std::net::IpAddr;
    let host = host
        .trim_start_matches('[')
        .trim_end_matches(']')
        .to_lowercase();
    if host == "localhost"
        || [".localhost", ".local", ".ts.net"]
            .iter()
            .any(|suffix| host.ends_with(suffix))
    {
        return true;
    }
    match host.parse::<IpAddr>() {
        Ok(IpAddr::V4(ip)) => {
            let [a, b, ..] = ip.octets();
            // 100.64/10 is where Tailscale puts its nodes; it is not publicly routable.
            ip.is_loopback()
                || ip.is_private()
                || ip.is_link_local()
                || (a == 100 && (64..=127).contains(&b))
        }
        Ok(IpAddr::V6(ip)) => {
            let first = ip.segments()[0];
            ip.is_loopback() || (first & 0xfe00) == 0xfc00 || (first & 0xffc0) == 0xfe80
        }
        Err(_) => false,
    }
}
