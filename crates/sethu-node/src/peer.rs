//! Peer connections, notification mirroring and resumable transfers.

use crate::{
    config::{safe_component, Config},
    platform,
    relay::RelayTunnel,
};
use anyhow::{anyhow, Context, Result};
use quinn::Connection;
use serde_json::{json, Value};
use sethu_core::{
    decode, encode,
    identity::{DeviceId, DeviceInfo},
    notification::{now_ms, Notification},
    protocol::{Frame, MAX_FRAME_BYTES},
    transfer::{
        safe_rel_path, CHUNK_SIZE, FileManifest, TransferId, TransferProgress,
    },
};
use std::{
    collections::{HashMap, HashSet},
    io::{Read, Seek, SeekFrom, Write},
    path::{Path, PathBuf},
    sync::Arc,
    time::Duration,
};
use tokio::{
    sync::{oneshot, Mutex},
    time,
};
use tracing::{debug, info, warn};

#[derive(Clone, Debug)]
pub struct Peer {
    pub id: DeviceId,
    pub info: DeviceInfo,
    pub conn: Connection,
    pub relayed: bool,
}

impl Peer {
    pub async fn send(&self, frame: Frame) -> Result<()> {
        let bytes = encode(&frame)?;
        let mut stream = self.conn.open_uni().await.context("opening QUIC stream")?;
        stream.write_all(&bytes).await?;
        stream.finish()?;
        Ok(())
    }
}

pub struct IncomingTransfer {
    peer_id: String,
    manifest: FileManifest,
    dir: PathBuf,
    progress_path: PathBuf,
    progress: TransferProgress,
}

/// Append one row to the local transfer history used by the UI.
pub fn record_history(
    app: &AppState,
    id: &str,
    name: &str,
    size: u64,
    peer: &str,
    direction: &str,
    status: &str,
) {
    let line = json!({
        "id": id,
        "name": name,
        "size": size,
        "peer": peer,
        "direction": direction,
        "status": status,
        "ts_ms": now_ms(),
        "owner_scope": app.config.device_id.to_hex(),
    });
    if let Ok(mut file) = std::fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(&app.config.transfers_log)
    {
        let _ = writeln!(file, "{line}");
    }
}

#[derive(Clone, Debug)]
pub struct TransferStatus {
    pub id: String,
    pub peer: String,
    pub name: String,
    pub size: u64,
    pub direction: &'static str,
    pub relayed: bool,
}

pub struct AppState {
    pub config: Config,
    /// Signaling URL this daemon is connected to (shown in the GUI).
    pub signaling_url: String,
    /// Advertised direct UDP candidates.
    pub direct_addrs: Vec<String>,
    /// Addresses advertised by paired peers (from the signaling descriptor).
    pub peer_addrs: Mutex<HashMap<String, Vec<String>>>,
    /// Device ids explicitly marked as belonging to the same person.
    pub trusted: Mutex<HashSet<String>>,
    /// Certificate URI SAN pinned to this device id.
    pub cert_san: String,
    pub peers: Mutex<HashMap<String, Arc<Peer>>>,
    pub expected_peers: Mutex<HashSet<DeviceId>>,
    /// Links currently being established (dedupes the both-sides-dial race).
    pub pending_links: Mutex<HashSet<DeviceId>>,
    pub pending_accepts: Mutex<HashMap<String, oneshot::Sender<u64>>>,
    pub incoming: Mutex<HashMap<String, IncomingTransfer>>,
    /// Bytes sent so far, keyed by transfer id, for GUI progress reporting.
    pub outgoing_progress: Mutex<HashMap<String, u64>>,
    /// Manifests and source paths kept so a paused transfer can be resumed.
    pub outgoing_sources: Mutex<HashMap<String, (FileManifest, PathBuf, String)>>,
    pub tunnels: Mutex<HashMap<String, RelayTunnel>>,
    pub seen_notifications: Mutex<HashSet<String>>,
    pub transfers: Mutex<Vec<TransferStatus>>,
}

impl AppState {
    pub fn new(config: Config, signaling_url: String, direct_addrs: Vec<String>) -> Self {
        let cert_san = config.device_id.san_uri();
        let trusted: HashSet<String> = std::fs::read_to_string(&config.trusted_path)
            .ok()
            .and_then(|text| serde_json::from_str::<Vec<String>>(&text).ok())
            .map(|ids| ids.into_iter().collect())
            .unwrap_or_default();
        // Trusted desktops are always allowed to connect back to us — this
        // is what makes peer links survive daemon restarts (the room that
        // originally paired them is long gone).
        let expected_peers: HashSet<DeviceId> = trusted
            .iter()
            .filter_map(|hex| DeviceId::from_hex(hex).ok())
            .collect();
        Self {
            config,
            signaling_url,
            direct_addrs,
            cert_san,
            peer_addrs: Mutex::new(HashMap::new()),
            trusted: Mutex::new(trusted),
            peers: Mutex::new(HashMap::new()),
            expected_peers: Mutex::new(expected_peers),
            pending_links: Mutex::new(HashSet::new()),
            pending_accepts: Mutex::new(HashMap::new()),
            incoming: Mutex::new(HashMap::new()),
            outgoing_progress: Mutex::new(HashMap::new()),
            outgoing_sources: Mutex::new(HashMap::new()),
            tunnels: Mutex::new(HashMap::new()),
            seen_notifications: Mutex::new(HashSet::new()),
            transfers: Mutex::new(Vec::new()),
        }
    }

    pub async fn is_trusted(&self, device_id: &str) -> bool {
        self.trusted.lock().await.contains(device_id)
    }

    /// Mark or unmark a paired device as belonging to the same person.
    /// The choice is persisted so it survives restarts.
    pub async fn set_trusted(&self, device_id: &str, trusted: bool) {
        {
            let mut set = self.trusted.lock().await;
            if trusted {
                set.insert(device_id.to_string());
            } else {
                set.remove(device_id);
            }
        }
        let ids: Vec<String> = self.trusted.lock().await.iter().cloned().collect();
        let _ = std::fs::write(
            &self.config.trusted_path,
            serde_json::to_string_pretty(&ids).unwrap_or_default(),
        );
    }

    /// Remove a peer and every artifact it contributed to this device.
    pub async fn forget(&self, device_id: &str) {
        self.set_trusted(device_id, false).await;
        self.peers.lock().await.remove(device_id);
        self.peer_addrs.lock().await.remove(device_id);
        self.transfers
            .lock()
            .await
            .retain(|t| t.peer != device_id);

        // Drop this peer's notification events.
        if let Ok(text) = std::fs::read_to_string(&self.config.notifications_out) {
            let kept: Vec<String> = text
                .lines()
                .filter(|line| {
                    serde_json::from_str::<Value>(line)
                        .ok()
                        .and_then(|v| v.get("from").and_then(Value::as_str).map(str::to_string))
                        .as_deref()
                        != Some(device_id)
                })
                .map(str::to_string)
                .collect();
            let _ = std::fs::write(&self.config.notifications_out, kept.join("\n") + "\n");
        }
        if let Ok(text) = std::fs::read_to_string(&self.config.transfers_log) {
            let kept: Vec<String> = text
                .lines()
                .filter(|line| {
                    serde_json::from_str::<Value>(line)
                        .ok()
                        .and_then(|v| v.get("peer").and_then(Value::as_str).map(str::to_string))
                        .as_deref()
                        != Some(device_id)
                })
                .map(str::to_string)
                .collect();
            let _ = std::fs::write(&self.config.transfers_log, kept.join("\n") + "\n");
        }
        let peer_dir = self.config.inbox.join(safe_component(device_id));
        if peer_dir.exists() {
            let _ = std::fs::remove_dir_all(peer_dir);
        }
    }
}

/// Accept a QUIC connection, exchange `Hello`, then dispatch inbound frames.
pub async fn run_peer(
    state: Arc<AppState>,
    conn: Connection,
    relayed: bool,
    expected: DeviceId,
    local_info: DeviceInfo,
) {
    let result = handshake(&conn, expected, local_info).await;
    let (id, info) = match result {
        Ok(v) => v,
        Err(e) => {
            warn!(error = %e, "peer handshake failed");
            conn.close(1u32.into(), b"bad handshake");
            return;
        }
    };

    let peer = Arc::new(Peer {
        id,
        info,
        conn: conn.clone(),
        relayed,
    });
    {
        let mut peers = state.peers.lock().await;
        if peers.contains_key(&id.to_hex()) {
            peers.insert(format!("{}-{}", id.to_hex(), relayed as u8), peer.clone());
        } else {
            peers.insert(id.to_hex(), peer.clone());
        }
    }
    info!(peer = %id, name = %peer.info.name, relayed, "peer connected");

    if let Err(e) = peer.send(Frame::KeepAlive).await {
        warn!(error = %e, "failed to send keepalive");
    }

    loop {
        let mut stream = match conn.accept_uni().await {
            Ok(s) => s,
            Err(e) => {
                debug!(error = %e, "peer connection closed");
                break;
            }
        };
        let data = match time::timeout(Duration::from_secs(60), stream.read_to_end(MAX_FRAME_BYTES)).await {
            Ok(Ok(data)) => data,
            Ok(Err(e)) => {
                warn!(error = %e, "failed to read frame");
                continue;
            }
            Err(_) => {
                warn!("timed out reading frame");
                continue;
            }
        };
        let frame = match decode(&data) {
            Ok(f) => f,
            Err(e) => {
                warn!(error = %e, "invalid frame from peer");
                continue;
            }
        };
        if let Err(e) = handle_frame(&state, &peer, frame).await {
            warn!(error = %e, "failed to handle frame");
        }
    }

    let mut peers = state.peers.lock().await;
    peers.retain(|_, p| !Arc::ptr_eq(p, &peer));
    info!(peer = %id, "peer disconnected");
}

async fn handshake(
    conn: &Connection,
    expected: DeviceId,
    local_info: DeviceInfo,
) -> Result<(DeviceId, DeviceInfo)> {
    // A QUIC uni stream only becomes visible to the peer once data is written,
    // so send our Hello before waiting for theirs (otherwise both sides deadlock).
    let mut outgoing = conn.open_uni().await?;
    let hello = Frame::Hello {
        info: local_info,
        relayed: false,
    };
    outgoing.write_all(&encode(&hello)?).await?;
    outgoing.finish()?;

    let mut incoming = conn.accept_uni().await?;
    let data = time::timeout(Duration::from_secs(15), incoming.read_to_end(MAX_FRAME_BYTES))
        .await
        .context("handshake timed out")??;
    let info = match decode(&data)? {
        Frame::Hello { info, .. } => info,
        other => return Err(anyhow!("expected Hello, got {other:?}")),
    };
    debug!(peer = %info.id, "hello exchanged");

    if info.id != expected {
        return Err(anyhow!(
            "peer id mismatch: expected {}, got {}",
            expected,
            info.id
        ));
    }
    Ok((info.id, info))
}

async fn handle_frame(state: &Arc<AppState>, peer: &Peer, frame: Frame) -> Result<()> {
    match frame {
        Frame::Hello { .. } => {}
        Frame::Notifications(list) => {
            if !state.is_trusted(&peer.id.to_hex()).await {
                warn!(peer = %peer.id, "notification dropped from untrusted device");
                return Ok(());
            }
            let ids: Vec<String> = list.iter().map(|n| n.id.clone()).collect();
            let mut seen = state.seen_notifications.lock().await;
            for notification in list {
                if !notification.is_syncable() || !seen.insert(notification.id.clone()) {
                    continue;
                }
                if seen.len() > 10_000 {
                    seen.clear();
                }
                if let Err(e) = platform::record_received(&state.config, &peer.id.to_hex(), &notification) {
                    warn!(error = %e, "failed to record notification");
                }
                info!(
                    from = %peer.info.name,
                    app = %notification.app,
                    title = %notification.title,
                    "notification mirrored"
                );
            }
            drop(seen);
            peer.send(Frame::NotificationAck { ids }).await?;
        }
        Frame::NotificationAck { ids } => {
            debug!(count = ids.len(), "notification acknowledged");
        }
        Frame::FileOffer { manifest } => start_incoming(state, peer, manifest).await?,
        Frame::FileAccept { id, offset } => {
            let mut pending = state.pending_accepts.lock().await;
            if let Some(tx) = pending.remove(&id.to_hex()) {
                let _ = tx.send(offset);
            }
        }
        Frame::FileChunk {
            id,
            path,
            offset,
            data,
        } => write_chunk(state, &id, &path, offset, &data).await?,
        Frame::FileDone { id, checksum } => finish_incoming(state, &id, checksum).await?,
        Frame::FileCancel { id, reason } => {
            if let Some(transfer) = state.incoming.lock().await.remove(&id.to_hex()) {
                record_history(
                    state,
                    &id.to_hex(),
                    &transfer.manifest.name,
                    transfer.manifest.size,
                    &transfer.peer_id,
                    "incoming",
                    "Failed",
                );
            }
            warn!(transfer = %id, reason, "transfer cancelled by peer");
        }
        Frame::KeepAlive => {}
    }
    Ok(())
}

async fn start_incoming(state: &Arc<AppState>, peer: &Peer, manifest: FileManifest) -> Result<()> {
    if !state.is_trusted(&peer.id.to_hex()).await {
        warn!(peer = %peer.id, "file offer rejected from untrusted device");
        peer.send(Frame::FileCancel {
            id: manifest.id,
            reason: "device is not trusted for file sync".to_string(),
        })
        .await?;
        return Ok(());
    }
    manifest
        .validate()
        .map_err(|e| anyhow!("invalid manifest: {e}"))?;
    let id_hex = manifest.id.to_hex();
    let name = safe_component(&manifest.name);
    let dir = state.config.transfer_dir(&peer.id.to_hex(), &name, &id_hex);
    std::fs::create_dir_all(&dir)?;

    for entry in &manifest.entries {
        let rel = safe_rel_path(&entry.path)
            .ok_or_else(|| anyhow!("unsafe path in manifest: {}", entry.path))?;
        let path = dir.join(rel);
        if entry.is_dir {
            std::fs::create_dir_all(&path)?;
        } else {
            if let Some(parent) = path.parent() {
                std::fs::create_dir_all(parent)?;
            }
            let file = std::fs::OpenOptions::new()
                .create(true)
                .write(true)
                .open(&path)?;
            file.set_len(entry.size)?;
        }
    }

    let progress_path = state.config.progress_path(&peer.id.to_hex(), &id_hex);
    let progress = TransferProgress::load_or_new(&progress_path);
    let offset: u64 = manifest
        .entries
        .iter()
        .filter(|e| !e.is_dir)
        .map(|e| progress.offset_for(&e.path).min(e.size))
        .sum();

    state.incoming.lock().await.insert(
        id_hex.clone(),
        IncomingTransfer {
            peer_id: peer.id.to_hex(),
            manifest: manifest.clone(),
            dir,
            progress_path,
            progress,
        },
    );
    state.transfers.lock().await.push(TransferStatus {
        id: id_hex.clone(),
        peer: peer.id.to_hex(),
        name: manifest.name.clone(),
        size: manifest.size,
        direction: "incoming",
        relayed: peer.relayed,
    });
    info!(
        transfer = %id_hex,
        name = %manifest.name,
        bytes = manifest.size,
        resume_at = offset,
        "incoming transfer"
    );
    peer.send(Frame::FileAccept {
        id: manifest.id,
        offset,
    })
    .await
}

async fn write_chunk(
    state: &Arc<AppState>,
    id: &TransferId,
    rel: &str,
    offset: u64,
    data: &[u8],
) -> Result<()> {
    let mut incoming = state.incoming.lock().await;
    let transfer = incoming
        .get_mut(&id.to_hex())
        .ok_or_else(|| anyhow!("unknown transfer {}", id))?;
    let entry = transfer
        .manifest
        .entries
        .iter()
        .find(|e| e.path == rel && !e.is_dir)
        .ok_or_else(|| anyhow!("unknown path {rel} in transfer"))?;
    if offset.checked_add(data.len() as u64).is_none_or(|end| end > entry.size) {
        return Err(anyhow!("chunk outside declared file size"));
    }
    let safe = safe_rel_path(rel).ok_or_else(|| anyhow!("unsafe path"))?;
    let mut file = std::fs::OpenOptions::new()
        .write(true)
        .open(transfer.dir.join(safe))?;
    file.seek(SeekFrom::Start(offset))?;
    file.write_all(data)?;
    file.flush()?;

    let previous = transfer.progress.offset_for(rel);
    transfer.progress.offsets.insert(rel.to_string(), previous.max(offset + data.len() as u64));
    transfer.progress.save(&transfer.progress_path)?;
    Ok(())
}

async fn finish_incoming(state: &Arc<AppState>, id: &TransferId, checksum: u32) -> Result<()> {
    let transfer = state
        .incoming
        .lock()
        .await
        .remove(&id.to_hex())
        .ok_or_else(|| anyhow!("unknown transfer {}", id))?;
    let actual = combined_checksum(&transfer.dir, &transfer.manifest)?;
    let mut progress = transfer.progress;
    if actual == checksum {
        progress.completed = true;
        record_history(
            state,
            &id.to_hex(),
            &transfer.manifest.name,
            transfer.manifest.size,
            &transfer.peer_id,
            "incoming",
            "Delivered",
        );
        info!(transfer = %id, "transfer complete and verified");
    } else {
        warn!(
            transfer = %id,
            expected = checksum,
            actual,
            "checksum mismatch; rerun to resume"
        );
    }
    progress.save(&transfer.progress_path)?;
    Ok(())
}

/// Send a file or folder to one peer. Returns after all data is acknowledged.
pub async fn send_transfer(state: Arc<AppState>, peer: Arc<Peer>, source: PathBuf) -> Result<()> {
    let manifest = FileManifest::from_path(&source)?;
    send_manifest(state, peer, manifest, source).await
}

/// Send (or resume) a transfer described by an existing manifest.
pub async fn send_manifest(
    state: Arc<AppState>,
    peer: Arc<Peer>,
    manifest: FileManifest,
    source: PathBuf,
) -> Result<()> {
    manifest
        .validate()
        .map_err(|e| anyhow!("invalid manifest: {e}"))?;
    let id_hex = manifest.id.to_hex();
    let id = manifest.id;

    state.transfers.lock().await.retain(|t| t.id != id_hex);
    state.transfers.lock().await.push(TransferStatus {
        id: id_hex.clone(),
        peer: peer.id.to_hex(),
        name: manifest.name.clone(),
        size: manifest.size,
        direction: "outgoing",
        relayed: peer.relayed,
    });

    state
        .outgoing_sources
        .lock()
        .await
        .insert(
            id_hex.clone(),
            (manifest.clone(), source.clone(), peer.id.to_hex()),
        );

    let (tx, rx) = oneshot::channel();
    state.pending_accepts.lock().await.insert(id_hex.clone(), tx);
    peer.send(Frame::FileOffer {
        manifest: manifest.clone(),
    })
    .await?;

    let offset = match time::timeout(Duration::from_secs(120), rx).await {
        Ok(Ok(offset)) => offset,
        Ok(Err(_)) => return Err(anyhow!("peer cancelled transfer")),
        Err(_) => return Err(anyhow!("peer did not accept transfer")),
    };

    let checksum = combined_checksum(&source, &manifest)?;
    let mut global = offset;
    let mut sent_bytes = 0u64;
    let mut buf = vec![0u8; CHUNK_SIZE];

    for entry in manifest.entries.iter().filter(|e| !e.is_dir) {
        if global >= entry.size {
            global -= entry.size;
            continue;
        }
        let start = global;
        global = 0;
        let path = entry_path(&source, &manifest, &entry.path)?;
        let mut file = std::fs::File::open(&path)?;
        file.seek(SeekFrom::Start(start))?;
        let mut position = start;
        loop {
            let n = file.read(&mut buf)?;
            if n == 0 {
                break;
            }
            peer.send(Frame::FileChunk {
                id,
                path: entry.path.clone(),
                offset: position,
                data: buf[..n].to_vec(),
            })
            .await?;
            position += n as u64;
            sent_bytes += n as u64;
            state
                .outgoing_progress
                .lock()
                .await
                .insert(id_hex.clone(), sent_bytes);
        }
    }

    peer.send(Frame::FileDone { id, checksum }).await?;
    record_history(
        &state,
        &id_hex,
        &manifest.name,
        manifest.size,
        &peer.id.to_hex(),
        "outgoing",
        "Delivered",
    );
    state
        .outgoing_progress
        .lock()
        .await
        .insert(id_hex.clone(), manifest.size);
    info!(
        transfer = %id_hex,
        name = %manifest.name,
        bytes = sent_bytes,
        "transfer sent"
    );
    Ok(())
}

fn entry_path(root: &Path, manifest: &FileManifest, rel: &str) -> Result<PathBuf> {
    if root.is_file() && manifest.file_count == 1 {
        return Ok(root.to_path_buf());
    }
    safe_rel_path(rel)
        .map(|path| root.join(path))
        .ok_or_else(|| anyhow!("unsafe path in manifest: {rel}"))
}

/// CRC32 of all file bytes in manifest order, used to verify a whole transfer.
fn combined_checksum(root: &Path, manifest: &FileManifest) -> Result<u32> {
    let mut hasher = crc32fast::Hasher::new();
    let mut buf = vec![0u8; CHUNK_SIZE];
    for entry in manifest.entries.iter().filter(|e| !e.is_dir) {
        let path = entry_path(root, manifest, &entry.path)?;
        let mut file = std::fs::File::open(&path)?;
        loop {
            let n = file.read(&mut buf)?;
            if n == 0 {
                break;
            }
            hasher.update(&buf[..n]);
        }
    }
    Ok(hasher.finalize())
}

/// Record a notification observed on this device and mirror it only to peers
/// the user marked as their own devices.
pub async fn ingest_local_notification(state: &Arc<AppState>, notification: Notification) {
    if !notification.is_syncable() {
        return;
    }
    let mut record = notification.clone();
    if record.id.is_empty() {
        record.id = sethu_core::notification::new_event_id();
    }
    if let Err(e) = platform::record_received(&state.config, &state.config.device_id.to_hex(), &record) {
        warn!(error = %e, "failed to record local notification");
    }
    broadcast_notification(state, record).await;
}

/// Broadcast a notification only to trusted peers.
pub async fn broadcast_notification(state: &Arc<AppState>, notification: Notification) {
    let trusted = state.trusted.lock().await.clone();
    let peers: Vec<Arc<Peer>> = state
        .peers
        .lock()
        .await
        .values()
        .filter(|peer| trusted.contains(&peer.id.to_hex()))
        .cloned()
        .collect();
    if peers.is_empty() {
        return;
    }
    for peer in peers {
        if let Err(e) = peer.send(Frame::Notifications(vec![notification.clone()])).await {
            warn!(peer = %peer.id, error = %e, "failed to push notification");
        }
    }
}
