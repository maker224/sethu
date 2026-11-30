//! Local state: identity, certificates, bridge files and inbox.

use anyhow::{Context, Result};
use sethu_core::identity::{DeviceId, DeviceInfo, OsKind};
use std::{net::SocketAddr, path::PathBuf};

pub const CONTROL_HOST: &str = "127.0.0.1";
pub const CONTROL_PORT: u16 = 9700;
/// HTTP endpoint native/mobile helpers can POST notifications to.
pub const NOTIFY_HTTP_PORT: u16 = 9702;

/// Local control address. `SETHU_CONTROL_PORT` allows several daemons on one
/// host, which is handy for testing and for multi-account setups.
pub fn control_addr() -> SocketAddr {
    let port = std::env::var("SETHU_CONTROL_PORT")
        .ok()
        .and_then(|s| s.parse::<u16>().ok())
        .unwrap_or(CONTROL_PORT);
    format!("{CONTROL_HOST}:{port}")
        .parse()
        .expect("valid control address")
}

#[derive(Clone, Debug)]
pub struct Config {
    pub root: PathBuf,
    /// Isolated session/profile name.
    pub profile: String,
    pub device_id: DeviceId,
    pub device_info: DeviceInfo,
    pub cert_path: PathBuf,
    pub key_path: PathBuf,
    /// Append JSON-lines here to inject a notification from any platform.
    pub notifications_in: PathBuf,
    /// Notifications received from paired devices are appended here.
    pub notifications_out: PathBuf,
    pub inbox: PathBuf,
    pub progress_dir: PathBuf,
    /// Append-only record of completed/cancelled transfers for UI history.
    pub transfers_log: PathBuf,
    /// Device ids explicitly marked as belonging to the same person.
    pub trusted_path: PathBuf,
    /// Token issued to the paired mobile device.
    pub mobile_token_path: PathBuf,
    /// Files waiting to be picked up by the paired mobile device.
    pub mobile_outbox: PathBuf,
}

impl Config {
    pub fn load() -> Result<Self> {
        let root = match std::env::var("SETHU_HOME") {
            Ok(path) => PathBuf::from(path),
            Err(_) => {
                let base = dirs::home_dir()
                    .context("cannot determine home directory")?
                    .join(".sethu");
                match std::env::var("SETHU_PROFILE") {
                    Ok(profile) if !profile.trim().is_empty() => base
                        .join("profiles")
                        .join(safe_component(profile.trim())),
                    _ => base,
                }
            }
        };
        std::fs::create_dir_all(&root)?;
        let inbox = root.join("inbox");
        let progress_dir = root.join("progress");
        std::fs::create_dir_all(&inbox)?;
        std::fs::create_dir_all(root.join("mobile_outbox"))?;
        std::fs::create_dir_all(&progress_dir)?;

        let id_path = root.join("device_id");
        let device_id = match std::fs::read_to_string(&id_path) {
            Ok(text) => DeviceId::from_hex(text.trim())
                .with_context(|| format!("invalid device id in {}", id_path.display()))?,
            Err(_) => {
                let id = DeviceId::random();
                std::fs::write(&id_path, id.to_hex())?;
                id
            }
        };

        let name = std::env::var("SETHU_NAME")
            .unwrap_or_else(|_| hostname().unwrap_or_else(|| "sethu-device".to_string()));
        let device_info = DeviceInfo {
            id: device_id,
            name,
            os: OsKind::current(),
            app_version: env!("CARGO_PKG_VERSION").to_string(),
        };

        let notifications_in = root.join("notifications.jsonl");
        let notifications_out = root.join("received.jsonl");
        for path in [&notifications_in, &notifications_out] {
            if !path.exists() {
                std::fs::write(path, "")?;
            }
        }

        let transfers_log = root.join("transfers.jsonl");
        let trusted_path = root.join("trusted_peers.json");
        let profile = std::env::var("SETHU_PROFILE")
            .ok()
            .map(|p| p.trim().to_string())
            .filter(|p| !p.is_empty())
            .unwrap_or_else(|| "default".to_string());

        let mobile_token_path = root.join("mobile_token");
        let mobile_outbox = root.join("mobile_outbox");
        Ok(Self {
            profile,
            cert_path: root.join("cert.der"),
            key_path: root.join("key.der"),
            root,
            device_id,
            device_info,
            notifications_in,
            notifications_out,
            transfers_log,
            trusted_path,
            mobile_token_path,
            mobile_outbox,
            inbox,
            progress_dir,
        })
    }

    /// Progress file for a transfer, keyed by peer id and transfer id.
    pub fn progress_path(&self, peer: &str, transfer: &str) -> PathBuf {
        self.progress_dir.join(format!("{peer}_{transfer}.json"))
    }

    /// Destination directory for an incoming transfer, scoped to the sending device.
    pub fn transfer_dir(&self, peer: &str, name: &str, transfer: &str) -> PathBuf {
        self.inbox
            .join(safe_component(peer))
            .join(format!("{name}_{}", &transfer[..8.min(transfer.len())]))
    }
}

fn hostname() -> Option<String> {
    std::process::Command::new("hostname")
        .output()
        .ok()
        .map(|o| String::from_utf8_lossy(&o.stdout).trim().to_string())
        .filter(|s| !s.is_empty())
}

pub fn safe_component(name: &str) -> String {
    let filtered: String = name
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '-' || c == '_' || c == '.' {
                c
            } else {
                '_'
            }
        })
        .collect();
    let filtered = filtered.trim_matches('.').to_string();
    if filtered.is_empty() {
        "transfer".to_string()
    } else {
        filtered
    }
}

