//! Model Context Protocol server over stdio for the running daemon.
//!
//! MCP clients (agents, assistants) spawn `sethu mcp` as a subprocess and
//! speak JSON-RPC 2.0 on stdin/stdout. Every tool call is forwarded to the
//! local daemon's control socket (127.0.0.1:9700), so external apps can
//! query peers, notifications and transfers, and trigger actions like
//! sending files, injecting notifications or unlinking a device.

use anyhow::Result;
use serde_json::{json, Value};
use std::io::{BufRead, BufReader, Write};

const TOOLS: &str = r#"[
  {"name":"sethu_status","description":"Full daemon status: device id, name, pairing state, signaling/relay addresses, ports","inputSchema":{"type":"object","properties":{}}},
  {"name":"sethu_peers","description":"Devices currently visible: peers, trust state, transport (direct QUIC / relay), RTT","inputSchema":{"type":"object","properties":{}}},
  {"name":"sethu_notifications","description":"Recent notifications mirrored from the user's phone and trusted desktops (calls, messages, apps, system)","inputSchema":{"type":"object","properties":{"limit":{"type":"integer","description":"How many entries to return (default 50)"}}}},
  {"name":"sethu_transfers","description":"Recent file transfer history: name, size, direction, status, peer","inputSchema":{"type":"object","properties":{}}},
  {"name":"sethu_inbox","description":"Files waiting in this device's inbox from other devices","inputSchema":{"type":"object","properties":{}}},
  {"name":"sethu_send_file","description":"Send a file or folder to every connected trusted device","inputSchema":{"type":"object","properties":{"path":{"type":"string","description":"Absolute local path to send"}},"required":["path"]}},
  {"name":"sethu_send_to_phone","description":"Queue a file for the paired phone (appears in the phone's inbox)","inputSchema":{"type":"object","properties":{"path":{"type":"string","description":"Absolute local path to send"}},"required":["path"]}},
  {"name":"sethu_notify","description":"Inject a notification into the pipeline (mirrors to all trusted peers like a real phone notification)","inputSchema":{"type":"object","properties":{"title":{"type":"string"},"body":{"type":"string"},"app":{"type":"string","description":"Source app label (default sethu)"},"category":{"type":"string","description":"call | message | app | system"}},"required":["title"]}},
  {"name":"sethu_clear_notifications","description":"Delete all stored notifications (mobile + local)","inputSchema":{"type":"object","properties":{}}},
  {"name":"sethu_create_pairing_code","description":"Create a 6-digit pairing code a new device can use within 60 seconds","inputSchema":{"type":"object","properties":{}}},
  {"name":"sethu_unpair","description":"Unlink the paired phone: purge token, mirrored notifications and transfer entries on both sides","inputSchema":{"type":"object","properties":{}}
  }
]"#;

pub fn serve() -> Result<()> {
    let stdin = std::io::stdin();
    let mut out = std::io::stdout();
    for line in stdin.lock().lines() {
        let line = line?;
        if line.trim().is_empty() {
            continue;
        }
        let msg: Value = match serde_json::from_str(&line) {
            Ok(v) => v,
            Err(_) => continue,
        };
        let method = msg.get("method").and_then(Value::as_str).unwrap_or("");
        if method.starts_with("notifications/") {
            continue; // notifications get no response
        }
        let id = msg.get("id").cloned().unwrap_or(Value::Null);
        let response = match method {
            "initialize" => reply(
                id,
                json!({
                    "protocolVersion": "2024-11-05",
                    "capabilities": { "tools": {} },
                    "serverInfo": { "name": "sethu", "version": env!("CARGO_PKG_VERSION") }
                }),
            ),
            "ping" => reply(id, json!({})),
            "tools/list" => {
                let tools: Value = serde_json::from_str(TOOLS).unwrap_or(json!([]));
                reply(id, json!({ "tools": tools }))
            }
            "tools/call" => {
                let name = msg
                    .pointer("/params/name")
                    .and_then(Value::as_str)
                    .unwrap_or("")
                    .to_string();
                let args = msg
                    .pointer("/params/arguments")
                    .cloned()
                    .unwrap_or(json!({}));
                match call_tool(&name, &args) {
                    Ok(v) => reply(
                        id,
                        json!({
                            "content": [ { "type": "text",
                                "text": serde_json::to_string_pretty(&v).unwrap_or_default() } ]
                        }),
                    ),
                    Err(e) => reply(
                        id,
                        json!({
                            "content": [ { "type": "text", "text": e } ],
                            "isError": true
                        }),
                    ),
                }
            }
            _ => reply_err(id, -32601, format!("method not found: {method}")),
        };
        out.write_all(response.as_bytes())?;
        out.write_all(b"\n")?;
        out.flush()?;
    }
    Ok(())
}

fn reply(id: Value, result: Value) -> String {
    json!({ "jsonrpc": "2.0", "id": id, "result": result }).to_string()
}

fn reply_err(id: Value, code: i64, message: String) -> String {
    json!({ "jsonrpc": "2.0", "id": id, "error": { "code": code, "message": message } })
        .to_string()
}

fn control_addr() -> std::net::SocketAddr {
    let port = std::env::var("SETHU_CONTROL_PORT")
        .ok()
        .and_then(|s| s.parse().ok())
        .unwrap_or(9700);
    format!("127.0.0.1:{port}").parse().unwrap()
}

fn control_call(payload: Value) -> Result<Value, String> {
    use std::io::Write as _;
    use std::net::TcpStream;
    let mut stream = TcpStream::connect_timeout(&control_addr(), std::time::Duration::from_millis(800))
        .map_err(|e| format!("Daemon unreachable: {e}"))?;
    stream
        .set_read_timeout(Some(std::time::Duration::from_secs(5)))
        .ok();
    let mut bytes = serde_json::to_vec(&payload).map_err(|e| e.to_string())?;
    bytes.push(b'\n');
    stream.write_all(&bytes).map_err(|e| e.to_string())?;
    let mut response = String::new();
    BufReader::new(stream)
        .read_line(&mut response)
        .map_err(|e| e.to_string())?;
    let value: Value =
        serde_json::from_str(response.trim()).map_err(|e| format!("Bad daemon response: {e}"))?;
    if value.get("ok").and_then(Value::as_bool) != Some(true) {
        return Err(value
            .get("message")
            .and_then(Value::as_str)
            .unwrap_or("Daemon error")
            .to_string());
    }
    Ok(value.get("data").cloned().unwrap_or(Value::Null))
}

fn required_path(args: &Value) -> Result<String, String> {
    args.get("path")
        .and_then(Value::as_str)
        .map(|s| s.to_string())
        .ok_or_else(|| "missing required argument: path".to_string())
}

fn call_tool(name: &str, args: &Value) -> Result<Value, String> {
    let payload = match name {
        "sethu_status" => json!({"cmd": "status"}),
        "sethu_peers" => json!({"cmd": "peers"}),
        "sethu_notifications" => json!({
            "cmd": "received",
            "limit": args.get("limit").and_then(Value::as_u64).unwrap_or(50)
        }),
        "sethu_transfers" => json!({"cmd": "history"}),
        "sethu_inbox" => json!({"cmd": "inbox"}),
        "sethu_send_file" => json!({"cmd": "send", "path": required_path(args)?}),
        "sethu_send_to_phone" => {
            json!({"cmd": "send_mobile", "path": required_path(args)?})
        }
        "sethu_notify" => json!({
            "cmd": "notify",
            "app": args.get("app").and_then(Value::as_str).unwrap_or("sethu"),
            "title": args.get("title").and_then(Value::as_str).unwrap_or(""),
            "body": args.get("body").and_then(Value::as_str).unwrap_or(""),
            "category": args.get("category").and_then(Value::as_str).unwrap_or("app")
        }),
        "sethu_clear_notifications" => json!({"cmd": "clear_received"}),
        "sethu_create_pairing_code" => json!({"cmd": "pair_create"}),
        "sethu_unpair" => json!({"cmd": "unpair"}),
        other => return Err(format!("unknown tool: {other}")),
    };
    control_call(payload)
}
