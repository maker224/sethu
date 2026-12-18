//! Notification adapters.
//!
//! Every supported OS funnels events into the same append-only JSON-lines
//! bridge file. Native integrations write a line per event; the daemon reads
//! new lines and mirrors them to paired devices. This keeps the Rust core
//! completely platform-neutral and makes the native side tiny:
//!
//!   * macOS: a Notification Center / Shortcuts helper or a small Swift
//!     `UNUserNotificationCenter` observer writes lines to the bridge file.
//!   * Windows: a Toast notification listener (WinRT) writes lines.
//!   * Linux: a D-Bus `org.freedesktop.Notifications` monitor writes lines.
//!   * Android: a `NotificationListenerService` writes lines (it can see all
//!     notifications, including calls and messages, with user consent).
//!   * iOS: a Notification Service Extension can only see notifications for
//!     its own app; system-wide capture is not permitted by the platform.
//!
//! Lines are JSON objects with the fields of `Notification`; missing fields
//! get sensible defaults. The `notify` CLI command writes the same format,
//! which is useful for testing without a native helper.

use crate::config::Config;
use serde_json::Value;
use sethu_core::notification::{new_event_id, now_ms, Notification, NotificationCategory};
use std::{collections::HashSet, io::Write, path::Path, time::Duration};
use tokio::{io::AsyncBufReadExt, time::sleep};
use tracing::{debug, warn};

/// Convert a bridge line into a notification, filling in defaults.
pub fn parse_notification(line: &str) -> Option<Notification> {
    let value: Value = serde_json::from_str(line).ok()?;
    let object = value.as_object()?;
    let text = |key: &str| {
        object
            .get(key)
            .and_then(Value::as_str)
            .unwrap_or("")
            .to_string()
    };
    let category = match text("category").to_lowercase().as_str() {
        "call" => NotificationCategory::Call,
        "message" => NotificationCategory::Message,
        "app" => NotificationCategory::App,
        "system" => NotificationCategory::System,
        _ => NotificationCategory::Other,
    };
    let title = text("title");
    let body = text("body");
    if title.is_empty() && body.is_empty() {
        return None;
    }
    Some(Notification {
        id: {
            let id = text("id");
            if id.is_empty() {
                new_event_id()
            } else {
                id
            }
        },
        ts_ms: object
            .get("ts_ms")
            .and_then(Value::as_i64)
            .unwrap_or_else(now_ms),
        category,
        app: {
            let app = text("app");
            if app.is_empty() {
                "unknown".to_string()
            } else {
                app
            }
        },
        title,
        body,
        sender: object
            .get("sender")
            .and_then(Value::as_str)
            .map(str::to_string),
        raw: Some(line.trim().to_string()),
    })
}

/// Append a notification to the bridge file (used by the CLI and native helpers).
pub fn inject(path: &Path, notification: &Notification) -> std::io::Result<()> {
    let line = serde_json::to_string(notification)
        .map_err(|e| std::io::Error::new(std::io::ErrorKind::InvalidData, e))?;
    let mut file = std::fs::OpenOptions::new().create(true).append(true).open(path)?;
    writeln!(file, "{line}")
}

/// Append a notification received over the paired mobile endpoint, scoped to its token.
pub fn record_mobile(
    config: &Config,
    token: &str,
    notification: &Notification,
) -> std::io::Result<()> {
    let mut value = serde_json::to_value(notification)
        .map_err(|e| std::io::Error::new(std::io::ErrorKind::InvalidData, e))?;
    if let Some(map) = value.as_object_mut() {
        map.insert("from".to_string(), Value::String("mobile".to_string()));
        map.insert(
            "owner_scope".to_string(),
            Value::String(config.device_id.to_hex()),
        );
        map.insert("mobile_token".to_string(), Value::String(token.to_string()));
    }
    let path = config
        .root
        .join(format!("received_mobile_{token}.jsonl"));
    let mut file = std::fs::OpenOptions::new().create(true).append(true).open(path)?;
    writeln!(file, "{}", serde_json::to_string(&value).unwrap())
}

/// Append a received notification to the local history file.
pub fn record_received(config: &Config, from: &str, notification: &Notification) -> std::io::Result<()> {
    let mut value = serde_json::to_value(notification)
        .map_err(|e| std::io::Error::new(std::io::ErrorKind::InvalidData, e))?;
    if let Some(map) = value.as_object_mut() {
        map.insert("from".to_string(), Value::String(from.to_string()));
        map.insert(
            "owner_scope".to_string(),
            Value::String(config.device_id.to_hex()),
        );
    }
    let mut file = std::fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(&config.notifications_out)?;
    writeln!(file, "{}", serde_json::to_string(&value).unwrap())
}

/// Run a native helper command and forward every JSON line it prints.
///
/// Helpers only need to write one notification object per line to stdout. This
/// keeps the Rust core platform-neutral while letting each OS use its own APIs.
pub async fn watch_helper<F, Fut>(command: String, mut on_event: F)
where
    F: FnMut(Notification) -> Fut + Send + 'static,
    Fut: std::future::Future<Output = ()> + Send + 'static,
{
    // Respawn with backoff so a crashed helper comes back on its own.
    let mut backoff = 1u64;
    loop {
        spawn_helper_session(&command, &mut on_event).await;
        warn!(command = %command, backoff_s = backoff, "notification helper exited; respawning");
        tokio::time::sleep(Duration::from_secs(backoff)).await;
        backoff = (backoff * 2).min(60);
    }
}

async fn spawn_helper_session<F, Fut>(command: &str, on_event: &mut F)
where
    F: FnMut(Notification) -> Fut + Send + 'static,
    Fut: std::future::Future<Output = ()> + Send + 'static,
{
    #[cfg(windows)]
    let mut child = match tokio::process::Command::new("cmd").args(["/C", command]).stdout(std::process::Stdio::piped()).spawn() {
        Ok(child) => child,
        Err(e) => {
            warn!(error = %e, "failed to start notification helper");
            return;
        }
    };
    #[cfg(not(windows))]
    let mut child = match tokio::process::Command::new("sh").args(["-c", command]).stdout(std::process::Stdio::piped()).spawn() {
        Ok(child) => child,
        Err(e) => {
            warn!(error = %e, "failed to start notification helper");
            return;
        }
    };

    if let Some(stdout) = child.stdout.take() {
        let mut lines = tokio::io::BufReader::new(stdout).lines();
        loop {
            match lines.next_line().await {
                Ok(Some(line)) => {
                    if let Some(notification) = parse_notification(&line) {
                        on_event(notification).await;
                    }
                }
                Ok(None) => break,
                Err(e) => {
                    warn!(error = %e, "reading notification helper");
                    break;
                }
            }
        }
    }
    let _ = child.wait().await;
    warn!("notification helper session ended");
}

/// Poll the bridge file for new lines forever.
pub async fn watch_bridge<F, Fut>(path: std::path::PathBuf, mut on_event: F)
where
    F: FnMut(Notification) -> Fut + Send + 'static,
    Fut: std::future::Future<Output = ()> + Send + 'static,
{
    let mut offset = 0u64;
    let mut seen: HashSet<String> = HashSet::new();
    loop {
        match read_new_lines(&path, &mut offset) {
            Ok(lines) => {
                for line in lines {
                    if let Some(notification) = parse_notification(&line) {
                        if seen.insert(notification.id.clone()) {
                            if seen.len() > 10_000 {
                                seen.clear();
                            }
                            on_event(notification).await;
                        }
                    } else {
                        debug!("ignoring malformed bridge line");
                    }
                }
            }
            Err(e) => warn!(error = %e, "reading notification bridge"),
        }
        sleep(Duration::from_millis(400)).await;
    }
}

fn read_new_lines(path: &Path, offset: &mut u64) -> std::io::Result<Vec<String>> {
    use std::io::{BufRead, Seek, SeekFrom};
    let mut file = std::fs::File::open(path)?;
    if file.metadata()?.len() < *offset {
        // File was truncated or rotated.
        *offset = 0;
    }
    file.seek(SeekFrom::Start(*offset))?;
    let mut lines = Vec::new();
    let mut reader = std::io::BufReader::new(file);
    loop {
        let mut line = String::new();
        if reader.read_line(&mut line)? == 0 {
            break;
        }
        *offset += line.len() as u64;
        if !line.trim().is_empty() {
            lines.push(line);
        }
    }
    Ok(lines)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_bridge_line() {
        let line = r#"{"category":"call","app":"com.apple.FaceTime","title":"Incoming call","body":"Alice","sender":"Alice"}"#;
        let n = parse_notification(line).unwrap();
        assert_eq!(n.category, NotificationCategory::Call);
        assert_eq!(n.sender.as_deref(), Some("Alice"));
        assert!(parse_notification(r#"{"title":""}"#).is_none());
    }
}
