use std::{
    collections::HashSet,
    net::{SocketAddr, TcpStream},
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};

use gpui::{
    Bounds, div, prelude::*, px, relative, rgb, App, Context, FontWeight, Hsla, IntoElement,
    Render, SharedString, Window, WindowBounds, WindowOptions,
};
use gpui_platform::application;
use gpui_component::{
    button::Button, input::OtpInput, input::OtpState, Root, button::ButtonVariants as _,
};
use serde_json::{json, Value};

// ---------------------------------------------------------------------------
// Design tokens
// ---------------------------------------------------------------------------

fn c(hex: u32) -> Hsla {
    rgb(hex).into()
}
fn bg() -> Hsla {
    c(0xFBFAF6)
}
fn sidebar_bg() -> Hsla {
    c(0xF4F1EA)
}
fn surface() -> Hsla {
    c(0xFFFFFF)
}
fn border_c() -> Hsla {
    c(0xE4E0D6)
}
fn text_c() -> Hsla {
    c(0x1B1D22)
}
fn secondary_c() -> Hsla {
    c(0x5B5F68)
}
fn muted_c() -> Hsla {
    c(0x9A9EA6)
}
fn accent() -> Hsla {
    c(0x2F5BFF)
}
fn accent_tint() -> Hsla {
    c(0xE8EDFF)
}
fn success() -> Hsla {
    c(0x17A26B)
}
fn success_tint() -> Hsla {
    c(0xE3F5EC)
}
fn warning() -> Hsla {
    c(0xD98A14)
}
fn warning_tint() -> Hsla {
    c(0xFBF0DC)
}
fn error() -> Hsla {
    c(0xD8453A)
}
fn error_tint() -> Hsla {
    c(0xFBE6E3)
}

fn control_addr() -> SocketAddr {
    let port = std::env::var("SETHU_CONTROL_PORT")
        .ok()
        .and_then(|s| s.parse::<u16>().ok())
        .unwrap_or(9700);
    format!("127.0.0.1:{port}").parse().unwrap()
}

fn call(payload: Value) -> Result<Value, String> {
    use std::io::{BufRead, BufReader, Write};
    let addr = control_addr();
    let mut stream = TcpStream::connect_timeout(&addr, Duration::from_millis(500))
        .map_err(|e| format!("Daemon unreachable at {addr}: {e}"))?;
    stream.set_read_timeout(Some(Duration::from_secs(3))).ok();
    stream.set_write_timeout(Some(Duration::from_secs(3))).ok();
    let mut bytes = serde_json::to_vec(&payload).map_err(|e| e.to_string())?;
    bytes.push(b'\n');
    stream.write_all(&bytes).map_err(|e| e.to_string())?;
    let mut response = String::new();
    BufReader::new(stream)
        .read_line(&mut response)
        .map_err(|e| e.to_string())?;
    let value: Value = serde_json::from_str(response.trim())
        .map_err(|e| format!("Invalid daemon response: {e}"))?;
    if value.get("ok").and_then(Value::as_bool) != Some(true) {
        return Err(value
            .get("message")
            .and_then(Value::as_str)
            .unwrap_or("Daemon error")
            .to_string());
    }
    Ok(value.get("data").cloned().unwrap_or(Value::Null))
}

fn poll_all() -> Result<Snapshot, String> {
    let status = call(json!({"cmd": "status"}));
    let received = call(json!({"cmd": "received", "limit": 200}));
    let inbox = call(json!({"cmd": "inbox"}));
    let history = call(json!({"cmd": "history"}));
    let logs = call(json!({"cmd": "logs", "limit": 200}));
    match (status, received, inbox, history, logs) {
        (Ok(status), Ok(received), Ok(inbox), Ok(history), Ok(logs)) => Ok(Snapshot {
            status,
            received: received.as_array().cloned().unwrap_or_default(),
            inbox: inbox.as_array().cloned().unwrap_or_default(),
            history: history.as_array().cloned().unwrap_or_default(),
            logs: logs
                .as_array()
                .cloned()
                .unwrap_or_default()
                .iter()
                .filter_map(Value::as_str)
                .map(str::to_string)
                .collect(),
            error: None,
        }),
        (Err(e), _, _, _, _)
        | (_, Err(e), _, _, _)
        | (_, _, Err(e), _, _)
        | (_, _, _, Err(e), _)
        | (_, _, _, _, Err(e)) => Err(e),
    }
}

#[derive(Clone)]
struct Snapshot {
    status: Value,
    received: Vec<Value>,
    inbox: Vec<Value>,
    history: Vec<Value>,
    logs: Vec<String>,
    error: Option<String>,
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Tab {
    Transfers,
    Machines,
    Feed,
    Network,
    Settings,
}

fn elide(text: &str, max: usize) -> String {
    if text.chars().count() > max {
        format!("{}…", text.chars().take(max - 1).collect::<String>())
    } else {
        text.to_string()
    }
}

fn relative_time(ts_ms: i64) -> String {
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0);
    let seconds = (now - ts_ms).max(0) / 1000;
    if seconds < 60 {
        "just now".into()
    } else if seconds < 3600 {
        format!("{}m ago", seconds / 60)
    } else if seconds < 86400 {
        format!("{}h ago", seconds / 3600)
    } else {
        format!("{}d ago", seconds / 86400)
    }
}

// ---------------------------------------------------------------------------
// AppView
// ---------------------------------------------------------------------------

struct AppView {
    snapshot: Option<Snapshot>,
    tab: Tab,
    code: gpui::Entity<OtpState>,
    toast: Option<(String, Instant)>,
    started: Instant,
}

impl AppView {
    fn new(window: &mut Window, cx: &mut Context<Self>) -> Self {
        let code = cx.new(|cx| OtpState::new(6, window, cx));

        cx.spawn(async move |this, cx| {
            loop {
                let snap = cx
                    .background_executor()
                    .spawn(async { poll_all() })
                    .await;
                if let Ok(snap) = snap {
                    this.update(cx, |view, cx| {
                        view.snapshot = Some(snap);
                        cx.notify();
                    })
                    .ok();
                }
                cx.background_executor()
                    .timer(Duration::from_millis(700))
                    .await;
            }
        })
        .detach();

        Self {
            snapshot: None,
            tab: Tab::Transfers,
            code,
            toast: None,
            started: Instant::now(),
        }
    }

    fn toast(&mut self, message: impl Into<SharedString>) {
        self.toast = Some((message.into().to_string(), Instant::now()));
    }

    fn act(&mut self, payload: Value, message: &str) {
        match call(payload) {
            Ok(_) => self.toast(message),
            Err(e) => self.toast(e),
        }
    }

    fn status(&self) -> Value {
        self.snapshot
            .as_ref()
            .map(|s| s.status.clone())
            .unwrap_or(Value::Null)
    }

}

impl Render for AppView {
    fn render(&mut self, _window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let toast = self
            .toast
            .as_ref()
            .filter(|(_, at)| at.elapsed() < Duration::from_secs(3))
            .map(|(msg, _)| msg.clone());

        let mut root = div()
            .relative()
            .size_full()
            .flex()
            .bg(bg())
            .text_color(rgb(0x1B1D22))
;

        root = root.child(self.sidebar(cx));
        root = root.child(self.main_panel(cx));

        if let Some(message) = toast {
            root = root.child(
                div()
                    .absolute()
                    .left_0()
                    .right_0()
                    .bottom(px(20.0))
                    .flex()
                    .justify_center()
                    .child(
                        div()
                            .px_4()
                            .py_2()
                            .rounded(px(9.0))
                            .bg(rgb(0x1E2026))
                            .text_color(rgb(0xFFFFFF))
                            .text_size(px(13.0))
                            .child(SharedString::from(message)),
                    ),
            );
        }
        root
    }
}

fn card() -> Div {
    div()
        .rounded(px(12.0))
        .border_1()
        .border_color(border_c())
        .bg(surface())
        .p_3()
        .flex()
        .flex_col()
        .gap_1()
}

type Div = gpui::Div;

// ---------------------------------------------------------------------------
// Sidebar
// ---------------------------------------------------------------------------

impl AppView {
    fn sidebar(&mut self, cx: &mut Context<Self>) -> impl IntoElement {
        let status = self.status();
        let name = status
            .get("name")
            .and_then(Value::as_str)
            .unwrap_or("This device");
        let san = status
            .get("cert_san")
            .and_then(Value::as_str)
            .unwrap_or("sethu:…");

        div()
            .w(px(272.0))
            .h_full()
            .flex()
            .flex_col()
            .bg(sidebar_bg())
            .border_r_1()
            .border_color(border_c())
            .px_4()
            .pt_4()
            .pb_3()
            .gap_2()
            .child(
                div().flex().items_center().gap_2().child(
                    div()
                        .size(px(38.0))
                        .rounded(px(10.0))
                        .bg(accent())
                        .flex()
                        .items_center()
                        .justify_center()
                        .text_color(rgb(0xFFFFFF))
                        .text_size(px(20.0))
                        .font_weight(FontWeight::BOLD)
                        .child("S"),
                ),
            )
            .child(
                Button::new("pair-device")
                    .primary()
                    .label("Pair device")
                    .on_click(cx.listener(|this, _, _, _| {
                        this.act(json!({"cmd": "pair_create"}), "Pairing code created");
                    })),
            )
            .child(
                div()
                    .rounded(px(12.0))
                    .border_1()
                    .border_color(border_c())
                    .bg(surface())
                    .p_3()
                    .gap_1()
                    .child(
                        div()
                            .text_size(px(13.5))
                            .font_weight(FontWeight::SEMIBOLD)
                            .text_color(c(0x1B1D22))
                            .child(SharedString::from(elide(name, 26))),
                    )
                    .child(
                        div()
                            .text_size(px(11.0))
                            .text_color(muted_c())
                            .child(SharedString::from(san.to_string())),
                    ),
            )
            .child(self.nav_buttons(cx))
            .child(self.quick_pair(cx))
            .child(self.status_footer())
    }

    fn nav_buttons(&mut self, cx: &mut Context<Self>) -> impl IntoElement {
        let transfer_count = self
            .status()
            .get("transfers")
            .and_then(Value::as_array)
            .map(Vec::len)
            .unwrap_or(0);
        let feed_count = self
            .snapshot
            .as_ref()
            .map(|s| s.received.len())
            .unwrap_or(0);
        let peer_count = self
            .status()
            .get("peers")
            .and_then(Value::as_array)
            .map(Vec::len)
            .unwrap_or(0);

        let nav = [
            (Tab::Transfers, "File Transfers", transfer_count),
            (Tab::Machines, "Machines", peer_count),
            (Tab::Feed, "Live Feed", feed_count),
            (Tab::Network, "Network & Logs", 0),
            (Tab::Settings, "Settings", 0),
        ];

        let mut container = div().flex().flex_col().gap_1();
        for (tab, label, count) in nav {
            let active = self.tab == tab;
            let text = if count > 0 {
                format!("{label}  {count}")
            } else {
                label.to_string()
            };
            container = container.child(
                div()
                    .id(SharedString::from(format!("nav-{label}")))
                    .px_3()
                    .py_2()
                    .rounded(px(8.0))
                    .text_size(px(13.0))
                    .font_weight(if active {
                        FontWeight::SEMIBOLD
                    } else {
                        FontWeight::NORMAL
                    })
                    .text_color(if active { text_c() } else { secondary_c() })
                    .bg(if active {
                        c(0xE8EDFF)
                    } else {
                        Hsla::transparent_black()
                    })
                    .hover(|this| this.bg(accent_tint()))
                    .on_click(cx.listener(move |this, _, _, cx| {
                        this.tab = tab;
                        cx.notify();
                    }))
                    .child(SharedString::from(text)),
            );
        }
        container
    }

    fn quick_pair(&mut self, cx: &mut Context<Self>) -> impl IntoElement {
        let code = self
            .status()
            .get("last_code")
            .and_then(Value::as_str)
            .unwrap_or("")
            .to_string();

        let display = if code.len() == 6 {
            format!("{} {}", &code[..3], &code[3..])
        } else {
            "— — —".to_string()
        };

        div()
            .rounded(px(12.0))
            .border_1()
            .border_color(border_c())
            .bg(surface())
            .p_3()
            .gap_2()
            .child(
                div()
                    .text_size(px(11.0))
                    .font_weight(FontWeight::SEMIBOLD)
                    .text_color(muted_c())
                    .child("QUICK PAIR"),
            )
            .child(
                div()
                    .text_size(px(22.0))
                    
                    .text_color(c(0x2F5BFF))
                    .child(SharedString::from(display)),
            )
            .child(
                div()
                    .text_size(px(11.0))
                    .text_color(muted_c())
                    .child("Enter this code on the other device"),
            )
            .child(OtpInput::new(&self.code).groups(2))
            .child(
                Button::new("pair-join")
                    .label("Join pairing room")
                    .on_click(cx.listener(|this, _, _, cx| {
                        let code = this.code.read(cx).value().to_string();
                        this.act(json!({"cmd": "pair_join", "code": code}), "Joining room…");
                    })),
            )
    }

    fn status_footer(&self) -> impl IntoElement {
        let connected = self
            .snapshot
            .as_ref()
            .and_then(|s| s.error.as_ref())
            .is_none();
        let status_val = self.status();
        let ip = status_val
            .get("direct_addrs")
            .and_then(Value::as_array)
            .and_then(|a| a.first())
            .and_then(Value::as_str)
            .and_then(|s| s.split(':').next())
            .unwrap_or("127.0.0.1");

        div()
            .mt_auto()
            .flex()
            .flex_col()
            .gap_1()
            .child(
                div().flex().items_center().gap_1().child(
                    div()
                        .text_size(px(11.5))
                        .text_color(if connected { success() } else { error() })
                        .child(if connected {
                            "● Online on local network"
                        } else {
                            "● Offline"
                        }),
                ),
            )
            .child(
                div()
                    .flex()
                    .justify_between()
                    .child(
                        div()
                            .text_size(px(11.0))
                            .text_color(muted_c())
                            .child("Port"),
                    )
                    .child(
                        div()
                            .text_size(px(11.0))
                            .text_color(c(0x5B5F68))
                            .child("9700"),
                    ),
            )
            .child(
                div()
                    .flex()
                    .justify_between()
                    .child(
                        div()
                            .text_size(px(11.0))
                            .text_color(muted_c())
                            .child("Local IP"),
                    )
                    .child(
                        div()
                            .text_size(px(11.0))
                            .text_color(c(0x5B5F68))
                            .child(SharedString::from(ip.to_string())),
                    ),
            )
            .child(
                div()
                    .flex()
                    .justify_between()
                    .child(
                        div()
                            .text_size(px(11.0))
                            .text_color(muted_c())
                            .child("Encryption"),
                    )
                    .child(
                        div()
                            .text_size(px(11.0))
                            .text_color(c(0x5B5F68))
                            .child("TLS 1.3"),
                    ),
            )
    }

    // -----------------------------------------------------------------------
    // Main panel
    // -----------------------------------------------------------------------
    fn main_panel(&mut self, cx: &mut Context<Self>) -> impl IntoElement {
        let (title, subtitle) = match self.tab {
            Tab::Transfers => ("File Transfers", "Local peer-to-peer, no cloud"),
            Tab::Machines => ("Machines", "Devices available on your network"),
            Tab::Feed => ("Live Feed", "Notifications mirrored from paired devices"),
            Tab::Network => ("Network & Logs", "Daemon telemetry and transport state"),
            Tab::Settings => ("Settings", "Application and daemon configuration"),
        };

        let connected = self
            .snapshot
            .as_ref()
            .and_then(|s| s.status.get("signaling_connected"))
            .and_then(Value::as_bool)
            .unwrap_or(false);
        let signaling = self
            .snapshot
            .as_ref()
            .and_then(|s| s.status.get("signaling_url"))
            .and_then(Value::as_str)
            .unwrap_or("ws://…");
        let relay = self
            .snapshot
            .as_ref()
            .and_then(|s| s.status.get("relay"))
            .and_then(Value::as_str)
            .unwrap_or("…");

        div()
            .flex_1()
            .h_full()
            .flex()
            .flex_col()
            .px_5()
            .pt_4()
            .pb_3()
            .child(
                div().flex().items_center().gap_2().child(
                    div()
                        .text_size(px(22.0))
                        .font_weight(FontWeight::BOLD)
                        .text_color(c(0x1B1D22))
                        .child(title),
                )
                .child(
                    div()
                        .text_size(px(12.0))
                        .text_color(muted_c())
                        .child(subtitle),
                )
                .child(div().flex_1())
                .child(
                    div()
                        .flex()
                        .items_center()
                        .gap_2()
                        .child(
                            div()
                                .text_size(px(11.0))
                                .text_color(if connected { success() } else { error() })
                                .child(if connected { "●" } else { "●" }),
                        )
                        .child(
                            div()
                                .text_size(px(11.0))
                                .text_color(muted_c())
                                .child(format!("{signaling} · udp {relay}")),
                        ),
                ),
            )
            .child(div().h(px(1.0)).bg(border_c()).mt_2().mb_3())
            .child(self.page(cx))
    }

    fn page(&mut self, cx: &mut Context<Self>) -> impl IntoElement {
        match self.tab {
            Tab::Transfers => self.transfers_view().into_any_element(),
            Tab::Machines => self.machines_view().into_any_element(),
            Tab::Feed => self.feed_view().into_any_element(),
            Tab::Network => self.network_view().into_any_element(),
            Tab::Settings => self.settings_view(cx).into_any_element(),
        }
    }

    // -----------------------------------------------------------------------
    // Transfers view
    // -----------------------------------------------------------------------
    fn transfers_view(&self) -> impl IntoElement {
        let status = self.status();
        let transfers = status
            .get("transfers")
            .and_then(Value::as_array)
            .cloned()
            .unwrap_or_default();
        let history = self
            .snapshot
            .as_ref()
            .map(|s| s.history.clone())
            .unwrap_or_default();

        let mut view = div().flex().flex_col().gap_3();

        view = view.child(
            div()
                .rounded(px(14.0))
                .border_1()
                .border_color(accent())
                .bg(surface())
                .p_4()
                .flex()
                .flex_col()
                .items_center()
                .gap_1()
                .child(
                    div()
                        .text_size(px(15.0))
                        .font_weight(FontWeight::SEMIBOLD)
                        .text_color(c(0x1B1D22))
                        .child("Drop files here to send"),
                )
                .child(
                    div()
                        .text_size(px(12.0))
                        .text_color(muted_c())
                        .child("Transfers stay local, peer-to-peer — nothing touches a cloud"),
                ),
        );

        view = view.child(
            div()
                .text_size(px(12.0))
                .font_weight(FontWeight::SEMIBOLD)
                .text_color(muted_c())
                .child("ACTIVE"),
        );

        if transfers.is_empty() {
            view = view.child(card().child(
                div()
                    .text_size(px(12.5))
                    .text_color(muted_c())
                    .child("No transfers in progress"),
            ));
        }

        for transfer in transfers {
            let name = transfer
                .get("name")
                .and_then(Value::as_str)
                .unwrap_or("transfer")
                .to_string();
            let direction = transfer
                .get("direction")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_string();
            let progress = transfer
                .get("progress")
                .and_then(Value::as_f64)
                .unwrap_or(0.0) as f32;
            let size = transfer.get("size").and_then(Value::as_u64).unwrap_or(0);

            view = view.child(
                card()
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap_2()
                            .child(
                                div()
                                    .text_size(px(13.5))
                                    .font_weight(FontWeight::SEMIBOLD)
                                    .text_color(c(0x1B1D22))
                                    .child(SharedString::from(name)),
                            )
                            .child(
                                div()
                                    .text_size(px(11.0))
                                    .text_color(muted_c())
                                    .child(SharedString::from(direction)),
                            )
                            .child(
                                div()
                                    .text_size(px(11.0))
                                    .text_color(muted_c())
                                    .child(format!("{:.1} MiB", size as f64 / 1_048_576.0)),
                            ),
                    )
                    .child(
                        div()
                            .w_full()
                            .h(px(6.0))
                            .rounded(px(3.0))
                            .bg(c(0xEEEBE3))
                            .child(
                                div()
                                    .w(relative(progress.clamp(0.0, 1.0)))
                                    .h_full()
                                    .rounded(px(3.0))
                                    .bg(if progress >= 0.999 {
                                        success()
                                    } else {
                                        accent()
                                    }),
                            ),
                    )
                    .child(
                        div()
                            .text_size(px(10.5))
                            .text_color(muted_c())
                            .child(format!("{:.0}%", progress * 100.0)),
                    ),
            );
        }

        view = view.child(
            div()
                .text_size(px(12.0))
                .font_weight(FontWeight::SEMIBOLD)
                .text_color(muted_c())
                .child("RECENT"),
        );

        let recent: Vec<Value> = history.iter().rev().take(12).cloned().collect();
        if recent.is_empty() {
            view = view.child(card().child(
                div()
                    .text_size(px(12.5))
                    .text_color(muted_c())
                    .child("No completed transfers yet"),
            ));
        }
        for entry in recent {
            let name = entry
                .get("name")
                .and_then(Value::as_str)
                .unwrap_or("transfer")
                .to_string();
            let status_text = entry
                .get("status")
                .and_then(Value::as_str)
                .unwrap_or("Waiting")
                .to_string();
            let size = entry.get("size").and_then(Value::as_u64).unwrap_or(0);
            let (tint, text) = match status_text.as_str() {
                "Delivered" => (success_tint(), success()),
                "Failed" => (error_tint(), error()),
                _ => (warning_tint(), warning()),
            };
            view = view.child(
                card()
                    .child(
                        div().flex().items_center().gap_2().child(
                            div()
                                .text_size(px(12.5))
                                .font_weight(FontWeight::SEMIBOLD)
                                .text_color(c(0x1B1D22))
                                .child(SharedString::from(name)),
                        ),
                    )
                    .child(
                        div().flex().items_center().gap_2().child(
                            div()
                                .text_size(px(10.5))
                                .text_color(muted_c())
                                .child(format!("{:.1} MiB", size as f64 / 1_048_576.0)),
                        ),
                    )
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap_1()
                            .child(div().size(px(6.0)).rounded_full().bg(tint))
                            .child(
                                div()
                                    .text_size(px(11.0))
                                    .font_weight(FontWeight::SEMIBOLD)
                                    .text_color(text)
                                    .child(SharedString::from(status_text)),
                            ),
                    ),
            );
        }

        view
    }

    // -----------------------------------------------------------------------
    // Settings view
    // -----------------------------------------------------------------------
    fn settings_view(&mut self, cx: &mut Context<Self>) -> impl IntoElement {
        let status = self.status();
        let profile = status
            .get("profile")
            .and_then(Value::as_str)
            .unwrap_or("default");
        let http_port = status
            .get("http_port")
            .and_then(Value::as_u64)
            .unwrap_or(9702);
        let uptime_ms = self.started.elapsed().as_millis();
        let uptime = if uptime_ms < 60_000 {
            format!("{}s", uptime_ms / 1000)
        } else {
            format!("{}m {}s", uptime_ms / 60_000, (uptime_ms / 1000) % 60)
        };
        let inbox_count = self
            .snapshot
            .as_ref()
            .map(|s| s.inbox.len())
            .unwrap_or(0);
        let received_count = self
            .snapshot
            .as_ref()
            .map(|s| s.received.len())
            .unwrap_or(0);

        fn row(label: &str, value: String) -> Div {
            div()
                .flex()
                .items_center()
                .justify_between()
                .py_1()
                .child(
                    div()
                        .text_size(px(12.5))
                        .text_color(c(0x5B5F68))
                        .child(SharedString::from(label)),
                )
                .child(
                    div()
                        .text_size(px(12.5))
                        .font_weight(FontWeight::SEMIBOLD)
                        .text_color(c(0x1B1D22))
                        .child(SharedString::from(value)),
                )
        }

        let control_addr = status
            .get("control_addr")
            .and_then(Value::as_str)
            .unwrap_or("127.0.0.1:9700")
            .to_string();

        let mut view = div().flex().flex_col().gap_3().max_w(px(560.0));

        view = view.child(
            card()
                .child(
                    div()
                        .text_size(px(11.0))
                        .font_weight(FontWeight::SEMIBOLD)
                        .text_color(muted_c())
                        .child("DAEMON"),
                )
                .child(row("Profile", profile.to_string()))
                .child(row("Control port", control_addr))
                .child(row("Mobile HTTP port", format!("0.0.0.0:{http_port}")))
                .child(row("Encryption", "TLS 1.3 (self-signed)".into()))
                .child(row("Uptime", uptime))
                .child(row("Inbox files", inbox_count.to_string()))
                .child(row("Stored notifications", received_count.to_string())),
        );

        view = view.child(
            card()
                .child(
                    div()
                        .text_size(px(11.0))
                        .font_weight(FontWeight::SEMIBOLD)
                        .text_color(muted_c())
                        .child("ACTIONS"),
                )
                .child(
                    div().flex().items_center().gap_2().child(
                        Button::new("clear-received")
                            .label("Clear received notifications")
                            .on_click(cx.listener(|this, _, _, cx| {
                                this.act(json!({"cmd": "clear_received"}), "Received notifications cleared");
                                cx.notify();
                            })),
                    ),
                )
                .child(
                    div().flex().items_center().gap_2().child(
                        Button::new("test-notify")
                            .label("Send test notification to feed")
                            .on_click(cx.listener(|this, _, _, cx| {
                                this.act(
                                    json!({
                                        "cmd": "notify",
                                        "app": "Sethu",
                                        "title": "Test notification",
                                        "body": "If you can read this, the feed works.",
                                        "category": "system"
                                    }),
                                    "Test notification sent",
                                );
                                cx.notify();
                            })),
                    ),
                ),
        );

        view = view.child(
            card()
                .child(
                    div()
                        .text_size(px(11.0))
                        .font_weight(FontWeight::SEMIBOLD)
                        .text_color(muted_c())
                        .child("NOTIFICATION SOURCES"),
                )
                .child(
                    div()
                        .text_size(px(12.0))
                        .text_color(c(0x5B5F68))
                        .child("Bridge JSONL file, helper command, and mobile HTTP endpoints feed the same pipeline. Every event that reaches the daemon is mirrored to trusted peers — no category filtering."),
                ),
        );

        view
    }

    // -----------------------------------------------------------------------
    // Machines view
    // -----------------------------------------------------------------------
    fn machines_view(&self) -> impl IntoElement {
        let status = self.status();
        let mut devices: Vec<Value> = status
            .get("peers")
            .and_then(Value::as_array)
            .cloned()
            .unwrap_or_default();
        let local = json!({
            "id": status.get("device_id").and_then(Value::as_str).unwrap_or(""),
            "name": status.get("name").and_then(Value::as_str).unwrap_or("This device"),
            "os": "macOS",
            "relayed": false,
            "rtt_ms": 0,
            "addrs": status.get("direct_addrs").cloned().unwrap_or(json!([])),
            "local": true,
        });
        devices.insert(0, local);

        let mut view = div().flex().flex_col().gap_3();
        view = view.child(
            div()
                .text_size(px(22.0))
                .font_weight(FontWeight::BOLD)
                .text_color(c(0x1B1D22))
                .child("Machines"),
        );

        for device in devices {
            let name = device
                .get("name")
                .and_then(Value::as_str)
                .unwrap_or("device")
                .to_string();
            let device_id = device
                .get("id")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_string();
            let relayed = device.get("relayed").and_then(Value::as_bool) == Some(true);
            let rtt = device.get("rtt_ms").and_then(Value::as_u64).unwrap_or(0);
            let address = device
                .get("addrs")
                .and_then(Value::as_array)
                .and_then(|a| a.first())
                .and_then(Value::as_str)
                .unwrap_or("—")
                .to_string();

            view = view.child(
                card()
                    .child(
                        div().flex().items_center().gap_2().child(
                            div()
                                .text_size(px(14.0))
                                .font_weight(FontWeight::SEMIBOLD)
                                .text_color(c(0x1B1D22))
                                .child(SharedString::from(name)),
                        ),
                    )
                    .child(
                        div()
                            .text_size(px(11.0))
                            .text_color(muted_c())
                            .child(SharedString::from(device_id)),
                    )
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap_2()
                            .child(
                                div()
                                    .text_size(px(11.0))
                                    .text_color(if relayed { warning() } else { success() })
                                    .child(if relayed { "UDP Relay" } else { "Direct QUIC" }),
                            )
                            .child(
                                div()
                                    .text_size(px(10.5))
                                    .text_color(muted_c())
                                    .child(format!("{rtt} ms")),
                            ),
                    )
                    .child(
                        div()
                            .text_size(px(11.0))
                            .text_color(muted_c())
                            .child(SharedString::from(address)),
                    ),
            );
        }

        view
    }

    // -----------------------------------------------------------------------
    // Feed view
    // -----------------------------------------------------------------------
    fn feed_view(&self) -> impl IntoElement {
        let status = self.status();
        let trusted: HashSet<String> = status
            .get("trusted_peers")
            .and_then(Value::as_array)
            .map(|a| a.iter().filter_map(Value::as_str).map(str::to_string).collect())
            .unwrap_or_default();
        let owner = status
            .get("device_id")
            .and_then(Value::as_str)
            .unwrap_or("");
        let received: Vec<Value> = self
            .snapshot
            .as_ref()
            .map(|s| s.received.clone())
            .unwrap_or_default()
            .into_iter()
            .filter(|item| {
                let from = item.get("from").and_then(Value::as_str).unwrap_or("");
                let scope = item.get("owner_scope").and_then(Value::as_str).unwrap_or("");
                (trusted.contains(from) || from == owner) && (scope.is_empty() || scope == owner)
            })
            .collect();

        let mut view = div().flex().flex_col().gap_3();
        view = view.child(
            div()
                .flex()
                .items_center()
                .gap_2()
                .child(
                    div()
                        .text_size(px(22.0))
                        .font_weight(FontWeight::BOLD)
                        .text_color(c(0x1B1D22))
                        .child("Live Feed"),
                )
                .child(
                    div()
                        .text_size(px(11.0))
                        .text_color(c(0xD8453A))
                        .child("● LIVE"),
                ),
        );

        if received.is_empty() {
            view = view.child(card().child(
                div()
                    .text_size(px(13.0))
                    .text_color(muted_c())
                    .child("Waiting for notifications"),
            ));
        }

        for item in received.iter().rev() {
            let category = item.get("category").and_then(Value::as_str).unwrap_or("app");
            let (color, tint) = match category {
                "call" => (error(), error_tint()),
                "message" => (success(), success_tint()),
                "system" => (warning(), warning_tint()),
                _ => (accent(), accent_tint()),
            };
            let is_call = category == "call";
            let when = item
                .get("ts_ms")
                .and_then(Value::as_i64)
                .map(relative_time)
                .unwrap_or_default();
            let title = item
                .get("title")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_string();
            let body = item.get("body").and_then(Value::as_str).unwrap_or("").to_string();

            view = view.child(
                card()
                    .bg(if is_call { tint } else { surface() })
                    .border_color(if is_call { error() } else { border_c() })
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap_2()
                            .child(
                                div()
                                    .text_size(px(11.0))
                                    .font_weight(FontWeight::BOLD)
                                    .text_color(color)
                                    .child(SharedString::from(category.to_uppercase())),
                            )
                            .child(div().flex_1())
                            .child(
                                div()
                                    .text_size(px(11.0))
                                    .text_color(muted_c())
                                    .child(SharedString::from(when)),
                            ),
                    )
                    .child(
                        div()
                            .text_size(px(14.0))
                            .font_weight(FontWeight::SEMIBOLD)
                            .text_color(c(0x1B1D22))
                            .child(SharedString::from(title)),
                    )
                    .child(
                        div()
                            .text_size(px(13.0))
                            .text_color(c(0x5B5F68))
                            .child(SharedString::from(body)),
                    ),
            );
        }

        view
    }

    // -----------------------------------------------------------------------
    // Network view
    // -----------------------------------------------------------------------
    fn network_view(&self) -> impl IntoElement {
        let status = self.status();
        let peers = status
            .get("peers")
            .and_then(Value::as_array)
            .cloned()
            .unwrap_or_default();
        let avg_rtt = if peers.is_empty() {
            0
        } else {
            peers
                .iter()
                .map(|p| p.get("rtt_ms").and_then(Value::as_u64).unwrap_or(0))
                .sum::<u64>()
                / peers.len() as u64
        };
        let logs = self
            .snapshot
            .as_ref()
            .map(|s| s.logs.clone())
            .unwrap_or_default();

        let mut view = div().flex().flex_col().gap_3();
        view = view.child(
            div()
                .text_size(px(22.0))
                .font_weight(FontWeight::BOLD)
                .text_color(c(0x1B1D22))
                .child("Network & Logs"),
        );

        view = view.child(
            div()
                .flex()
                .gap_3()
                .child(stat_tile("Latency", &format!("{avg_rtt} ms")))
                .child(stat_tile("Peers Reachable", &peers.len().to_string())),
        );

        for line in logs.iter().rev().take(40) {
            view = view.child(
                div()
                    .text_size(px(10.5))
                    .text_color(c(0x5B5F68))
                    .child(SharedString::from(line.clone())),
            );
        }

        view
    }
}

fn stat_tile(label: &str, value: &str) -> impl IntoElement {
    card()
        .child(
            div()
                .text_size(px(11.5))
                .font_weight(FontWeight::SEMIBOLD)
                .text_color(c(0x5B5F68))
                .child(label.to_string()),
        )
        .child(
            div()
                .text_size(px(21.0))
                .font_weight(FontWeight::BOLD)
                .text_color(c(0x2F5BFF))
                .child(value.to_string()),
        )
}

fn main() {
    application().run(|cx: &mut App| {
        gpui_component::init(cx);
        let bounds = Bounds::centered(None, gpui::size(px(1180.0), px(760.0)), cx);
        cx.open_window(
            WindowOptions {
                window_bounds: Some(WindowBounds::Windowed(bounds)),
                ..Default::default()
            },
            |window, cx| {
                let view: gpui::Entity<AppView> = cx.new(|cx| AppView::new(window, cx));
                let any_view: gpui::AnyView = view.into();
                let root: gpui::Entity<Root> = cx.new(|cx| Root::new(any_view, window, cx));
                root
            },
        )
        .unwrap();
        cx.activate(true);
    });
}
