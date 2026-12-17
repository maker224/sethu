//! Sethu command-line client and daemon.

mod config;
mod control;
mod crypto;
mod mcp;
mod daemon;
mod peer;
mod platform;
mod relay;
mod telemetry;

use anyhow::{anyhow, Context, Result};
use clap::{Parser, Subcommand};
use serde_json::{json, Value};
use std::{net::SocketAddr, path::PathBuf};
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};
use tracing_subscriber::prelude::*;

#[derive(Parser, Debug)]
#[command(name = "sethu", about = "Sync notifications and transfer files between your devices")]
struct Cli {
    /// Log filter, e.g. `debug` or `sethu_node=debug`.
    #[arg(long, default_value = "info")]
    log: String,

    /// Isolated session/profile. Each profile has its own identity and data.
    #[arg(long)]
    profile: Option<String>,

    #[command(subcommand)]
    command: Commands,
}

#[derive(Subcommand, Debug)]
enum Commands {
    /// Run the background daemon (keep this running on each device).
    Daemon {
        /// WebSocket URL of the signaling server.
        #[arg(long, default_value = "ws://127.0.0.1:8787")]
        signaling: String,
        /// Override the relay address advertised by the server.
        #[arg(long)]
        relay: Option<SocketAddr>,
    },
    /// Show this device's id and local state paths.
    Init,
    /// Show daemon status.
    Status,
    /// List connected peers.
    Peers,
    /// Pair with another device.
    Pair {
        #[command(subcommand)]
        action: PairAction,
    },
    /// Send a file or folder to every connected peer.
    Send { path: PathBuf },
    /// Queue a file for the paired mobile device.
    SendMobile { path: PathBuf },
    /// Run a Model Context Protocol server over stdio (for agents/assistants).
    Mcp,
    /// Inject a notification into the local bridge (for testing/native helpers).
    Notify {
        #[arg(long, default_value = "sethu")]
        app: String,
        #[arg(long)]
        title: String,
        #[arg(long, default_value = "")]
        body: String,
        #[arg(long, default_value = "app")]
        category: String,
        #[arg(long)]
        sender: Option<String>,
    },
}

#[derive(Subcommand, Debug)]
enum PairAction {
    /// Create a room and print a six-digit code.
    Create,
    /// Join a room using a code from the other device.
    Join { code: String },
}

#[tokio::main]
async fn main() -> Result<()> {
    let cli = Cli::parse();
    let filter = tracing_subscriber::EnvFilter::try_new(&cli.log)
        .or_else(|_| tracing_subscriber::EnvFilter::try_from_default_env())
        .unwrap_or_else(|_| "info".into());
    tracing_subscriber::registry()
        .with(tracing_subscriber::fmt::layer().with_target(false).with_filter(filter))
        .with(telemetry::RingLayer)
        .init();

    if let Some(profile) = cli.profile {
        std::env::set_var("SETHU_PROFILE", profile);
    }

    match cli.command {
        Commands::Daemon { signaling, relay } => {
            let config = config::Config::load()?;
            daemon::run(config, signaling, relay).await
        }
        Commands::Init => {
            let config = config::Config::load()?;
            println!("device id : {}", config.device_id);
            println!("name      : {}", config.device_info.name);
            println!("state     : {}", config.root.display());
            println!("bridge    : {}", config.notifications_in.display());
            println!("inbox     : {}", config.inbox.display());
            Ok(())
        }
        Commands::Mcp => mcp::serve(),
        Commands::Status => request(json!({"cmd": "status"})).await,
        Commands::Peers => request(json!({"cmd": "peers"})).await,
        Commands::Pair { action } => match action {
            PairAction::Create => request(json!({"cmd": "pair_create"})).await,
            PairAction::Join { code } => request(json!({"cmd": "pair_join", "code": code})).await,
        },
        Commands::Send { path } => {
            request(json!({"cmd": "send", "path": path.display().to_string()})).await
        }
        Commands::SendMobile { path } => {
            request(json!({"cmd": "send_mobile", "path": path.display().to_string()})).await
        }
        Commands::Notify {
            app,
            title,
            body,
            category,
            sender,
        } => {
            request(json!({
                "cmd": "notify",
                "app": app,
                "title": title,
                "body": body,
                "category": category,
                "sender": sender,
            }))
            .await
        }
    }
}

async fn request(payload: Value) -> Result<()> {
    let addr = config::control_addr();
    let mut stream = tokio::net::TcpStream::connect(addr)
        .await
        .with_context(|| format!("cannot reach daemon at {addr}; is `sethu daemon` running?"))?;
    let mut line = serde_json::to_vec(&payload)?;
    line.push(b'\n');
    stream.write_all(&line).await?;
    stream.flush().await?;

    let mut reader = BufReader::new(stream);
    let mut response = String::new();
    if reader.read_line(&mut response).await? == 0 {
        return Err(anyhow!("daemon closed the connection without a response"));
    }
    let value: Value = serde_json::from_str(response.trim())?;
    if let Some(data) = value.get("data") {
        println!("{}", serde_json::to_string_pretty(data)?);
    }
    if let Some(message) = value.get("message").and_then(Value::as_str) {
        println!("{message}");
    }
    if value.get("ok").and_then(Value::as_bool) != Some(true) {
        return Err(anyhow!("daemon rejected the request"));
    }
    Ok(())
}
