//! Tiny local control protocol used by the `sethu` CLI to drive the daemon.

use crate::{
    peer::{record_history, send_manifest, send_transfer, AppState, TransferStatus},
    platform, telemetry,
};
use anyhow::Result;
use sethu_core::{
    notification::{Notification, NotificationCategory},
    protocol::Frame,
    signaling::ClientMessage,
    transfer::TransferId,
};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::{collections::{HashMap, HashSet}, net::SocketAddr, path::PathBuf, sync::Arc, time::Duration};
use tokio::{
    io::{AsyncBufReadExt, AsyncReadExt, AsyncWriteExt, BufReader},
    net::{TcpListener, TcpStream},
    sync::{mpsc, oneshot, Mutex},
    time,
};
use tracing::{info, warn};

#[derive(Debug, Deserialize)]
#[serde(tag = "cmd", rename_all = "snake_case")]
pub enum Request {
    Status,
    Peers,
    /// Most recent notifications received from peers, newest last.
    Received { limit: usize },
    PairCreate,
    PairJoin { code: String },
    Send { path: String },
    SendTo { path: String, peer: String },
    /// Place a file in the paired mobile device's outbox.
    SendMobile { path: String },
    /// Tail the daemon's in-memory event log.
    Logs {
        limit: usize,
        #[serde(default)]
        filter: Option<String>,
    },
    /// Files currently sitting in the inbox.
    Inbox,
    /// Recent completed/failed transfer records.
    History,
    ClearReceived,
    SetTrusted { id: String, trusted: bool },
    ForgetPeer { id: String },
    /// Desktop-initiated unlink: purge every artifact of the current
    /// mobile pairing.
    Unpair,
    CancelTransfer { id: String },
    ResumeTransfer { id: String },
    Notify {
        app: String,
        title: String,
        body: String,
        #[serde(default)]
        category: String,
        sender: Option<String>,
    },
}

fn control_port() -> u16 {
    std::env::var("SETHU_CONTROL_PORT")
        .ok()
        .and_then(|s| s.parse().ok())
        .unwrap_or(9700)
}

#[derive(Debug, Serialize)]
pub struct Response {
    pub ok: bool,
    pub message: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub data: Option<Value>,
}

impl Response {
    fn ok(message: impl Into<String>) -> Self {
        Self {
            ok: true,
            message: message.into(),
            data: None,
        }
    }
    fn with_data(message: impl Into<String>, data: Value) -> Self {
        Self {
            ok: true,
            message: message.into(),
            data: Some(data),
        }
    }
    fn error(message: impl Into<String>) -> Self {
        Self {
            ok: false,
            message: message.into(),
            data: None,
        }
    }
}

#[derive(Default)]
pub struct Runtime {
    pub pending_create: Mutex<Option<oneshot::Sender<String>>>,
    pub pending_join: Mutex<Option<oneshot::Sender<Result<(), String>>>>,
    pub relay_addr: Mutex<Option<SocketAddr>>,
    pub signaling_connected: Mutex<bool>,
    pub last_code: Mutex<Option<String>>,
    /// Token issued to a mobile device after it joins a pairing room.
    pub mobile_token: Mutex<Option<String>>,
    /// Port the mobile HTTP endpoint listens on.
    pub http_port: Mutex<u16>,
    /// When the current pairing code was created (epoch ms). Rooms expire
    /// after 60s on the signaling server.
    pub last_code_at: Mutex<Option<i64>>,
}

pub async fn serve(
    app: Arc<AppState>,
    runtime: Arc<Runtime>,
    ws_tx: mpsc::UnboundedSender<ClientMessage>,
    addr: SocketAddr,
) -> Result<()> {
    let listener = TcpListener::bind(addr).await?;
    info!(%addr, "local control listening");
    loop {
        let (stream, _) = listener.accept().await?;
        let app = app.clone();
        let runtime = runtime.clone();
        let ws_tx = ws_tx.clone();
        tokio::spawn(async move {
            if let Err(e) = handle_connection(stream, app, runtime, ws_tx).await {
                warn!(error = %e, "control connection failed");
            }
        });
    }
}

async fn handle_connection(
    stream: TcpStream,
    app: Arc<AppState>,
    runtime: Arc<Runtime>,
    ws_tx: mpsc::UnboundedSender<ClientMessage>,
) -> Result<()> {
    let (read, mut write) = stream.into_split();
    let mut reader = BufReader::new(read);
    let mut line = String::new();
    // A request line is one small JSON object. Cap it, give a slow client a
    // bounded wait, and answer (rather than hang up silently) on non-UTF-8
    // or over-long input.
    const MAX_CONTROL_LINE: u64 = 1024 * 1024;
    const CONTROL_READ_TIMEOUT: Duration = Duration::from_secs(10);
    let read = time::timeout(
        CONTROL_READ_TIMEOUT,
        (&mut reader).take(MAX_CONTROL_LINE).read_line(&mut line),
    )
    .await;
    match read {
        Err(_) => {
            let response = Response::error("timed out waiting for a request line");
            let _ = write_line(&mut write, &response).await;
            return Ok(());
        }
        Ok(Err(e)) => {
            let response = Response::error(format!("bad request: {e}"));
            let _ = write_line(&mut write, &response).await;
            return Ok(());
        }
        Ok(Ok(0)) => return Ok(()),
        Ok(Ok(_)) => {}
    }
    if !line.ends_with('\n') && line.len() as u64 >= MAX_CONTROL_LINE {
        let response = Response::error("bad request: request line too long");
        let _ = write_line(&mut write, &response).await;
        return Ok(());
    }
    let request: Request = match serde_json::from_str(line.trim()) {
        Ok(r) => r,
        Err(e) => {
            let response = Response::error(format!("bad request: {e}"));
            write_line(&mut write, &response).await?;
            return Ok(());
        }
    };
    let response = dispatch(request, app, runtime, ws_tx).await;
    write_line(&mut write, &response).await
}

async fn write_line(write: &mut tokio::net::tcp::OwnedWriteHalf, response: &Response) -> Result<()> {
    let mut bytes = serde_json::to_vec(response)?;
    bytes.push(b'\n');
    write.write_all(&bytes).await?;
    write.flush().await?;
    Ok(())
}

async fn dispatch(
    request: Request,
    app: Arc<AppState>,
    runtime: Arc<Runtime>,
    ws_tx: mpsc::UnboundedSender<ClientMessage>,
) -> Response {
    match request {
        Request::Status => {
            let peers = app.peers.lock().await;
            let transfers = app.transfers.lock().await;
            let outgoing = app.outgoing_progress.lock().await.clone();
            let peer_addrs = app.peer_addrs.lock().await.clone();
            let list: Vec<Value> = peers
                .values()
                .map(|p| {
                    json!({
                        "id": p.id.to_hex(),
                        "name": p.info.name,
                        "os": p.info.os.to_string(),
                        "relayed": p.relayed,
                        "rtt_ms": p.conn.stats().path.rtt.as_millis(),
                        "addrs": peer_addrs.get(&p.id.to_hex()).cloned().unwrap_or_default(),
                    })
                })
                .collect();
            Response::with_data(
                "ok",
                json!({
                    "profile": app.config.profile,
                    "state_root": app.config.root.to_string_lossy(),
                    "data_path": app.config.notifications_in.to_string_lossy(),
                    "owner_scope": app.config.device_id.to_hex(),
                    "device_id": app.config.device_id.to_hex(),
                    "name": app.config.device_info.name,
                    "cert_san": app.cert_san,
                    "signaling_url": app.signaling_url,
                    "control_addr": format!("127.0.0.1:{}", control_port()),
                    "http_port": *runtime.http_port.lock().await,
                    "direct_addrs": app.direct_addrs,
                    "trusted_peers": app.trusted.lock().await.iter().cloned().collect::<Vec<_>>(),
                    "mobile_paired": runtime.mobile_token.lock().await.is_some(),
                    "signaling_connected": *runtime.signaling_connected.lock().await,
                    "relay": runtime.relay_addr.lock().await.map(|a| a.to_string()),
                    "last_code": *runtime.last_code.lock().await,
                    "last_code_at": *runtime.last_code_at.lock().await,
                    "peers": list,
                    "transfers": transfers
                        .iter()
                        .map(|t| json!({
                            "id": t.id,
                            "peer": t.peer,
                            "name": t.name,
                            "size": t.size,
                            "direction": t.direction,
                            "relayed": t.relayed,
                            "progress": transfer_progress(&app, t, &outgoing),
                        }))
                        .collect::<Vec<_>>(),
                }),
            )
        }
        Request::Peers => {
            let peers = app.peers.lock().await;
            let list: Vec<Value> = peers
                .values()
                .map(|p| json!({"id": p.id.to_hex(), "name": p.info.name, "relayed": p.relayed}))
                .collect();
            Response::with_data("ok", json!(list))
        }
        Request::Received { limit } => {
            let trusted = app.trusted.lock().await.clone();
            let owner = app.config.device_id.to_hex();
            let mut lines = read_last_lines(&app.config.notifications_out, limit).unwrap_or_default();
            if let Some(token) = runtime.mobile_token.lock().await.clone() {
                let mobile_path = app
                    .config
                    .root
                    .join(format!("received_mobile_{token}.jsonl"));
                if let Ok(extra) = read_last_lines(&mobile_path, limit) {
                    lines.extend(extra);
                }
            }
            let mobile_token = runtime.mobile_token.lock().await.clone();
            let mut items: Vec<Value> = lines
                .iter()
                .filter_map(|line| serde_json::from_str::<Value>(line).ok())
                .filter(|value| {
                    let from = value.get("from").and_then(Value::as_str).unwrap_or("");
                    let scope = value.get("owner_scope").and_then(Value::as_str).unwrap_or("");
                    let mobile_ok = if from == "mobile" {
                        value
                            .get("mobile_token")
                            .and_then(Value::as_str)
                            .map(|t| Some(t.to_string()) == mobile_token)
                            .unwrap_or(false)
                    } else {
                        true
                    };
                    mobile_ok
                        && (trusted.contains(from) || from == owner || from == "mobile")
                        && (scope.is_empty() || scope == owner)
                })
                .map(|mut value| {
                    if let Some(map) = value.as_object_mut() {
                        map.insert("acked".to_string(), Value::Bool(true));
                    }
                    value
                })
                .collect();
            items.sort_by_key(|value| value.get("ts_ms").and_then(Value::as_i64).unwrap_or(0));
            // DeliveryQueue retries until acked, so the same notification can
            // legitimately arrive more than once across daemon restarts.
            // Show each notification once: the newest record wins.
            let mut kept_ids: HashSet<String> = HashSet::new();
            items.reverse();
            items.retain(|value| {
                let id = value
                    .get("id")
                    .and_then(Value::as_str)
                    .map(str::to_string)
                    .unwrap_or_default();
                if id.is_empty() {
                    return true;
                }
                kept_ids.insert(id)
            });
            items.reverse();
            Response::with_data("ok", json!(items))
        }
        Request::PairCreate => {
            let (tx, rx) = oneshot::channel();
            *runtime.pending_create.lock().await = Some(tx);
            if ws_tx.send(ClientMessage::CreateRoom).is_err() {
                return Response::error("signaling connection is down");
            }
            match time::timeout(Duration::from_secs(20), rx).await {
                Ok(Ok(code)) => {
                    *runtime.last_code.lock().await = Some(code.clone());
                    *runtime.last_code_at.lock().await = Some(sethu_core::notification::now_ms());
                    Response::with_data("pairing code created", json!({"code": code}))
                }
                Ok(Err(_)) => Response::error("pairing was cancelled"),
                Err(_) => Response::error("timed out waiting for pairing code"),
            }
        }
        Request::PairJoin { code } => {
            let (tx, rx) = oneshot::channel();
            *runtime.pending_join.lock().await = Some(tx);
            if ws_tx.send(ClientMessage::JoinRoom { code }).is_err() {
                return Response::error("signaling connection is down");
            }
            match time::timeout(Duration::from_secs(20), rx).await {
                Ok(Ok(Ok(()))) => Response::ok("joined room; connecting to peer"),
                Ok(Ok(Err(e))) => Response::error(e),
                Ok(Err(_)) => Response::error("join was cancelled"),
                Err(_) => Response::error("timed out joining room"),
            }
        }
        Request::Send { path } => {
            let source = PathBuf::from(path);
            if !source.exists() {
                return Response::error(format!("path does not exist: {}", source.display()));
            }
            let trusted = app.trusted.lock().await.clone();
            let peers: Vec<_> = app
                .peers
                .lock()
                .await
                .values()
                .filter(|p| trusted.contains(&p.id.to_hex()))
                .cloned()
                .collect();
            if peers.is_empty() {
                let mobile_paired = runtime.mobile_token.lock().await.is_some();
                return Response::error(if mobile_paired {
                    "No desktop device is connected. Desktop files go to paired desktops (Machines); for your phone, use the phone app's send screen instead."
                } else {
                    "Nothing is paired yet — pair your phone or another desktop from the pairing screen first."
                });
            }
            for peer in peers {
                let app = app.clone();
                let source = source.clone();
                tokio::spawn(async move {
                    if let Err(e) = send_transfer(app, peer, source).await {
                        warn!(error = %e, "transfer failed");
                    }
                });
            }
            Response::ok("transfer started")
        }
        Request::SendTo { path, peer } => {
            let source = PathBuf::from(path);
            if !source.exists() {
                return Response::error(format!("path does not exist: {}", source.display()));
            }
            let target = {
                let trusted = app.trusted.lock().await.contains(&peer);
                if trusted {
                    app.peers.lock().await.get(&peer).cloned()
                } else {
                    None
                }
            };
            match target {
                Some(peer) => {
                    let app = app.clone();
                    tokio::spawn(async move {
                        if let Err(e) = send_transfer(app, peer, source).await {
                            warn!(error = %e, "transfer failed");
                        }
                    });
                    Response::ok("transfer started to peer")
                }
                None => Response::error("peer is no longer connected"),
            }
        }
        Request::SendMobile { path } => {
            let source = PathBuf::from(path);
            if !source.is_file() {
                return Response::error("file does not exist");
            }
            let token = std::fs::read_to_string(&app.config.mobile_token_path)
                .unwrap_or_default()
                .trim()
                .to_string();
            if token.is_empty() {
                return Response::error("no mobile device paired");
            }
            let dir = app.config.mobile_outbox.join(&token);
            if std::fs::create_dir_all(&dir).is_err() {
                return Response::error("cannot create mobile outbox");
            }
            let name = source
                .file_name()
                .map(|n| n.to_string_lossy().to_string())
                .unwrap_or_else(|| "file".to_string());
            let target = dir.join(&name);
            match std::fs::copy(&source, &target) {
                Ok(_) => {
                    let size = source.metadata().map(|m| m.len()).unwrap_or(0);
                    tracing::info!(name, size, "file queued for mobile device");
                    record_history(&app, &sethu_core::transfer::TransferId::random().to_hex(),
                        &name, size, "mobile", "outgoing", "Delivered");
                    Response::ok("File queued for mobile")
                }
                Err(e) => Response::error(format!("copy failed: {e}")),
            }
        }
        Request::Logs { limit, filter } => Response::with_data(
            "ok",
            json!(telemetry::tail(limit.min(500), filter.as_deref())),
        ),
        Request::Inbox => Response::with_data(
            "ok",
            json!(inbox_entries(&app.config.inbox, &*app.trusted.lock().await)),
        ),
        Request::History => {
            let trusted = app.trusted.lock().await.clone();
            let owner = app.config.device_id.to_hex();
            let mobile_paired = runtime.mobile_token.lock().await.is_some();
            let items: Vec<Value> = read_jsonl(&app.config.transfers_log, 200)
                .into_iter()
                .filter(|value| {
                    let peer = value.get("peer").and_then(Value::as_str).unwrap_or("");
                    let scope = value.get("owner_scope").and_then(Value::as_str).unwrap_or("");
                    let same_owner = peer == owner || (peer == "mobile" && mobile_paired);
                    (same_owner || trusted.contains(peer)) && (scope.is_empty() || scope == owner)
                })
                .rev()
                .take(100)
                .collect::<Vec<_>>()
                .into_iter()
                .rev()
                .collect();
            Response::with_data("ok", json!(items))
        }
        Request::ClearReceived => {
            if let Ok(entries) = std::fs::read_dir(&app.config.root) {
                for entry in entries.flatten() {
                    let name = entry.file_name().to_string_lossy().to_string();
                    if name.starts_with("received_mobile_") && name.ends_with(".jsonl") {
                        let _ = std::fs::remove_file(entry.path());
                    }
                }
            }
            let notifications = match std::fs::write(&app.config.notifications_out, "") {
                Ok(()) => true,
                Err(e) => {
                    return Response::error(format!("clearing notifications: {e}"));
                }
            };
            // Transfer records reference cleared notifications; wipe them too
            // so the Recent list matches the cleared state.
            let transfers = std::fs::write(&app.config.transfers_log, "").is_ok();
            Response::ok(match (notifications, transfers) {
                (true, true) => "notifications and transfer history cleared",
                (true, false) => "notifications cleared (transfer log could not be written)",
                _ => "notification history cleared",
            })
        }
        Request::SetTrusted { id, trusted } => {
            if sethu_core::identity::DeviceId::from_hex(&id).is_err() {
                return Response::error("invalid device id");
            }
            app.set_trusted(&id, trusted).await;
            Response::ok(if trusted {
                "Device marked as yours"
            } else {
                "Device untrusted"
            })
        }
        Request::ForgetPeer { id } => {
            if sethu_core::identity::DeviceId::from_hex(&id).is_err() {
                return Response::error("invalid device id");
            }
            app.forget(&id).await;
            Response::ok("Peer and its data removed")
        }
        Request::Unpair => {
            let token = runtime.mobile_token.lock().await.clone();
            match token {
                Some(token) => {
                    crate::daemon::purge_mobile_pairing(&app, &runtime, &token).await;
                    Response::ok("Device unlinked — pairing data removed from both sides")
                }
                None => Response::error("No device is currently paired"),
            }
        }
        Request::CancelTransfer { id } => {
            let transfer = app
                .transfers
                .lock()
                .await
                .iter()
                .find(|t| t.id == id)
                .cloned();
            let Some(transfer) = transfer else {
                return Response::error("unknown transfer");
            };
            if let Ok(transfer_id) = TransferId::from_hex(&id) {
                if let Some(peer) = app.peers.lock().await.get(&transfer.peer).cloned() {
                    let _ = peer
                        .send(Frame::FileCancel {
                            id: transfer_id,
                            reason: "cancelled from UI".to_string(),
                        })
                        .await;
                }
            }
            record_history(
                &app,
                &id,
                &transfer.name,
                transfer.size,
                &transfer.peer,
                transfer.direction,
                "Failed",
            );
            app.transfers.lock().await.retain(|t| t.id != id);
            app.outgoing_progress.lock().await.remove(&id);
            // Keep the manifest/source so `resume_transfer` can restart from
            // the receiver's persisted byte offset.
            app.incoming.lock().await.remove(&id);
            app.pending_accepts.lock().await.remove(&id);
            Response::ok("transfer cancelled")
        }
        Request::ResumeTransfer { id } => {
            let stored = app.outgoing_sources.lock().await.get(&id).cloned();
            let Some((manifest, source, peer_id)) = stored else {
                return Response::error("only outgoing transfers can be resumed from here");
            };
            let peer = app.peers.lock().await.get(&peer_id).cloned();
            match peer {
                Some(peer) => {
                    tokio::spawn(async move {
                        if let Err(e) = send_manifest(app, peer, manifest, source).await {
                            warn!(error = %e, "resume failed");
                        }
                    });
                    Response::ok("transfer resumed")
                }
                None => Response::error("peer is no longer connected"),
            }
        }
        Request::Notify {
            app: app_name,
            title,
            body,
            category,
            sender,
        } => {
            // Guard the pipeline from oversized payloads.
            const MAX_NOTIFY: usize = 64 * 1024;
            if app_name.len() + title.len() + body.len() > MAX_NOTIFY {
                return Response::error(format!(
                    "notification too large ({} bytes; limit {})",
                    app_name.len() + title.len() + body.len(),
                    MAX_NOTIFY
                ));
            }
            let bridge_path = app.config.notifications_in.clone();
            let category = match category.to_lowercase().as_str() {
                "call" => NotificationCategory::Call,
                "message" => NotificationCategory::Message,
                "app" => NotificationCategory::App,
                "system" => NotificationCategory::System,
                _ => NotificationCategory::Other,
            };
            let mut notification = Notification::new(category, app_name, title, body);
            notification.sender = sender;
            match platform::inject(&bridge_path, &notification) {
                Ok(()) => Response::ok("notification queued"),
                Err(e) => Response::error(format!("failed to queue notification: {e}")),
            }
        }
    }
}

fn read_jsonl(path: &std::path::Path, limit: usize) -> Vec<Value> {
    std::fs::read_to_string(path)
        .unwrap_or_default()
        .lines()
        .filter_map(|line| serde_json::from_str::<Value>(line).ok())
        .rev()
        .take(limit)
        .collect::<Vec<_>>()
        .into_iter()
        .rev()
        .collect()
}

fn inbox_entries(root: &std::path::Path, trusted: &HashSet<String>) -> Vec<Value> {
    fn walk(dir: &std::path::Path, out: &mut Vec<Value>, trusted: &HashSet<String>, scoped: bool) {
        let Ok(entries) = std::fs::read_dir(dir) else { return };
        for entry in entries.flatten() {
            let path = entry.path();
            if path.is_dir() {
                if scoped && !trusted.contains(&entry.file_name().to_string_lossy().to_string()) {
                    continue;
                }
                walk(&path, out, trusted, false);
            } else if let Ok(meta) = entry.metadata() {
                out.push(json!({
                    "name": entry.file_name().to_string_lossy(),
                    "path": path.to_string_lossy(),
                    "size": meta.len(),
                    "modified_ms": meta
                        .modified()
                        .ok()
                        .and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok())
                        .map(|d| d.as_millis() as u64)
                        .unwrap_or(0),
                }));
            }
        }
    }
    let mut out = Vec::new();
    walk(root, &mut out, trusted, true);
    out.sort_by(|a, b| {
        b.get("modified_ms")
            .and_then(Value::as_u64)
            .unwrap_or(0)
            .cmp(&a.get("modified_ms").and_then(Value::as_u64).unwrap_or(0))
    });
    out.truncate(100);
    out
}

/// Fraction of a transfer completed, for GUI progress bars.
fn transfer_progress(app: &AppState, transfer: &TransferStatus, outgoing: &HashMap<String, u64>) -> f32 {
    let received = if transfer.direction == "incoming" {
        let Ok(bytes) = std::fs::read(app.config.progress_path(&transfer.peer, &transfer.id)) else {
            return 0.0;
        };
        let Ok(value): Result<Value, _> = serde_json::from_slice(&bytes) else {
            return 0.0;
        };
        value
            .get("offsets")
            .and_then(Value::as_object)
            .map(|map| map.values().filter_map(Value::as_u64).sum::<u64>())
            .unwrap_or(0)
    } else {
        outgoing.get(&transfer.id).copied().unwrap_or(0)
    };
    if transfer.size == 0 {
        1.0
    } else {
        (received as f32 / transfer.size as f32).clamp(0.0, 1.0)
    }
}

fn read_last_lines(path: &std::path::Path, limit: usize) -> std::io::Result<Vec<String>> {
    use std::io::BufRead;
    let file = std::fs::File::open(path)?;
    let lines: Vec<String> = std::io::BufReader::new(file)
        .lines()
        .filter_map(Result::ok)
        .filter(|line| !line.trim().is_empty())
        .collect();
    let start = lines.len().saturating_sub(limit);
    Ok(lines[start..].to_vec())
}

/// Resolve a room-created event from the signaling loop.
pub async fn resolve_create(runtime: &Runtime, code: String) {
    if let Some(tx) = runtime.pending_create.lock().await.take() {
        let _ = tx.send(code);
    }
}

pub async fn resolve_join(runtime: &Runtime, result: Result<(), String>) {
    if let Some(tx) = runtime.pending_join.lock().await.take() {
        let _ = tx.send(result);
    }
}
