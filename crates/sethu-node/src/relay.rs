//! Local UDP shim that lets an unmodified QUIC endpoint talk through the relay.
//!
//! Quinn sees the shim as an ordinary peer at `proxy_addr`. The shim adds and
//! strips the small `FORWARD`/`DELIVER` headers used by the relay server.

use anyhow::{Context, Result};
use sethu_core::identity::DeviceId;
use std::net::SocketAddr;
use tokio::{net::UdpSocket, sync::oneshot, task::JoinHandle, time};
use tracing::{debug, warn};

pub struct RelayTunnel {
    /// Give this address to `Endpoint::connect`.
    pub proxy_addr: SocketAddr,
    task: JoinHandle<()>,
    close_tx: Option<oneshot::Sender<()>>,
}

impl RelayTunnel {
    pub fn close(&mut self) {
        if let Some(tx) = self.close_tx.take() {
            let _ = tx.send(());
        }
        self.task.abort();
    }
}

impl Drop for RelayTunnel {
    fn drop(&mut self) {
        self.close();
    }
}

/// Register with the relay and bridge one peer's QUIC traffic to `quic_local`.
pub async fn open(
    relay: SocketAddr,
    me: DeviceId,
    peer: DeviceId,
    quic_local: SocketAddr,
) -> Result<RelayTunnel> {
    let socket = UdpSocket::bind("127.0.0.1:0")
        .await
        .context("binding relay shim socket")?;
    let proxy_addr = socket.local_addr()?;
    socket
        .send_to(format!("REGISTER|{}", me).as_bytes(), relay)
        .await?;

    // Wait for the server to acknowledge registration before dialing.
    let mut buf = vec![0u8; 65_507];
    loop {
        let (len, from) = time::timeout(std::time::Duration::from_secs(3), socket.recv_from(&mut buf))
            .await
            .context("relay registration timed out")??;
        if from == relay && &buf[..len] == b"REGISTERED" {
            break;
        }
    }

    let target = peer.to_hex();
    let (close_tx, mut close_rx) = oneshot::channel::<()>();
    let task = tokio::spawn(async move {
        let mut buf = vec![0u8; 65_507];
        loop {
            tokio::select! {
                _ = &mut close_rx => break,
                result = socket.recv_from(&mut buf) => {
                    let (len, from) = match result {
                        Ok(v) => v,
                        Err(e) => {
                            warn!(error = %e, "relay shim stopped");
                            break;
                        }
                    };
                    if from == relay {
                        // DELIVER|<source>|<datagram>
                        if let Some(payload) = strip_header(&buf[..len], b"DELIVER|") {
                            if let Err(e) = socket.send_to(payload, quic_local).await {
                                debug!(error = %e, "failed to hand datagram to QUIC");
                            }
                        }
                    } else if from == quic_local {
                        // FORWARD|<target>|<source>|<datagram> — the sender's
                        // identity travels with the datagram so the relay
                        // never has to guess it from the socket address.
                        let me_hex = me.to_hex();
                        let mut out = Vec::with_capacity(11 + target.len() + me_hex.len() + len);
                        out.extend_from_slice(b"FORWARD|");
                        out.extend_from_slice(target.as_bytes());
                        out.push(b'|');
                        out.extend_from_slice(me_hex.as_bytes());
                        out.push(b'|');
                        out.extend_from_slice(&buf[..len]);
                        if let Err(e) = socket.send_to(&out, relay).await {
                            debug!(error = %e, "failed to forward datagram to relay");
                        }
                    }
                }
            }
        }
    });

    Ok(RelayTunnel {
        proxy_addr,
        task,
        close_tx: Some(close_tx),
    })
}

fn strip_header<'a>(packet: &'a [u8], header: &[u8]) -> Option<&'a [u8]> {
    if !packet.starts_with(header) {
        return None;
    }
    let rest = &packet[header.len()..];
    let end = rest.iter().position(|b| *b == b'|')?;
    Some(&rest[end + 1..])
}
