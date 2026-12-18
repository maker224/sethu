//! Sethu rendezvous and relay server.
//!
//! Two roles:
//!   * A WebSocket control plane that introduces paired devices (rooms).
//!   * A minimal UDP relay that forwards opaque QUIC datagrams when a direct
//!     peer-to-peer path through NAT is unavailable. It only sees encrypted
//!     packets, never notification or file contents.
//!
//! Keep this process small: it holds no persistent state and can be self-hosted.

use clap::Parser;
use futures_util::{SinkExt, StreamExt};
use sethu_core::signaling::{ClientMessage, PeerDesc, ServerMessage};
use std::{
    collections::HashMap,
    net::SocketAddr,
    sync::Arc,
    time::{Duration, Instant},
};
use tokio::{
    net::{TcpListener, UdpSocket},
    sync::{mpsc, Mutex},
};
use tokio_tungstenite::accept_async;
use tracing::{debug, info, warn};

type Outbound = mpsc::UnboundedSender<ServerMessage>;

#[derive(Parser, Debug)]
#[command(name = "sethu-signaling", about = "Rendezvous + UDP relay for Sethu")]
struct Args {
    /// Address for the WebSocket control plane.
    #[arg(long, default_value = "0.0.0.0:8787")]
    ws: String,
    /// Address for the UDP relay.
    #[arg(long, default_value = "0.0.0.0:8788")]
    relay: String,
    /// Hostname clients should use to reach the relay.
    #[arg(long, default_value = "127.0.0.1")]
    public_host: String,
}

struct Room {
    members: Vec<String>,
    created: Instant,
}

const ROOM_TTL: Duration = Duration::from_secs(60);
/// A connection silent this long is treated as dead when its identity tries
/// to re-register; a live impostor attacking an active device is still
/// rejected because the victim keeps exchanging messages.
const STALE_GRACE: Duration = Duration::from_secs(10);

#[derive(Default)]
struct State {
    rooms: HashMap<String, Room>,
    /// Device id -> outbound channel owned by that connection's writer task.
    sinks: HashMap<String, Outbound>,
    /// Device id -> last inbound message on that connection. A registration
    /// for an identity whose connection has been silent this long is treated
    /// as stale and evicted, so abrupt client deaths never wedge the id.
    last_activity: HashMap<String, Instant>,
    /// Device id -> advertised descriptor (name, OS, candidate addresses).
    devices: HashMap<String, PeerDesc>,
    /// Device id -> (relay socket address, last seen).
    relay_clients: HashMap<String, (SocketAddr, Instant)>,
}

impl State {
    /// True when a registered identity has been silent for longer than the
    /// grace window — i.e. its connection was most likely dropped abruptly
    /// and the server never saw the close.
    fn connection_is_stale(&self, device_id: &str) -> bool {
        self.sinks
            .contains_key(device_id)
            && self
                .last_activity
                .get(device_id)
                .is_none_or(|seen| seen.elapsed() > STALE_GRACE)
    }

    fn send(&self, device_id: &str, msg: ServerMessage) {
        match self.sinks.get(device_id) {
            Some(tx) => {
                if tx.send(msg).is_err() {
                    warn!(device_id, "outbound channel closed");
                }
            }
            None => warn!(device_id, "no socket for device"),
        }
    }

    fn remove_device(&mut self, device_id: &str) -> Vec<String> {
        self.sinks.remove(device_id);
        self.last_activity.remove(device_id);
        self.devices.remove(device_id);
        self.relay_clients.remove(device_id);
        let mut peers_to_notify = Vec::new();
        let mut empty = Vec::new();
        for (code, room) in self.rooms.iter_mut() {
            if let Some(pos) = room.members.iter().position(|id| id == device_id) {
                room.members.remove(pos);
                peers_to_notify.extend(room.members.iter().cloned());
                if room.members.is_empty() {
                    empty.push(code.clone());
                }
            }
        }
        for code in empty {
            self.rooms.remove(&code);
        }
        peers_to_notify
    }
}

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    tracing_subscriber::fmt()
        .with_env_filter(
            tracing_subscriber::EnvFilter::try_from_default_env().unwrap_or_else(|_| "info".into()),
        )
        .init();

    let args = Args::parse();
    let state = Arc::new(Mutex::new(State::default()));

    let listener = TcpListener::bind(&args.ws).await?;
    info!(addr = %listener.local_addr()?, "signaling listening");

    let relay = UdpSocket::bind(&args.relay).await?;
    info!(addr = %relay.local_addr()?, "relay listening");
    let relay_port = relay.local_addr()?.port();

    let relay_state = state.clone();
    let public_host = args.public_host.clone();
    tokio::spawn(async move {
        if let Err(e) = run_relay(relay, relay_state).await {
            warn!(error = %e, "relay task stopped");
        }
    });

    loop {
        let (stream, addr) = listener.accept().await?;
        let state = state.clone();
        let host = public_host.clone();
        tokio::spawn(async move {
            if let Err(e) = handle_ws(stream, addr, state, host, relay_port).await {
                warn!(%addr, error = %e, "control connection ended");
            }
        });
    }
}

async fn handle_ws(
    stream: tokio::net::TcpStream,
    addr: SocketAddr,
    state: Arc<Mutex<State>>,
    public_host: String,
    relay_port: u16,
) -> Result<(), anyhow::Error> {
    let ws = accept_async(stream).await?;
    let (mut sink, mut source) = ws.split();
    let (tx, mut rx) = mpsc::unbounded_channel::<ServerMessage>();

    // One writer task owns the WebSocket sink. Everything else talks to it
    // through `tx`, so no code ever needs to borrow the sink out of `State`.
    tokio::spawn(async move {
        while let Some(msg) = rx.recv().await {
            let text = serde_json::to_string(&msg).expect("server message is serializable");
            let frame = tokio_tungstenite::tungstenite::Message::Text(text.into());
            if sink.send(frame).await.is_err() {
                break;
            }
        }
        let _ = sink.close().await;
    });

    let mut device_id: Option<String> = None;
    let mut recent_creates: Vec<Instant> = Vec::new();

    while let Some(item) = source.next().await {
        use tokio_tungstenite::tungstenite::Message;
        let text = match item? {
            Message::Text(t) => t.to_string(),
            Message::Close(_) => break,
            Message::Ping(_) | Message::Pong(_) | Message::Binary(_) | Message::Frame(_) => continue,
        };
        if let Some(id) = device_id.clone() {
            state.lock().await.last_activity.insert(id, Instant::now());
        }
        let msg: ClientMessage = match serde_json::from_str(&text) {
            Ok(m) => m,
            Err(e) => {
                send_error(&tx, format!("bad message: {e}"));
                continue;
            }
        };

        match msg {
            ClientMessage::Register {
                device_id: id,
                name,
                os,
                addrs,
            } => {
                // Identities are 32-char lowercase hex (DeviceId). Anything
                // else pollutes state and lets clients occupy arbitrary
                // identity strings.
                if id.len() != 32 || !id.chars().all(|c| c.is_ascii_hexdigit()) {
                    info!(%addr, "registration rejected: invalid device id format");
                    send_error(
                        &tx,
                        "invalid device id: expected 32 hex characters",
                    );
                    break;
                }
                {
                    let mut st = state.lock().await;
                    if st.sinks.contains_key(&id) {
                        if st.connection_is_stale(&id) {
                            // The previous connection went silent: it died
                            // abruptly (kill, network drop) and never got a
                            // clean close. Evict it so the legitimate client
                            // can reconnect.
                            info!(%addr, device = %id, "evicting stale session for identity");
                            st.remove_device(&id);
                        } else {
                            // A live session already claims this identity: a
                            // second registration would silently hijack the
                            // victim's socket, room events and pairing.
                            drop(st);
                            info!(%addr, device = %id, "registration rejected: identity already live");
                            send_error(
                                &tx,
                                "this device id is already connected from another session; quit the other app or wait for it to drop, then retry",
                            );
                            break;
                        }
                    }
                }
                state
                    .lock()
                    .await
                    .last_activity
                    .insert(id.clone(), Instant::now());
                info!(%addr, device = %id, name = %name, os = %os, "registered");
                let mut st = state.lock().await;
                st.devices.insert(
                    id.clone(),
                    PeerDesc {
                        device_id: id.clone(),
                        name,
                        os,
                        addrs,
                    },
                );
                st.sinks.insert(id.clone(), tx.clone());
                device_id = Some(id.clone());
                st.send(
                    &id,
                    ServerMessage::Registered {
                        relay_host: public_host.clone(),
                        relay_port,
                    },
                );
            }
            ClientMessage::CreateRoom => {
                let Some(id) = device_id.clone() else {
                    send_error(&tx, "register first");
                    continue;
                };
                // Per-connection rate limit: rooms expire in 60s, so a client
                // has no reason to create more than a handful in that window.
                {
                    let now = Instant::now();
                    recent_creates.retain(|t| now.duration_since(*t) < Duration::from_secs(60));
                    if recent_creates.len() >= 5 {
                        send_error(&tx, "too many pairing codes created; wait a minute");
                        continue;
                    }
                    recent_creates.push(now);
                }
                let code = {
                    let mut st = state.lock().await;
                    loop {
                        let candidate = sethu_core::signaling::new_room_code();
                        if !st.rooms.contains_key(&candidate) {
                            st.rooms.insert(
                                candidate.clone(),
                                Room {
                                    members: vec![id.clone()],
                                    created: Instant::now(),
                                },
                            );
                            break candidate;
                        }
                    }
                };
                info!(%code, creator = %id, "room created");
                state.lock().await.send(&id, ServerMessage::RoomCreated { code });
            }
            ClientMessage::JoinRoom { code } => {
                let Some(id) = device_id.clone() else {
                    send_error(&tx, "register first");
                    continue;
                };
                let peer = {
                    let st = state.lock().await;
                    let Some(room) = st.rooms.get(&code) else {
                        send_error(&tx, "no such room");
                        continue;
                    };
                    if room.members.len() >= 2 {
                        send_error(&tx, "room is full");
                        continue;
                    }
                    if room.members[0] == id {
                        send_error(&tx, "a device cannot pair with itself");
                        continue;
                    }
                    if room.created.elapsed() > ROOM_TTL {
                        send_error(&tx, "pairing code expired; create a new one");
                        continue;
                    }
                    st.devices.get(&room.members[0]).cloned()
                };
                {
                    let mut st = state.lock().await;
                    if let Some(room) = st.rooms.get_mut(&code) {
                        room.members.push(id.clone());
                    }
                }
                if let Some(peer) = peer {
                    let st = state.lock().await;
                    st.send(
                        &id,
                        ServerMessage::RoomJoined {
                            code: code.clone(),
                            peer: peer.clone(),
                            initiator: false,
                        },
                    );
                    let joiner_desc = st.devices.get(&id).cloned().unwrap_or(PeerDesc {
                        device_id: id.clone(),
                        name: id.clone(),
                        os: "unknown".into(),
                        addrs: Vec::new(),
                    });
                    st.send(
                        &peer.device_id,
                        ServerMessage::RoomJoined {
                            code,
                            peer: joiner_desc,
                            initiator: true,
                        },
                    );
                }
            }
            ClientMessage::Dial { device_id: target } => {
                // Restart resilience: re-introduce a known peer without a
                // pairing room. Both sides get RoomJoined exactly like a
                // room join, so the normal link setup runs.
                let Some(id) = device_id.clone() else {
                    send_error(&tx, "register first");
                    continue;
                };
                if target == id {
                    send_error(&tx, "a device cannot dial itself");
                    continue;
                }
                let (peer_desc, my_desc) = {
                    let st = state.lock().await;
                    (
                        st.devices.get(&target).cloned(),
                        st.devices.get(&id).cloned(),
                    )
                };
                let (Some(peer_desc), Some(my_desc)) = (peer_desc, my_desc) else {
                    send_error(&tx, "that device is not currently online");
                    continue;
                };
                let st = state.lock().await;
                st.send(
                    &id,
                    ServerMessage::RoomJoined {
                        code: "dial".into(),
                        peer: peer_desc,
                        initiator: true,
                    },
                );
                st.send(
                    &target,
                    ServerMessage::RoomJoined {
                        code: "dial".into(),
                        peer: my_desc,
                        initiator: false,
                    },
                );
            }
            ClientMessage::Signal { code, text } => {
                let Some(id) = device_id.clone() else { continue };
                let peer = {
                    let st = state.lock().await;
                    st.rooms.get(&code).and_then(|room| {
                        room.members
                            .iter()
                            .find(|member| member.as_str() != id)
                            .cloned()
                    })
                };
                if let Some(peer) = peer {
                    state
                        .lock()
                        .await
                        .send(&peer, ServerMessage::Signal { from: id, text });
                }
            }
            ClientMessage::LeaveRoom { code } => {
                if let Some(id) = device_id.clone() {
                    let mut st = state.lock().await;
                    if let Some(room) = st.rooms.get_mut(&code) {
                        if let Some(pos) = room.members.iter().position(|m| m == &id) {
                            room.members.remove(pos);
                        }
                        let peers_to_notify: Vec<String> = room
                            .members
                            .iter()
                            .filter(|m| m.as_str() != id)
                            .cloned()
                            .collect();
                        for peer in peers_to_notify {
                            st.send(&peer, ServerMessage::PeerLeft {});
                        }
                    }
                }
            }
        }
    }

    if let Some(id) = device_id {
        let mut st = state.lock().await;
        let peers = st.remove_device(&id);
        for peer in peers {
            st.send(&peer, ServerMessage::PeerLeft {});
        }
        info!(device = %id, "disconnected");
    }
    Ok(())
}

fn send_error(tx: &Outbound, message: impl Into<String>) {
    let _ = tx.send(ServerMessage::Error {
        message: message.into(),
    });
}

/// Forward opaque UDP datagrams between registered devices.
///
/// Wire format (all ASCII headers):
///   `REGISTER|<32-hex-id>`        client -> server
///   `REGISTERED`                  server -> client
///   `FORWARD|<32-hex-target>|<datagram>`
///   `DELIVER|<32-hex-source>|<datagram>`
async fn run_relay(socket: UdpSocket, state: Arc<Mutex<State>>) -> std::io::Result<()> {
    let mut buf = vec![0u8; 65_507];
    let cleanup_every = Duration::from_secs(30);
    let mut last_cleanup = Instant::now();

    loop {
        let (len, from) = socket.recv_from(&mut buf).await?;
        let packet = &buf[..len];

        if packet == b"PING" {
            socket.send_to(b"PONG", from).await?;
            continue;
        }

        let parts: Vec<&[u8]> = packet.splitn(3, |b| *b == b'|').collect();
        if parts.len() < 2 {
            continue;
        }
        match parts[0] {
            b"REGISTER" => {
                if let Ok(id) = std::str::from_utf8(parts[1]) {
                    if id.len() != 32 || !id.chars().all(|c| c.is_ascii_hexdigit()) {
                        debug!(peer = %from, "relay REGISTER rejected: invalid device id format");
                        continue;
                    }
                    let mut st = state.lock().await;
                    st.relay_clients.insert(id.to_string(), (from, Instant::now()));
                    info!(device = id, peer = %from, "relay registered");
                    socket.send_to(b"REGISTERED", from).await?;
                }
            }
            b"FORWARD" if parts.len() == 4 => {
                let Ok(target) = std::str::from_utf8(parts[1]) else { continue };
                let Ok(declared_source) = std::str::from_utf8(parts[2]) else { continue };
                let target_addr = {
                    let mut st = state.lock().await;
                    st.relay_clients
                        .get_mut(target)
                        .map(|(addr, seen)| {
                            *seen = Instant::now();
                            *addr
                        })
                };
                let Some(target_addr) = target_addr else { continue };
                // Anti-spoof: the declared source identity must match the
                // socket this datagram actually arrived on. Two devices
                // behind one NAT share an IP, so identity-by-address was
                // ambiguous — identity now travels in the packet.
                let source_ok = {
                    let st = state.lock().await;
                    st.relay_clients
                        .get(declared_source)
                        .is_some_and(|(addr, _)| *addr == from)
                };
                if !source_ok {
                    debug!(declared = %declared_source, peer = %from, "relay forward rejected: identity does not match socket");
                    continue;
                }
                let source_id = declared_source.to_string();

                let mut out = Vec::with_capacity(10 + source_id.len() + parts[3].len());
                out.extend_from_slice(b"DELIVER|");
                out.extend_from_slice(source_id.as_bytes());
                out.push(b'|');
                out.extend_from_slice(parts[3]);
                if let Err(e) = socket.send_to(&out, target_addr).await {
                    warn!(error = %e, target = %target_addr, "relay forward failed");
                }
            }
            _ => {}
        }

        if last_cleanup.elapsed() > cleanup_every {
            let mut st = state.lock().await;
            st.relay_clients
                .retain(|_, (_, seen)| seen.elapsed() < Duration::from_secs(120));
            last_cleanup = Instant::now();
        }
    }
}
