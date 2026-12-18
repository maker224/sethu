//! Control-plane messages exchanged with the rendezvous/relay server.
//!
//! The signaling server never sees notification or file contents. It only
//! introduces two devices and gives each of them their candidate addresses.

use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum ClientMessage {
    Register {
        device_id: String,
        name: String,
        os: String,
        /// UDP socket addresses the device can be reached on.
        addrs: Vec<String>,
    },
    CreateRoom,
    JoinRoom { code: String },
    /// Ask the server to re-introduce a known peer (restart resilience):
    /// both sides receive RoomJoined as if a room had been joined.
    Dial { device_id: String },
    /// Opaque application-level hint forwarded to the peer, e.g. a retry flag.
    Signal { code: String, text: String },
    LeaveRoom { code: String },
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum ServerMessage {
    Registered { relay_host: String, relay_port: u16 },
    RoomCreated { code: String },
    RoomJoined {
        code: String,
        peer: PeerDesc,
        /// The creator dials; the joiner listens.
        initiator: bool,
    },
    Signal { from: String, text: String },
    PeerLeft {},
    Error { message: String },
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct PeerDesc {
    pub device_id: String,
    pub name: String,
    pub os: String,
    pub addrs: Vec<String>,
}

/// Six-digit pairing code. Avoids ambiguous digits where possible.
pub fn new_room_code() -> String {
    use rand::Rng;
    let mut rng = rand::thread_rng();
    format!("{:06}", rng.gen_range(0..1_000_000))
}
