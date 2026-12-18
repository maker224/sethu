//! Long-running Sethu daemon: signaling, QUIC listeners, notification bridge
//! and local control server.

use crate::{
    config::{control_addr, Config, NOTIFY_HTTP_PORT},
    control::{self, Runtime},
    crypto,
    peer::{self, AppState},
    platform,
    relay,
};
use anyhow::{Context, Result};
use futures_util::{SinkExt, StreamExt};
use quinn::Endpoint;
use sethu_core::{
    identity::DeviceId,
    signaling::{ClientMessage, PeerDesc, ServerMessage},
};
use serde_json::{json, Value};
use std::{
    net::SocketAddr,
    sync::Arc,
    time::{Duration, SystemTime, UNIX_EPOCH},
};
use tokio::{
    io::{AsyncReadExt, AsyncWriteExt},
    net::lookup_host,
    sync::mpsc,
    time,
};
use tokio_tungstenite::{connect_async, tungstenite::Message as WsMessage};
use tracing::{info, warn};

pub async fn run(
    config: Config,
    signaling_url: String,
    relay_override: Option<SocketAddr>,
) -> Result<()> {
    let (cert, key) = crypto::load_identity(&config.cert_path, &config.key_path, config.device_id)?;
    let (client_config, server_config) = crypto::quic_configs(cert, key, None)?;

    let direct = Endpoint::server(server_config.clone(), "0.0.0.0:0".parse()?)
        .context("binding direct QUIC endpoint")?;
    let relay_ep = Endpoint::server(server_config, "127.0.0.1:0".parse()?)
        .context("binding relay QUIC endpoint")?;
    info!(
        device = %config.device_id,
        direct = %direct.local_addr()?,
        relay_quic = %relay_ep.local_addr()?,
        "QUIC endpoints ready"
    );

    let relay_only_env = std::env::var("SETHU_RELAY_ONLY")
        .map(|v| v == "1" || v.eq_ignore_ascii_case("true"))
        .unwrap_or(false);
    let advertised = if relay_only_env {
        Vec::new()
    } else {
        local_addrs(direct.local_addr()?.port())
    };
    let app = Arc::new(AppState::new(
        config.clone(),
        signaling_url.clone(),
        advertised.clone(),
    ));
    let runtime = Arc::new(Runtime::default());
    // Mobile notification data is session-scoped: a new daemon session never
    // displays another session's (or a logged-out device's) notifications.
    // The pairing itself survives restarts; only the mirrored content is wiped.
    if let Ok(entries) = std::fs::read_dir(&config.root) {
        for entry in entries.flatten() {
            let name = entry.file_name().to_string_lossy().to_string();
            if name.starts_with("received_mobile_") && name.ends_with(".jsonl") {
                let _ = std::fs::remove_file(entry.path());
                info!(file = %name, "cleared mobile notifications from previous session");
            }
        }
    }
    if let Ok(saved_token) = std::fs::read_to_string(&config.mobile_token_path) {
        let saved_token = saved_token.trim().to_string();
        if !saved_token.is_empty() {
            *runtime.mobile_token.lock().await = Some(saved_token);
            info!("restored pairing token from previous session");
        }
    }
    let info = config.device_info.clone();

    let (ws_tx, mut ws_rx) = mpsc::unbounded_channel::<ClientMessage>();

    let addrs = advertised;
    info!(addrs = ?addrs, "advertising direct candidates");

    let app_accept = app.clone();
    let info_accept = info.clone();
    let direct_clone = direct.clone();
    tokio::spawn(async move {
        accept_loop(app_accept, direct_clone, false, info_accept).await;
    });
    let app_accept = app.clone();
    let info_accept = info.clone();
    let relay_accept = relay_ep.clone();
    tokio::spawn(async move {
        accept_loop(app_accept, relay_accept, true, info_accept).await;
    });

    let helper_path = std::env::var("SETHU_NOTIFICATION_HELPER")
        .ok()
        .filter(|p| !p.trim().is_empty())
        .or_else(|| {
            // Installed helper: the Settings view writes the chosen path to
            // the state root so the daemon picks it up on every start.
            std::fs::read_to_string(config.root.join("helper"))
                .ok()
                .map(|s| s.trim().to_string())
                .filter(|p| !p.is_empty())
        });
    if let Some(helper) = helper_path {
        if std::path::Path::new(&helper).exists() {
            info!(helper = %helper, "starting native notification helper");
            let app_helper = app.clone();
            tokio::spawn(async move {
                platform::watch_helper(helper, move |notification| {
                    let app = app_helper.clone();
                    async move {
                        peer::ingest_local_notification(&app, notification).await;
                    }
                })
                .await;
            });
        } else {
            warn!(helper = %helper, "configured notification helper not found");
        }
    }

    let app_bridge = app.clone();
    let bridge_path = config.notifications_in.clone();
    tokio::spawn(async move {
        platform::watch_bridge(bridge_path, move |notification| {
            let app = app_bridge.clone();
            async move {
                peer::ingest_local_notification(&app, notification).await;
            }
        })
        .await;
    });

    let app_control = app.clone();
    let rt_control = runtime.clone();
    let control_addr = control_addr();
    let ws_tx_control = ws_tx.clone();
    tokio::spawn(async move {
        if let Err(e) = control::serve(app_control, rt_control, ws_tx_control, control_addr).await {
            warn!(error = %e, "control server stopped");
        }
    });

    let app_http = app.clone();
    let rt_http = runtime.clone();
    let http_port = std::env::var("SETHU_NOTIFY_HTTP_PORT")
        .ok()
        .and_then(|s| s.parse::<u16>().ok())
        .unwrap_or(NOTIFY_HTTP_PORT);
    *runtime.http_port.lock().await = http_port;
    tokio::spawn(async move {
        if let Err(e) = http_notify_server(app_http, rt_http, http_port).await {
            warn!(error = %e, "notification HTTP endpoint stopped");
        }
    });

    // Runtime is shared with the control server and the signaling loop.
    let app_ws = app.clone();
    let rt_ws = runtime.clone();
    let info_ws = info.clone();
    // The signaling connection lives in a reconnect loop: if the server
    // restarts or the link drops, the daemon retries forever instead of
    // exiting and taking the control and mobile endpoints down with it.
    loop {
        *rt_ws.signaling_connected.lock().await = false;
        let (ws, _) = match connect_async(&signaling_url).await {
            Ok(v) => v,
            Err(e) => {
                warn!(error = %e, "signaling connect failed; retrying");
                time::sleep(Duration::from_secs(2)).await;
                continue;
            }
        };
        info!(url = %signaling_url, "signaling connected");
        let (mut ws_sink, mut ws_source) = ws.split();
        ws_tx
            .send(ClientMessage::Register {
                device_id: config.device_id.to_hex(),
                name: info_ws.name.clone(),
                os: info_ws.os.to_string().to_lowercase(),
                addrs: addrs.clone(),
            })
            .ok();

        // Restart resilience: re-introduce trusted desktops that are not
        // already linked. Both sides dial, RoomJoined dedupes.
        {
            let trusted = app_ws.trusted.lock().await.clone();
            let connected = app_ws.peers.lock().await;
            let my_hex = config.device_id.to_hex();
            let to_dial: Vec<String> = trusted
                .into_iter()
                .filter(|hex| *hex != my_hex && !connected.contains_key(hex.as_str()))
                .collect();
            drop(connected);
            let count = to_dial.len();
            for hex in to_dial {
                ws_tx.send(ClientMessage::Dial { device_id: hex }).ok();
            }
            if count > 0 {
                info!(count, "dialing trusted desktops to re-establish links");
            }
        }
        // Re-dial shortly after, in case the other side was still
        // re-registering when the first pass ran.
        {
            let ws_tx_dial = ws_tx.clone();
            let app_dial = app_ws.clone();
            tokio::spawn(async move {
                time::sleep(Duration::from_secs(4)).await;
                let trusted = app_dial.trusted.lock().await.clone();
                let connected = app_dial.peers.lock().await;
                let my_hex = app_dial.config.device_id.to_hex();
                for hex in trusted {
                    if hex != my_hex && !connected.contains_key(hex.as_str()) {
                        ws_tx_dial.send(ClientMessage::Dial { device_id: hex }).ok();
                    }
                }
            });
        }

        loop {
            tokio::select! {
                maybe_out = ws_rx.recv() => {
                    match maybe_out {
                        Some(msg) => {
                            let text = serde_json::to_string(&msg).unwrap();
                            if let Err(e) = ws_sink.send(WsMessage::Text(text.into())).await {
                                warn!(error = %e, "signaling send failed");
                                break;
                            }
                        }
                        None => break,
                    }
                }
                item = ws_source.next() => {
                    let text = match item {
                        Some(Ok(WsMessage::Text(t))) => t.to_string(),
                        Some(Ok(WsMessage::Close(_))) => {
                            warn!("signaling closed the connection");
                            break;
                        }
                        Some(Ok(_)) => continue,
                        Some(Err(e)) => {
                            warn!(error = %e, "signaling receive failed");
                            break;
                        }
                        None => break,
                    };
                    let msg: ServerMessage = match serde_json::from_str(&text) {
                        Ok(m) => m,
                        Err(e) => {
                            warn!(error = %e, "bad signaling message");
                            continue;
                        }
                    };
                    handle_signaling(
                        msg,
                        &config,
                        &app_ws,
                        &rt_ws,
                        &info_ws,
                        relay_override,
                        &direct,
                        &relay_ep,
                        &client_config,
                    )
                    .await;
                }
            }
        }

        warn!("signaling disconnected; reconnecting");
        time::sleep(Duration::from_secs(2)).await;
    }
}
#[allow(clippy::too_many_arguments)]
async fn handle_signaling(
    msg: ServerMessage,
    config: &Config,
    app_ws: &Arc<AppState>,
    rt_ws: &Arc<Runtime>,
    info_ws: &sethu_core::DeviceInfo,
    relay_override: Option<SocketAddr>,
    direct: &Endpoint,
    relay_ep: &Endpoint,
    client_config: &quinn::ClientConfig,
) {
    match msg {
        ServerMessage::Registered {
            relay_host,
            relay_port,
        } => {
            let addr = match relay_override {
                Some(addr) => addr,
                None => {
                    let resolved = {
                        let target = format!("{relay_host}:{relay_port}");
                        let lookup = lookup_host(&target).await;
                        match lookup {
                            Ok(mut addrs) => addrs.next(),
                            Err(e) => {
                                warn!(error = %e, "could not resolve relay host");
                                None
                            }
                        }
                    };
                    match resolved {
                        Some(addr) => addr,
                        None => {
                            warn!("relay host did not resolve");
                            return;
                        }
                    }
                }
            };
            info!(%addr, "relay registered");
            *rt_ws.relay_addr.lock().await = Some(addr);
            *rt_ws.signaling_connected.lock().await = true;
        }
        ServerMessage::RoomCreated { code } => {
            info!(%code, "pairing code created");
            control::resolve_create(&rt_ws, code).await;
        }
        ServerMessage::RoomJoined {
            code: _,
            peer,
            initiator,
        } => {
            let peer_id = match DeviceId::from_hex(&peer.device_id) {
                Ok(id) => id,
                Err(e) => {
                    warn!(error = %e, "peer sent invalid id");
                    return;
                }
            };
            if peer_id == config.device_id {
                warn!("ignored attempt to pair this device with itself");
                control::resolve_join(
                    &rt_ws,
                    Err("a device cannot pair with itself".to_string()),
                )
                .await;
                return;
            }
            if app_ws.peers.lock().await.contains_key(&peer_id.to_hex())
                || !app_ws.pending_links.lock().await.insert(peer_id)
            {
                // Both sides dial each other after a restart; the first
                // link wins and duplicates are ignored.
                control::resolve_join(&rt_ws, Ok(())).await;
                return;
            }
            info!(peer = %peer_id, name = %peer.name, initiator, "paired");
            app_ws.expected_peers.lock().await.insert(peer_id);
            app_ws
                .peer_addrs
                .lock()
                .await
                .insert(peer_id.to_hex(), peer.addrs.clone());
            control::resolve_join(&rt_ws, Ok(())).await;

            let relay_addr = *rt_ws.relay_addr.lock().await;
            let Some(relay_addr) = relay_addr else {
                warn!("no relay address available");
                return;
            };
            let app_link = app_ws.clone();
            let app_done = app_ws.clone();
            let direct_link = direct.clone();
            let relay_link = relay_ep.clone();
            let info_link = info_ws.clone();
            let client_link = client_config.clone();
            tokio::spawn(async move {
                if let Err(e) = setup_link(
                    app_link,
                    direct_link,
                    relay_link,
                    peer,
                    peer_id,
                    initiator,
                    relay_addr,
                    info_link,
                    client_link,
                )
                .await
                {
                    warn!(error = %e, "failed to establish peer connection");
                }
                app_done.pending_links.lock().await.remove(&peer_id);
            });
        }
        ServerMessage::PeerLeft {} => {
            info!("peer left the room");
            app_ws.peers.lock().await.clear();
        }
        ServerMessage::Signal { from, text } => {
            info!(from, text, "signal");
        }
        ServerMessage::Error { message } => {
            warn!(%message, "signaling error");
            control::resolve_join(&rt_ws, Err(message)).await;
        }
    }
}

/// Remove every artifact of a mobile pairing: token file, mirrored
/// notifications, inbox/outbox folders and transfer-log entries.
pub async fn purge_mobile_pairing(
    app: &Arc<AppState>,
    runtime: &Arc<control::Runtime>,
    token: &str,
) {
    let _ = std::fs::remove_file(&app.config.mobile_token_path);
    let _ = std::fs::remove_dir_all(app.config.inbox.join("mobile").join(token));
    let _ = std::fs::remove_dir_all(app.config.mobile_outbox.join(token));
    let _ = std::fs::remove_file(app.config.root.join(format!("received_mobile_{token}.jsonl")));
    // Scrub the transfer log of every mobile-scoped record.
    if let Ok(text) = std::fs::read_to_string(&app.config.transfers_log) {
        let kept: Vec<&str> = text
            .lines()
            .filter(|line| {
                serde_json::from_str::<Value>(line)
                    .ok()
                    .and_then(|v| v.get("peer").and_then(Value::as_str).map(str::to_string))
                    .as_deref()
                    != Some("mobile")
            })
            .collect();
        let _ = std::fs::write(&app.config.transfers_log, kept.join("\n"));
    }
    *runtime.mobile_token.lock().await = None;
    *runtime.last_code.lock().await = None;
    *runtime.last_code_at.lock().await = None;
}

async fn accept_loop(app: Arc<AppState>, endpoint: Endpoint, relayed: bool, info: sethu_core::DeviceInfo) {
    while let Some(incoming) = endpoint.accept().await {
        let conn = match incoming.await {
            Ok(c) => c,
            Err(e) => {
                warn!(error = %e, "incoming connection failed");
                continue;
            }
        };
        let Some(peer_id) = crypto::peer_device_id(&conn) else {
            warn!("incoming peer had no Sethu identity");
            conn.close(1u32.into(), b"no identity");
            continue;
        };
        info!(peer = %peer_id, relayed, "incoming QUIC connection");
        if !app.expected_peers.lock().await.contains(&peer_id) {
            warn!(peer = %peer_id, "unexpected peer rejected");
            conn.close(1u32.into(), b"not paired");
            continue;
        }
        tokio::spawn(peer::run_peer(
            app.clone(),
            conn,
            relayed,
            peer_id,
            info.clone(),
        ));
    }
}

#[allow(clippy::too_many_arguments)]
async fn setup_link(
    app: Arc<AppState>,
    direct: Endpoint,
    relay_ep: Endpoint,
    peer_desc: PeerDesc,
    peer_id: DeviceId,
    initiator: bool,
    relay_addr: SocketAddr,
    info: sethu_core::DeviceInfo,
    client_config: quinn::ClientConfig,
) -> Result<()> {
    let tunnel = relay::open(relay_addr, app.config.device_id, peer_id, relay_ep.local_addr()?).await?;
    let proxy_addr = tunnel.proxy_addr;
    app.tunnels.lock().await.insert(peer_id.to_hex(), tunnel);

    if !initiator {
        // The joiner only listens; its incoming connections arrive on either
        // endpoint and are dispatched by the accept loops.
        return Ok(());
    }

    // Give the joiner a moment to bind its listeners.
    time::sleep(Duration::from_millis(300)).await;
    for candidate in &peer_desc.addrs {
        let Ok(addr) = candidate.parse::<SocketAddr>() else { continue };
        let attempt = time::timeout(Duration::from_secs(3), async {
            direct.connect_with(client_config.clone(), addr, "sethu")
        })
        .await;
        let connecting = match attempt {
            Ok(Ok(connecting)) => connecting,
            Ok(Err(e)) => {
                debug_connect_failure(addr, e);
                continue;
            }
            Err(_) => {
                debug_connect_failure(addr, "timeout");
                continue;
            }
        };
        match connecting.await {
            Ok(conn) => {
                info!(%addr, "direct connection established");
                tokio::spawn(peer::run_peer(
                    app.clone(),
                    conn,
                    false,
                    peer_id,
                    info.clone(),
                ));
                return Ok(());
            }
            Err(e) => debug_connect_failure(addr, e),
        }
    }

    info!("direct path unavailable; falling back to relay");
    let connecting = time::timeout(Duration::from_secs(20), async {
        relay_ep.connect_with(client_config, proxy_addr, "sethu")
    })
    .await
    .context("relay connection timed out")?
    .context("relay connection failed")?;
    let conn = connecting.await.context("relay handshake failed")?;
    tokio::spawn(peer::run_peer(app, conn, true, peer_id, info));
    Ok(())
}

/// Token-scoped HTTP endpoint for the paired mobile device.
async fn http_notify_server(app: Arc<AppState>, runtime: Arc<Runtime>, port: u16) -> Result<()> {
    let listener = tokio::net::TcpListener::bind(("0.0.0.0", port)).await?;
    info!(port, "mobile HTTP endpoint listening");
    loop {
        let (mut stream, _) = listener.accept().await?;
        let app = app.clone();
        let runtime = runtime.clone();
        tokio::spawn(async move {
            let mut request = Vec::new();
            let header_end = loop {
                let mut byte = [0u8; 1];
                match stream.read(&mut byte).await {
                    Ok(0) | Err(_) => return,
                    Ok(_) => request.push(byte[0]),
                }
                if request.ends_with(b"\r\n\r\n") { break request.len(); }
                if request.len() > 16_384 { return; }
            };
            let header = String::from_utf8_lossy(&request[..header_end]).to_string();
            let request_line = header.lines().next().unwrap_or("");
            let path = request_line.split_whitespace().nth(1).unwrap_or("/");
            let length: usize = header.lines().find_map(|line| {
                let (name, value) = line.split_once(':')?;
                if name.eq_ignore_ascii_case("content-length") { value.trim().parse().ok() } else { None }
            }).unwrap_or(0);
            let mut body = vec![0u8; length.min(64 * 1024 * 1024)];
            if length > 0 && stream.read_exact(&mut body).await.is_err() { return; }

            // If the client sent more than it declared, the leftover would be
            // misread as the next request. Answer 400 instead of resetting.
            {
                let mut extra = [0u8; 1024];
                if let Ok(n) = stream.try_read(&mut extra) {
                    if n > 0 {
                        respond_json(&mut stream, "400", &json!({"ok": false, "error": "request body longer than Content-Length"})).await;
                        return;
                    }
                }
            }

            // Pairing exchanges the short-lived room code for a long-lived token.
            if path.starts_with("/pair") {
                let code = serde_json::from_slice::<Value>(&body)
                    .ok()
                    .and_then(|v| v.get("code").and_then(Value::as_str).map(str::to_string));
                let expected = runtime.last_code.lock().await.clone();
                if code.is_some() && code == expected {
                    let token = format!("{:x}{:x}",
                        SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_nanos()).unwrap_or(0),
                        std::process::id());
                    // A fresh pairing supersedes any previous one: wipe the old
                    // token's mirrored data so it can never surface again.
                    let _ = std::fs::remove_file(&app.config.mobile_token_path);
                    if let Ok(entries) = std::fs::read_dir(&app.config.root) {
                        for entry in entries.flatten() {
                            let name = entry.file_name().to_string_lossy().to_string();
                            if name.starts_with("received_mobile_") && name.ends_with(".jsonl") {
                                let _ = std::fs::remove_file(entry.path());
                            }
                        }
                    }
                    *runtime.mobile_token.lock().await = Some(token.clone());
                    let _ = std::fs::write(&app.config.mobile_token_path, &token);
                    respond_json(&mut stream, "200", &json!({"ok": true, "token": token})).await;
                } else {
                    respond_json(&mut stream, "401", &json!({"ok": false, "error": "invalid code"})).await;
                }
                return;
            }

            // Every other route requires the pairing token.
            let query_token = query_param(path, "token");
            let body_token = serde_json::from_slice::<Value>(&body).ok()
                .and_then(|v| v.get("token").and_then(Value::as_str).map(str::to_string));
            let supplied = query_token.or(body_token);
            let current = runtime.mobile_token.lock().await.clone();
            if current.is_none() || supplied != current {
                respond_json(&mut stream, "401", &json!({"ok": false, "error": "not paired"})).await;
                return;
            }
            let token = current.unwrap();

            if path.starts_with("/upload") {
                let raw_name = query_param(path, "name").unwrap_or_else(|| "mobile-file".to_string());
                let name = crate::config::safe_component(&urlencoding_decode(&raw_name));
                let dir = app.config.inbox.join("mobile").join(&token);
                if std::fs::create_dir_all(&dir).is_err() {
                    respond_json(&mut stream, "500", &json!({"ok": false, "error": "cannot create inbox"})).await;
                    return;
                }
                let target = dir.join(&name);
                if std::fs::write(&target, &body).is_ok() {
                    peer::record_history(&app, &sethu_core::transfer::TransferId::random().to_hex(),
                        &name, body.len() as u64, "mobile", "incoming", "Delivered");
                    info!(name, bytes = body.len(), "mobile file received");
                    respond_json(&mut stream, "200", &json!({"ok": true, "name": name})).await;
                } else {
                    respond_json(&mut stream, "500", &json!({"ok": false, "error": "write failed"})).await;
                }
                return;
            }

            // Files placed in the outbox by the computer, scoped to this mobile.
            if path.starts_with("/files") {
                let dir = app.config.mobile_outbox.join(&token);
                let mut files = Vec::new();
                if let Ok(entries) = std::fs::read_dir(&dir) {
                    for entry in entries.flatten() {
                        if let Ok(meta) = entry.metadata() {
                            files.push(json!({"name": entry.file_name().to_string_lossy(), "size": meta.len()}));
                        }
                    }
                }
                respond_json(&mut stream, "200", &json!({"ok": true, "files": files})).await;
                return;
            }

            if path.starts_with("/download") {
                let raw_name = query_param(path, "name").unwrap_or_default();
                let name = crate::config::safe_component(&urlencoding_decode(&raw_name));
                let file = app.config.mobile_outbox.join(&token).join(&name);
                match std::fs::read(&file) {
                    Ok(bytes) => {
                        info!(name, bytes = bytes.len(), "file downloaded by mobile device");
                        peer::record_history(&app, &sethu_core::transfer::TransferId::random().to_hex(),
                            &name, bytes.len() as u64, "mobile", "outgoing", "Delivered");
                        let header = format!("HTTP/1.1 200 OK\r\nContent-Length: {}\r\nContent-Type: application/octet-stream\r\n\r\n", bytes.len());
                        let mut response = header.into_bytes();
                        response.extend_from_slice(&bytes);
                        let _ = stream.write_all(&response).await;
                    }
                    Err(_) => respond_json(&mut stream, "404", &json!({"ok": false, "error": "not found"})).await,
                }
                return;
            }

            // Mobile forgets the pairing: remove every artifact of this token.
            if path.starts_with("/unpair") {
                crate::daemon::purge_mobile_pairing(&app, &runtime, &token).await;
                info!(token, "mobile device unpaired");
                respond_json(&mut stream, "200", &json!({"ok": true})).await;
                return;
            }

            // Notifications are only accepted from the paired mobile device.
            // Same payload guard as the control endpoint.
            if body.len() > 64 * 1024 {
                respond_json(&mut stream, "413", &json!({"ok": false, "error": "notification too large"})).await;
                return;
            }
            if let Some(notification) = platform::parse_notification(&String::from_utf8_lossy(&body)) {
                if let Err(e) = platform::record_mobile(&app.config, &token, &notification) {
                    warn!(error = %e, "failed to record mobile notification");
                }
                peer::broadcast_notification(&app, notification).await;
                respond_json(&mut stream, "200", &json!({"ok": true})).await;
            } else {
                respond_json(&mut stream, "400", &json!({"ok": false, "error": "bad notification"})).await;
            }
        });
    }
}

async fn respond_json(stream: &mut tokio::net::TcpStream, status: &str, value: &Value) {
    let reason = match status {
        "200" => "OK",
        "400" => "Bad Request",
        "401" => "Unauthorized",
        "404" => "Not Found",
        "413" => "Payload Too Large",
        "500" => "Internal Server Error",
        _ => "OK",
    };
    let body = serde_json::to_vec(value).unwrap_or_default();
    let header = format!(
        "HTTP/1.1 {} {}\r\nContent-Type: application/json\r\nContent-Length: {}\r\n\r\n",
        status, reason, body.len()
    );
    let mut response = header.into_bytes();
    response.extend_from_slice(&body);
    let _ = stream.write_all(&response).await;
}

fn query_param(path: &str, key: &str) -> Option<String> {
    let query = path.split_once('?')?.1;
    query.split('&').find_map(|pair| {
        let (name, value) = pair.split_once('=')?;
        if name == key { Some(value.to_string()) } else { None }
    })
}

fn urlencoding_decode(value: &str) -> String {
    let bytes = value.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let Ok(hex) = std::str::from_utf8(&bytes[i + 1..i + 3]) {
                if let Ok(byte) = u8::from_str_radix(hex, 16) {
                    out.push(byte);
                    i += 3;
                    continue;
                }
            }
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

fn debug_connect_failure<E: std::fmt::Display>(addr: SocketAddr, error: E) {
    info!(%addr, error = %error, "direct candidate failed");
}

fn local_addrs(port: u16) -> Vec<String> {
    let mut out = vec![format!("127.0.0.1:{port}")];
    if let Ok(interfaces) = if_addrs::get_if_addrs() {
        for interface in interfaces {
            let ip = interface.addr.ip();
            match ip {
                std::net::IpAddr::V4(ip) if !ip.is_loopback() && !ip.is_link_local() => {
                    out.push(format!("{ip}:{port}"));
                }
                std::net::IpAddr::V6(ip) if !ip.is_loopback() => {
                    out.push(format!("[{ip}]:{port}"));
                }
                _ => {}
            }
        }
    }
    out
}
