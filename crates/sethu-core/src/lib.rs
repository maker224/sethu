//! Platform-agnostic core of Sethu.
//!
//! This crate has no OS-specific dependencies and no async runtime. It defines
//! the identity, notification and transfer models plus the wire protocol used
//! by every platform client.

pub mod identity;
pub mod notification;
pub mod protocol;
pub mod signaling;
pub mod transfer;

pub use identity::{DeviceId, DeviceInfo, OsKind};
pub use notification::{Notification, NotificationCategory};
pub use protocol::{decode, encode, Frame};
pub use transfer::{FileManifest, TransferId};
