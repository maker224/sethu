//! Wire format for peer-to-peer messages.
//!
//! Each logical message is carried in one QUIC unidirectional stream:
//!
//! ```text
//! +-- magic (4) --+-- version (1) --+-- postcard(payload) --+
//! ```
//!
//! QUIC already provides the length framing, ordering, retransmission and
//! encryption, so no extra length prefix is needed.

use crate::{
    identity::DeviceInfo,
    notification::Notification,
    transfer::{FileManifest, TransferId},
};
use serde::{Deserialize, Serialize};

pub const MAGIC: &[u8; 4] = b"STHU";
pub const VERSION: u8 = 1;
/// Hard cap on a single control frame. File chunks are capped separately.
pub const MAX_FRAME_BYTES: usize = 4 * 1024 * 1024;

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Frame {
    /// First frame on a new connection. Both sides send it; the receiver
    /// verifies that the TLS peer certificate matches `info.id`.
    Hello {
        info: DeviceInfo,
        /// Set when the connection is carried through the relay server.
        relayed: bool,
    },
    /// Notification events observed on the sender.
    Notifications(Vec<Notification>),
    /// Confirmation that events were persisted by the receiver.
    NotificationAck { ids: Vec<String> },
    /// Offer to transfer a file or folder.
    FileOffer { manifest: FileManifest },
    /// Receiver agreed to start (or resume) a transfer at this byte offset.
    FileAccept {
        id: TransferId,
        /// Global offset across all files in manifest order.
        offset: u64,
    },
    /// One chunk of file data. `path` selects the manifest entry.
    FileChunk {
        id: TransferId,
        path: String,
        offset: u64,
        data: Vec<u8>,
    },
    /// All data for one transfer was delivered and verified by the sender.
    FileDone {
        id: TransferId,
        /// CRC32 of the concatenated file contents.
        checksum: u32,
    },
    FileCancel {
        id: TransferId,
        reason: String,
    },
    KeepAlive,
}

pub fn encode(frame: &Frame) -> Result<Vec<u8>, ProtocolError> {
    let payload = postcard::to_allocvec(frame)?;
    let mut out = Vec::with_capacity(5 + payload.len());
    out.extend_from_slice(MAGIC);
    out.push(VERSION);
    out.extend_from_slice(&payload);
    if out.len() > MAX_FRAME_BYTES {
        return Err(ProtocolError::TooLarge(out.len()));
    }
    Ok(out)
}

pub fn decode(bytes: &[u8]) -> Result<Frame, ProtocolError> {
    if bytes.len() < 5 {
        return Err(ProtocolError::TooShort);
    }
    if &bytes[..4] != MAGIC {
        return Err(ProtocolError::BadMagic);
    }
    if bytes[4] != VERSION {
        return Err(ProtocolError::UnsupportedVersion(bytes[4]));
    }
    Ok(postcard::from_bytes(&bytes[5..])?)
}

#[derive(Debug, thiserror::Error)]
pub enum ProtocolError {
    #[error("frame shorter than header")]
    TooShort,
    #[error("bad frame magic")]
    BadMagic,
    #[error("unsupported protocol version {0}")]
    UnsupportedVersion(u8),
    #[error("frame too large: {0} bytes")]
    TooLarge(usize),
    #[error("serialization failed: {0}")]
    Codec(#[from] postcard::Error),
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::notification::{Notification, NotificationCategory};

    #[test]
    fn frame_roundtrip() {
        let mut n = Notification::new(NotificationCategory::Message, "com.example", "Hi", "Hello");
        n.sender = Some("Alice".into());
        let frame = Frame::Notifications(vec![n.clone()]);
        let bytes = encode(&frame).unwrap();
        assert_eq!(decode(&bytes).unwrap(), frame);
    }

    #[test]
    fn rejects_corrupt_header() {
        assert!(decode(&[0; 3]).is_err());
        let mut bytes = encode(&Frame::KeepAlive).unwrap();
        bytes[0] = b'X';
        assert!(matches!(decode(&bytes), Err(ProtocolError::BadMagic)));
        bytes[0] = b'S';
        bytes[4] = 99;
        assert!(matches!(decode(&bytes), Err(ProtocolError::UnsupportedVersion(99))));
    }
}
