//! Signing in and out of a sync account, and the keys that stay on this device.

use serde_json::{Value, json};
use wispie_core::{
    sync_account::{
        AccountInput, AccountMode, AccountStep, PasswordProblem, advance, password_problem,
        valid_username,
    },
    sync_crypto::{
        KeyRole, default_kdf, from_wire, key_from_hex, master_key, new_recovery_key, new_salt,
        normalize_username, recovery_encode, role_key, to_wire, unwrap_account_key,
        wrap_account_key, wrap_account_key_recovery,
    },
    sync_transport::Endpoint,
};

use super::api::{Api, ApiError, SaveTokens, Tokens, text};
use crate::{labels, secrets::Secrets, settings::Settings};

pub const DEFAULT_SERVER: &str = "https://wispie-api.gru0.dev";
const SECRET: &str = "wispie-sync";
const SERVER: &str = "sync_server_url";
const USERNAME: &str = "sync_username";
const ACCOUNT_ID: &str = "sync_account_id";

type Result<T> = std::result::Result<T, ApiError>;

pub struct Account {
    pub server: String,
    pub username: String,
    pub id: String,
    pub api: Api,
    key: Vec<u8>,
    secrets: Secrets,
}

pub enum SignIn {
    Create,
    LogIn,
    Recover { key: String },
}

/// The server last signed in to, which logging out keeps.
pub fn saved_server(settings: &Settings) -> Option<String> {
    Some(settings.shared(SERVER)?.as_str()?.to_owned())
}

/// Why a username or password cannot be used, before anything is sent.
pub fn check_credentials(mode: &SignIn, username: &str, password: &str) -> Option<&'static str> {
    if !valid_username(&normalize_username(username)) {
        return Some(labels::SYNC_BAD_USERNAME);
    }
    match mode {
        SignIn::LogIn => password.is_empty().then_some(labels::SYNC_ENTER_PASSWORD),
        _ => check_password(password),
    }
}

pub fn check_password(password: &str) -> Option<&'static str> {
    password_problem(password).map(|problem| match problem {
        PasswordProblem::TooShort => labels::SYNC_PASSWORD_SHORT,
        PasswordProblem::TooCommon => labels::SYNC_PASSWORD_COMMON,
    })
}

fn keychain(error: String) -> ApiError {
    ApiError::new(
        0,
        "keychain",
        labels::KEYCHAIN_ERROR.replace("{error}", &error),
    )
}

fn secret(id: &str, key: &[u8], tokens: Option<&Tokens>) -> Vec<u8> {
    json!({
        "account_id": id, "account_key": to_wire(key),
        "access": tokens.map(|tokens| &tokens.access),
        "refresh": tokens.map(|tokens| &tokens.refresh),
    })
    .to_string()
    .into_bytes()
}

impl Account {
    /// The account signed in on an earlier run.
    pub fn load(secrets: &Secrets) -> Result<Option<Self>> {
        let settings = Settings::load()?;
        let saved = |key| Some(settings.shared(key)?.as_str()?.to_owned());
        let (Some(server), Some(username), Some(id)) =
            (saved(SERVER), saved(USERNAME), saved(ACCOUNT_ID))
        else {
            return Ok(None);
        };
        let Some(stored) = secrets.read(SECRET).map_err(keychain)? else {
            return Ok(None);
        };
        let stored: Value = serde_json::from_slice(&stored).unwrap_or_default();
        // The Flutter app may have signed in to another account since; its key is its own.
        if stored["account_id"] != id.as_str() {
            return Ok(None);
        }
        let key = from_wire(&text(&stored, "account_key")?)?;
        let tokens = stored["access"]
            .as_str()
            .zip(stored["refresh"].as_str())
            .map(|(access, refresh)| Tokens {
                access: access.to_owned(),
                refresh: refresh.to_owned(),
            });
        Self::open(server, username, id, key, tokens, secrets.clone()).map(Some)
    }

    fn open(
        server: String,
        username: String,
        id: String,
        key: Vec<u8>,
        tokens: Option<Tokens>,
        secrets: Secrets,
    ) -> Result<Self> {
        let save: SaveTokens = {
            let (id, key, secrets) = (id.clone(), key.clone(), secrets.clone());
            Box::new(move |tokens| secrets.write(SECRET, secret(&id, &key, tokens)))
        };
        Ok(Self {
            api: Api::new(&server, tokens, Some(save))?,
            server,
            username,
            id,
            key,
            secrets,
        })
    }

    /// Keeps a new session. Without a working keychain there is none.
    fn establish(
        server: &str,
        username: String,
        id: String,
        key: Vec<u8>,
        tokens: Tokens,
        secrets: &Secrets,
    ) -> Result<Self> {
        secrets
            .write(SECRET, secret(&id, &key, Some(&tokens)))
            .map_err(keychain)?;
        let server = server.trim().to_owned();
        Settings::save_shared([
            (SERVER, json!(server)),
            (USERNAME, json!(username)),
            (ACCOUNT_ID, json!(id)),
        ])?;
        Self::open(server, username, id, key, Some(tokens), secrets.clone())
    }

    /// Returns the account, and the recovery key of a new one, which is never stored.
    pub fn sign_in(
        mode: SignIn,
        server: &str,
        username: &str,
        password: &str,
        secrets: &Secrets,
    ) -> Result<(Self, Option<String>)> {
        let username = normalize_username(username);
        let (mode, recovery_key) = match mode {
            SignIn::LogIn => {
                return Self::log_in(server, username, password, secrets)
                    .map(|account| (account, None));
            }
            SignIn::Create => (AccountMode::Register, None),
            SignIn::Recover { key } => (AccountMode::Recover, Some(key)),
        };
        let api = Api::new(server, None, None)?;
        let mut completed = None;
        let mut response = None;
        let mut pending = None;
        loop {
            let step = advance(AccountInput {
                mode,
                username: username.clone(),
                password: password.to_owned(),
                recovery_key: recovery_key.clone(),
                kdf: default_kdf(),
                device_label: None,
                completed_endpoint: completed.take(),
                response: response.take(),
                pending: pending.take(),
            })?;
            match step {
                AccountStep::Exchange {
                    endpoint,
                    body,
                    bearer,
                    pending: next,
                } => {
                    let route: Endpoint = serde_json::from_value(json!(endpoint))
                        .map_err(|error| error.to_string())?;
                    response = Some(api.exchange(route, None, body.as_ref(), bearer.as_deref())?);
                    completed = Some(endpoint.to_owned());
                    pending = next;
                }
                AccountStep::Complete {
                    account,
                    access_token,
                    refresh_token,
                } => {
                    let session = Self::establish(
                        server,
                        username,
                        account.account_id,
                        key_from_hex(&account.account_key_hex)?,
                        Tokens {
                            access: access_token,
                            refresh: refresh_token,
                        },
                        secrets,
                    )?;
                    return Ok((session, account.recovery_key));
                }
                AccountStep::RegistrationClosed => {
                    return Err(ApiError::new(
                        403,
                        "registration_closed",
                        labels::SYNC_REGISTRATION_CLOSED,
                    ));
                }
                AccountStep::InvalidServer => {
                    return Err(ApiError::new(0, "not_wispie", labels::SYNC_NOT_WISPIE));
                }
            }
        }
    }

    fn log_in(server: &str, username: String, password: &str, secrets: &Secrets) -> Result<Self> {
        let api = Api::new(server, None, None)?;
        let master = login_key(&api, &username, password)?;
        let body = json!({
            "username": username,
            "auth_key": to_wire(&role_key(&master, KeyRole::Auth)?),
        });
        let reply = api.json(Endpoint::Login, Some(&body))?;
        let id = text(&reply, "account_id")?;
        let wrapped = from_wire(&text(&reply, "wrapped_by_pw")?)?;
        let key = unwrap_account_key(&role_key(&master, KeyRole::Kek)?, &wrapped, &id)?;
        Self::establish(server, username, id, key, Tokens::read(&reply)?, secrets)
    }

    pub fn data_key(&self) -> Result<Vec<u8>> {
        Ok(role_key(&self.key, KeyRole::Data)?)
    }

    fn auth_key(&self, password: &str) -> Result<String> {
        let master = login_key(&self.api, &self.username, password)?;
        Ok(to_wire(&role_key(&master, KeyRole::Auth)?))
    }

    pub fn change_password(&self, current: &str, next: &str) -> Result<()> {
        let current = self.auth_key(current)?;
        let salt = new_salt()?;
        let kdf = default_kdf();
        let master = master_key(next, &salt, &kdf)?;
        let wrapped = wrap_account_key(&role_key(&master, KeyRole::Kek)?, &self.key, &self.id)?;
        let body = json!({
            "current_auth_key": current, "salt": to_wire(&salt), "kdf": kdf,
            "auth_key": to_wire(&role_key(&master, KeyRole::Auth)?),
            "wrapped_by_pw": to_wire(&wrapped),
        });
        self.api
            .json(Endpoint::ChangePassword, Some(&body))
            .map(drop)
    }

    /// Replaces the recovery key; the old one stops working.
    pub fn replace_recovery_key(&self, password: &str) -> Result<String> {
        let current = self.auth_key(password)?;
        let recovery = new_recovery_key()?;
        let kek = role_key(&recovery, KeyRole::RecoveryKek)?;
        let wrapped = wrap_account_key_recovery(&kek, &self.key, &self.id)?;
        let body = json!({
            "current_auth_key": current,
            "recovery_auth": to_wire(&role_key(&recovery, KeyRole::RecoveryAuth)?),
            "wrapped_by_rk": to_wire(&wrapped),
        });
        self.api.json(Endpoint::ReplaceRecovery, Some(&body))?;
        Ok(recovery_encode(&recovery)?)
    }

    /// Forgets the account here even when the server cannot be told.
    pub fn log_out(&self) -> Result<()> {
        let _ = self.api.log_out();
        self.forget()
    }

    /// Deletes the cloud account; what is on this device stays.
    pub fn delete(&self, password: &str) -> Result<()> {
        let body = json!({"auth_key": self.auth_key(password)?});
        self.api.json(Endpoint::DeleteAccount, Some(&body))?;
        self.forget()
    }

    fn forget(&self) -> Result<()> {
        let removed = self.secrets.delete(SECRET).map_err(keychain);
        Settings::save_shared([(USERNAME, Value::Null), (ACCOUNT_ID, Value::Null)])?;
        removed
    }
}

fn login_key(api: &Api, username: &str, password: &str) -> Result<[u8; 32]> {
    let reply = api.json(Endpoint::Prelogin, Some(&json!({"username": username})))?;
    let salt = from_wire(&text(&reply, "salt")?)?;
    Ok(master_key(password, &salt, &reply["kdf"])?)
}
