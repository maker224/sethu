//! A single, platform-neutral notification event.
//!
//! Every OS has a different source for these (macOS Notification Center,
//! Windows Toast notifications, Linux D-Bus, Android NotificationListenerService,
//! iOS Notification Service Extension). The daemon only ever deals with this
//! type; platform adapters translate into it.

use serde::{Deserialize, Serialize};
use std::time::{SystemTime, UNIX_EPOCH};

/// Broad bucket used by the receiving UI to pick an icon and sound policy.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum NotificationCategory {
    Call,
    Message,
    App,
    System,
    #[default]
    Other,
}

/// A notification observed on one device and mirrored to paired devices.
///
/// `raw` carries the original platform payload (JSON from a bridge app, for
/// example) so nothing is lost even if this version does not understand it.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Notification {
    /// Stable id, used for deduplication and acknowledgements.
    pub id: String,
    /// Unix time in milliseconds when the event was observed.
    pub ts_ms: i64,
    pub category: NotificationCategory,
    /// Bundle id / package name / process name where available.
    pub app: String,
    pub title: String,
    pub body: String,
    /// For calls and messages: caller or sender identity.
    pub sender: Option<String>,
    /// Original platform payload, if any.
    pub raw: Option<String>,
}

impl Notification {
    pub fn new(
        category: NotificationCategory,
        app: impl Into<String>,
        title: impl Into<String>,
        body: impl Into<String>,
    ) -> Self {
        Self {
            id: new_event_id(),
            ts_ms: now_ms(),
            category,
            app: app.into(),
            title: title.into(),
            body: body.into(),
            sender: None,
            raw: None,
        }
    }

    /// True when this event should be mirrored. Sensitive payload filtering
    /// belongs in the platform adapter, not in the transport.
    pub fn is_syncable(&self) -> bool {
        !(self.title.is_empty() && self.body.is_empty())
    }
}

pub fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

pub fn new_event_id() -> String {
    let mut bytes = [0u8; 12];
    rand::RngCore::fill_bytes(&mut rand::thread_rng(), &mut bytes);
    let mut out = String::with_capacity(24);
    for b in bytes {
        out.push_str(&format!("{b:02x}"));
    }
    out
}
