//! Keys and sealed payloads of the sync account, for clients that link the core directly.
//! `sync.rs` holds the contract; nothing here may define a second one.

use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine};
use serde_json::{json, Value};

pub use crate::sync::unhex as key_from_hex;
use crate::sync::{self, hex, Reply};
pub use crate::sync::{
    normalize_username, recovery_encode, unwrap_account_key, wrap_account_key,
    wrap_account_key_recovery,
};

const SALT_BYTES: usize = 16;

#[derive(Clone, Copy)]
pub enum KeyRole {
    Auth,
    Kek,
    Data,
    RecoveryAuth,
    RecoveryKek,
}

#[derive(Clone, Copy)]
pub enum BlobKind {
    Delta = 1,
    Snapshot = 2,
}

/// The key derivation new passwords use, as the server stores it.
pub fn default_kdf() -> Value {
    json!({"alg": "argon2id", "m_kib": 64 * 1024, "t": 3, "p": 1})
}

pub fn new_salt() -> Result<Vec<u8>, String> {
    sync::random(SALT_BYTES)
}

pub fn new_recovery_key() -> Result<Vec<u8>, String> {
    sync::random(sync::RECOVERY_BYTES)
}

/// Deliberately slow; never call it on a UI thread.
pub fn master_key(password: &str, salt: &[u8], kdf: &Value) -> Result<[u8; 32], String> {
    sync::password_master(
        &json!({
            "password": password, "mKiB": kdf["m_kib"],
            "iterations": kdf["t"], "parallelism": kdf["p"],
        }),
        salt,
    )
}

pub fn role_key(key: &[u8], role: KeyRole) -> Result<Vec<u8>, String> {
    sync::derive(
        key,
        match role {
            KeyRole::Auth => sync::CTX_AUTH,
            KeyRole::Kek => sync::CTX_KEK,
            KeyRole::Data => sync::CTX_DATA,
            KeyRole::RecoveryAuth => sync::CTX_RECOVERY_AUTH,
            KeyRole::RecoveryKek => sync::CTX_RECOVERY_KEK,
        },
    )
}

pub fn encode_blob(
    data_key: &[u8],
    account_id: &str,
    kind: BlobKind,
    epoch: i64,
    payload: &Value,
) -> Result<Vec<u8>, String> {
    let bytes = serde_json::to_vec(payload).map_err(|error| error.to_string())?;
    blob("blob_encode", data_key, account_id, kind, epoch, &bytes)
}

pub fn decode_blob(
    data_key: &[u8],
    account_id: &str,
    kind: BlobKind,
    epoch: i64,
    blob_bytes: &[u8],
) -> Result<Value, String> {
    let bytes = blob("blob_decode", data_key, account_id, kind, epoch, blob_bytes)?;
    serde_json::from_slice(&bytes).map_err(|error| error.to_string())
}

fn blob(
    action: &str,
    data_key: &[u8],
    account_id: &str,
    kind: BlobKind,
    epoch: i64,
    bytes: &[u8],
) -> Result<Vec<u8>, String> {
    let request = json!({
        "action": action, "dataKeyHex": hex(data_key), "accountIdHex": account_id,
        "kind": kind as u8, "epoch": epoch,
    });
    match sync::run(&request, bytes)? {
        Reply::Bytes(bytes) => Ok(bytes),
        Reply::Json(_) => Err("blob: no bytes".into()),
    }
}

/// Binary fields as the server's JSON carries them.
pub fn to_wire(bytes: &[u8]) -> String {
    URL_SAFE_NO_PAD.encode(bytes)
}

pub fn from_wire(text: &str) -> Result<Vec<u8>, String> {
    URL_SAFE_NO_PAD
        .decode(text.trim_end_matches('='))
        .map_err(|error| error.to_string())
}
