//! Linux notification bridge: emits one JSON line per D-Bus Notify signal.
//!
//! Point Sethu at it with:
//!   SETHU_NOTIFICATION_HELPER=/path/to/sethu-bridge-linux sethu daemon

use futures_util::StreamExt;
use serde_json::json;
use std::{collections::HashMap, error::Error, io::{stdout, Write}};
use zbus::{message::Type, zvariant::OwnedValue, Connection, MatchRule, MessageStream};

#[tokio::main]
async fn main() -> Result<(), Box<dyn Error>> {
    let connection = Connection::session().await?;
    let rule = MatchRule::builder()
        .msg_type(Type::Signal)
        .interface("org.freedesktop.Notifications")?
        .member("Notify")?
        .build();
    let mut stream = MessageStream::for_match_rule(rule, &connection, Some(32)).await?;

    while let Some(message) = stream.next().await {
        let message = message?;
        let (app, _id, _icon, summary, body, _actions, _hints, _timeout): (
            String,
            u32,
            String,
            String,
            String,
            Vec<String>,
            HashMap<String, OwnedValue>,
            i32,
        ) = message.body().deserialize()?;

        if summary.is_empty() && body.is_empty() {
            continue;
        }
        let category = if summary.to_lowercase().contains("call") {
            "call"
        } else if app.to_lowercase().contains("message") || summary.to_lowercase().contains("message") {
            "message"
        } else if app.to_lowercase().contains("system") {
            "system"
        } else {
            "app"
        };

        let line = json!({
            "category": category,
            "app": app,
            "title": summary,
            "body": body,
        });
        let mut out = stdout().lock();
        writeln!(out, "{line}")?;
        out.flush()?;
    }
    Ok(())
}
