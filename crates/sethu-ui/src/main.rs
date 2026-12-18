use std::{
    collections::HashSet,
    net::{SocketAddr, TcpStream},
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};

use gpui::{
    Bounds, div, prelude::*, px, relative, rgb, App, ClipboardItem, Context, ExternalPaths,
    FontWeight, Hsla, IntoElement, Render, SharedString, TextAlign, Window, WindowBounds,
    WindowOptions,
};
use gpui_kit_assets::{AllAssets, IconName};
use gpui_platform::application;
use gpui_component::{
    button::Button, input::Input, input::InputState, input::OtpInput, input::OtpState, Icon,
    Root, Disableable as _, Sizable as _,
};
use serde_json::{json, Value};

mod dock_icon;

// ---------------------------------------------------------------------------
// Design tokens
// ---------------------------------------------------------------------------

fn c(hex: u32) -> Hsla {
    rgb(hex).into()
}
fn pill(label: &str, color: Hsla, tint: Hsla) -> Div {
    div()
        .flex()
        .items_center()
        .rounded(px(999.0))
        .px_2()
        .py(px(2.0))
        .bg(tint)
        .text_size(px(10.0))
        .font_weight(FontWeight::SEMIBOLD)
        .text_color(color)
        .child(SharedString::from(label.to_string()))
}
fn serif_title(text: impl Into<SharedString>) -> Div {
    div()
        .font_family("New York")
        .text_size(px(26.0))
        .font_weight(FontWeight::BOLD)
        .text_color(c(0x1B1D22))
        .child(text.into())
}

fn mono_text(text: impl Into<SharedString>) -> Div {
    div()
        .font_family("Menlo")
        .text_size(px(11.0))
        .text_color(muted_c())
        .child(text.into())
}

fn category_icon(category: &str) -> IconName {
    match category {
        "call" => IconName::Bell,
        "message" => IconName::User,
        "system" => IconName::Settings,
        _ => IconName::Globe,
    }
}

#[cfg(target_os = "macos")]
fn dirs_helper_file() -> Option<std::path::PathBuf> {
    let home = std::env::var("HOME").ok()?;
    let path = std::path::PathBuf::from(home).join(".sethu").join("helper");
    let content = std::fs::read_to_string(&path).ok()?;
    let trimmed = content.trim().to_string();
    if trimmed.is_empty() { None } else { Some(std::path::PathBuf::from(trimmed)) }
}

#[cfg(target_os = "macos")]
fn install_notification_helper() -> Result<std::path::PathBuf, String> {
    // Locate the helper: next to this binary in the app bundle, else the
    // repo layout used during development.
    let exe = std::env::current_exe().map_err(|e| e.to_string())?;
    let candidates = [
        exe.parent()
            .map(|d| d.join("../Resources/sethu-notification-helper"))
            .map(|p| p.canonicalize().unwrap_or(p)),
        Some(exe.parent().unwrap().join("sethu-notification-helper")),
        Some(std::path::PathBuf::from(
            "../../native/macos/sethu-notification-helper",
        )),
    ];
    let source = candidates
        .into_iter()
        .flatten()
        .find(|p| p.exists())
        .ok_or("helper binary not found — build it with: swiftc -O -o native/macos/sethu-notification-helper native/macos/SethuNotificationHelper.swift")?;

    let home = std::env::var("HOME").map_err(|e| e.to_string())?;
    let bin_dir = std::path::PathBuf::from(&home).join(".sethu").join("bin");
    std::fs::create_dir_all(&bin_dir).map_err(|e| e.to_string())?;
    let dest = bin_dir.join("sethu-notification-helper");
    std::fs::copy(&source, &dest).map_err(|e| format!("copying helper: {e}"))?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt as _;
        let _ = std::fs::set_permissions(&dest, std::fs::Permissions::from_mode(0o755));
    }
    let state_file = std::path::PathBuf::from(home).join(".sethu").join("helper");
    std::fs::write(&state_file, dest.display().to_string())
        .map_err(|e| format!("recording helper path: {e}"))?;
    Ok(dest)
}

fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

fn file_ext(name: &str) -> String {
    std::path::Path::new(name)
        .extension()
        .map(|e| e.to_string_lossy().to_uppercase())
        .filter(|e| !e.is_empty() && e.len() <= 5)
        .unwrap_or_else(|| "FILE".into())
}
fn format_bytes(v: f64) -> String {
    if v >= 1_073_741_824.0 {
        format!("{:.1} GiB", v / 1_073_741_824.0)
    } else if v >= 1_048_576.0 {
        format!("{:.1} MiB", v / 1_048_576.0)
    } else if v >= 1024.0 {
        format!("{:.0} KiB", v / 1024.0)
    } else {
        format!("{:.0} B", v)
    }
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
    Help,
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
    search: gpui::Entity<InputState>,
    toast: Option<(String, Instant)>,
    started: Instant,
    /// A native file panel is currently on screen; swallows duplicate
    /// invocations so the panel can never open twice.
    picker_open: bool,
    /// Guards the OTP auto-join so it fires once per completed code.
    otp_joining: bool,
    /// How many Recent-transfer entries to render (Show older grows it).
    history_shown: usize,
    /// Per-transfer throughput sampling: id -> (last progress, last sample, smoothed bytes/s)
    transfer_rates: std::collections::HashMap<String, (f64, Instant, f64)>,
}

impl AppView {
    fn new(window: &mut Window, cx: &mut Context<Self>) -> Self {
        let code = cx.new(|cx| OtpState::new(6, window, cx));
        let search = cx.new(|cx| InputState::new(window, cx).placeholder("Search devices…"));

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
            tab: Tab::Feed,
            code,
            search,
            toast: None,
            started: Instant::now(),
            picker_open: false,
            otp_joining: false,
            history_shown: 12,
            transfer_rates: std::collections::HashMap::new(),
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

    /// True when at least one device is synced: the paired phone (mobile
    /// files) or a connected, trusted desktop (send to all / send to).
    fn has_sync_target(&self) -> bool {
        let status = self.status();
        if status
            .get("mobile_paired")
            .and_then(Value::as_bool)
            .unwrap_or(false)
        {
            return true;
        }
        let trusted: HashSet<String> = status
            .get("trusted_peers")
            .and_then(Value::as_array)
            .map(|a| {
                a.iter()
                    .filter_map(Value::as_str)
                    .map(str::to_string)
                    .collect()
            })
            .unwrap_or_default();
        status
            .get("peers")
            .and_then(Value::as_array)
            .map(|peers| {
                peers.iter().any(|p| {
                    p.get("id")
                        .and_then(Value::as_str)
                        .map(|id| trusted.contains(id))
                        .unwrap_or(false)
                })
            })
            .unwrap_or(false)
    }

    fn send_path(&mut self, path: &std::path::Path) {
        let payload = json!({"cmd": "send", "path": path.display().to_string()});
        self.act(payload, "Transfer started");
    }

    fn choose_and_send(&mut self, peer: Option<String>, cx: &Context<Self>) {
        // One click opens exactly one native panel: the dialog is awaited
        // outside the click listener (its modal loop must not hold the view
        // borrow), duplicates are swallowed by the guard, and cancelling
        // simply does nothing — no follow-up folder panel.
        if self.picker_open {
            return;
        }
        self.picker_open = true;
        cx.spawn(async move |this, cx| {
            let picked = rfd::AsyncFileDialog::new().pick_file().await;
            let result = match picked {
                Some(handle) => {
                    let path = handle.path().to_path_buf();
                    let payload = match &peer {
                        Some(id) => {
                            json!({"cmd": "send_to", "path": path.display().to_string(), "peer": id})
                        }
                        None => json!({"cmd": "send", "path": path.display().to_string()}),
                    };
                    // Blocking socket I/O stays off the main thread.
                    Some(cx.background_executor().spawn(async move { call(payload) }).await)
                }
                None => None,
            };
            let _ = this.update(cx, |view, cx| {
                view.picker_open = false;
                match result {
                    Some(Ok(_)) => view.toast("Transfer started"),
                    Some(Err(e)) => view.toast(e),
                    None => {}
                }
                cx.notify();
            });
        })
        .detach();
    }

    fn copy_text(&mut self, text: &str, message: &str, cx: &Context<Self>) {
        cx.write_to_clipboard(ClipboardItem::new_string(text.to_string()));
        self.toast(message);
    }
}

impl Render for AppView {
    fn render(&mut self, _window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let toast = self
            .toast
            .as_ref()
            .filter(|(_, at)| at.elapsed() < Duration::from_secs(3))
            .map(|(msg, _)| msg.clone());

        // Pairing gate: nothing inside the app is reachable until this
        // device is paired with the user's phone. Test builds can bypass
        // the gate with SETHU_ALLOW_UNPAIRED=1.
        let paired = self
            .status()
            .get("mobile_paired")
            .and_then(Value::as_bool)
            .unwrap_or(false)
            || std::env::var("SETHU_ALLOW_UNPAIRED").ok().as_deref() == Some("1");

        let mut root = div()
            .relative()
            .size_full()
            .flex()
            .bg(bg())
            .text_color(rgb(0x1B1D22))
;

        if !paired {
            root = root.child(self.pairing_page(cx));
        } else {
            root = root.child(self.sidebar(cx));
            root = root.child(self.main_panel(cx));
        }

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
            .child(div().flex_1())
            .child(
                Button::new("unlink-device")
                    .label("Unlink device")
                    .icon(IconName::Delete)
                    .bg(error_tint())
                    .text_color(error())
                    .border_color(error())
                    .on_click(cx.listener(|this, _, _, cx| {
                        this.act(json!({"cmd": "unpair"}), "Device unlinked");
                        cx.notify();
                    })),
            )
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
            (Tab::Transfers, "File Transfers", IconName::Replace, transfer_count),
            (Tab::Machines, "Machines", IconName::Cpu, peer_count),
            (Tab::Feed, "Live Feed", IconName::Inbox, feed_count),
            (Tab::Network, "Network & Logs", IconName::Network, 0),
            (Tab::Settings, "Settings", IconName::Settings, 0),
            (Tab::Help, "Help", IconName::BookOpen, 0),
        ];

        let mut container = div().flex().flex_col().gap_1();
        for (tab, label, icon, count) in nav {
            let active = self.tab == tab;
            container = container.child(
                div()
                    .id(SharedString::from(format!("nav-{label}")))
                    .px_3()
                    .py_2()
                    .rounded(px(8.0))
                    .flex()
                    .items_center()
                    .gap_2()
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
                    .child(IconName::from(icon))
                    .child(SharedString::from(label))
                    .children((count > 0).then(|| {
                        div()
                            .flex_1()
                            .text_size(px(11.0))
                            .text_color(if active { accent() } else { muted_c() })
                            .child(SharedString::from(count.to_string()))
                    })),
            );
        }
        container
    }

    fn pairing_page(&mut self, cx: &mut Context<Self>) -> impl IntoElement {
        let code = self
            .status()
            .get("last_code")
            .and_then(Value::as_str)
            .unwrap_or("")
            .to_string();
        let created_at = self
            .status()
            .get("last_code_at")
            .and_then(Value::as_i64)
            .unwrap_or(0);
        // The signaling server drops pairing rooms after 60 seconds.
        let remaining = 60 - (now_ms() - created_at) / 1000;
        let live = code.len() == 6 && created_at > 0 && remaining > 0;

        let display = if live {
            format!("{} {}", &code[..3], &code[3..])
        } else {
            "— — —".to_string()
        };
        let validity = if live {
            format!("Expires in {remaining}s")
        } else if code.len() == 6 {
            "Code expired — tap New code".to_string()
        } else {
            "No code yet".to_string()
        };
        let connected = self
            .snapshot
            .as_ref()
            .and_then(|s| s.error.as_ref())
            .is_none();

        // Typing the 6th digit joins the room automatically — the Join
        // button stays for manual retry after a bad code.
        let otp_len = self.code.read(cx).value().chars().count();
        if otp_len == 6 && !self.otp_joining {
            self.otp_joining = true;
            let code = self.code.read(cx).value().to_string();
            let payload = json!({"cmd": "pair_join", "code": code});
            cx.spawn(async move |this, cx| {
                let result = cx
                    .background_executor()
                    .spawn(async move { call(payload) })
                    .await;
                let _ = this.update(cx, |view, cx| {
                    view.otp_joining = false;
                    match result {
                        Ok(_) => view.toast("Joined pairing room"),
                        Err(e) => view.toast(e),
                    }
                    cx.notify();
                });
            })
            .detach();
        } else if otp_len < 6 && self.otp_joining {
            self.otp_joining = false;
        }

        div()
            .size_full()
            .flex()
            .items_center()
            .justify_center()
            .bg(bg())
            .child(
                div()
                    .w(px(460.0))
                    .flex()
                    .flex_col()
                    .items_center()
                    .gap_4()
                    .child(
                        div()
                            .size(px(64.0))
                            .rounded(px(16.0))
                            .bg(accent())
                            .flex()
                            .items_center()
                            .justify_center()
                            .text_color(rgb(0xFFFFFF))
                            .text_size(px(32.0))
                            .font_weight(FontWeight::BOLD)
                            .child("S"),
                    )
                    .child(
                        div()
                            .font_family("New York")
                            .text_size(px(28.0))
                            .font_weight(FontWeight::BOLD)
                            .text_color(c(0x1B1D22))
                            .child("Pair your devices"),
                    )
                    .child(
                        div()
                            .text_size(px(13.0))
                            .text_color(secondary_c())
                            .text_align(TextAlign::Center)
                            .child("Sethu mirrors every call, message and app notification from your phone, and moves files between your devices. Everything stays on your local network."),
                    )
                    .child(
                        // Create a code on this device
                        card()
                            .w_full()
                            .gap_2()
                            .child(
                                div()
                                    .text_size(px(11.0))
                                    .font_weight(FontWeight::SEMIBOLD)
                                    .text_color(muted_c())
                                    .child("THIS DEVICE CREATES THE CODE"),
                            )
                            .child(
                                div()
                                    .flex()
                                    .items_center()
                                    .justify_between()
                                    .child(
                                        div()
                                            .text_size(px(34.0))
                                            .font_family("Menlo")
                                            .font_weight(FontWeight::SEMIBOLD)
                                            .text_color(if live { accent() } else { muted_c() })
                                            .child(SharedString::from(display)),
                                    )
                                    .child(
                                        Button::new("pair-new")
                                            .small()
                                            .label("New code")
                                            .icon(IconName::RotateCw)
                                            .on_click(cx.listener(|this, _, _, cx| {
                                                this.act(
                                                    json!({"cmd": "pair_create"}),
                                                    "Pairing code created",
                                                );
                                                cx.notify();
                                            })),
                                    ),
                            )
                            .child(
                                div()
                                    .text_size(px(11.0))
                                    .text_color(if live { success() } else { muted_c() })
                                    .child(SharedString::from(validity)),
                            )
                            .child(
                                div()
                                    .text_size(px(11.0))
                                    .text_color(muted_c())
                                    .child("Open the phone app and enter this code"),
                            ),
                    )
                    .child(
                        // Enter a code from the other device
                        card()
                            .w_full()
                            .gap_2()
                            .child(
                                div()
                                    .text_size(px(11.0))
                                    .font_weight(FontWeight::SEMIBOLD)
                                    .text_color(muted_c())
                                    .child("PAIR WITH A CODE FROM THE OTHER DEVICE"),
                            )
                            .child(OtpInput::new(&self.code).groups(2))
                            .child(
                                Button::new("pair-join")
                                    .label("Join pairing room")
                                    .icon(IconName::ArrowRight)
                                    .disabled(self.code.read(cx).value().chars().count() != 6)
                                    .on_click(cx.listener(|this, _, _, cx| {
                                        let code = this.code.read(cx).value().to_string();
                                        this.act(
                                            json!({"cmd": "pair_join", "code": code}),
                                            "Joining room…",
                                        );
                                        cx.notify();
                                    })),
                            ),
                    )
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap_2()
                            .child(
                                div()
                                    .text_size(px(11.0))
                                    .text_color(if connected { success() } else { error() })
                                    .child("●"),
                            )
                            .child(
                                div()
                                    .text_size(px(11.0))
                                    .text_color(muted_c())
                                    .child(if connected {
                                        "Connected to the local daemon"
                                    } else {
                                        "Connecting to the daemon…"
                                    }),
                            ),
                    ),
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
            Tab::Help => ("Help", "How the app works on every platform"),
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
                div().flex().items_center().gap_2().child(serif_title(title))
                .child(
                    div()
                        .text_size(px(12.0))
                        .text_color(muted_c())
                        .child(subtitle),
                )
                .child(div().flex_1())
                .child(
                    Button::new("send-files-header")
                        .small()
                        .label("Send files")
                    .icon(IconName::ArrowRight)
                                            .disabled(!self.has_sync_target())
                                            .on_click(cx.listener(|this, _, _, cx| {
                            this.choose_and_send(None, cx);
                        })),
                )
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
            Tab::Transfers => self.transfers_view(cx).into_any_element(),
            Tab::Machines => self.machines_view(cx).into_any_element(),
            Tab::Feed => self.feed_view(cx).into_any_element(),
            Tab::Network => self.network_view().into_any_element(),
            Tab::Settings => self.settings_view(cx).into_any_element(),
            Tab::Help => self.help_view(cx).into_any_element(),
        }
    }

    // -----------------------------------------------------------------------
    // Transfers view
    // -----------------------------------------------------------------------
    fn transfers_view(&mut self, cx: &mut Context<Self>) -> impl IntoElement {
        let status = self.status();
        let peers = status
            .get("peers")
            .and_then(Value::as_array)
            .cloned()
            .unwrap_or_default();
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
        let synced = self.has_sync_target();

        if !synced {
            // No synced device: uploading is not offered at all.
            view = view.child(
                div()
                    .rounded(px(14.0))
                    .border_1()
                    .border_color(border_c())
                    .bg(surface())
                    .p_5()
                    .flex()
                    .flex_col()
                    .items_center()
                    .gap_2()
                    .child(
                        Icon::new(IconName::Frame)
                            .with_size(px(28.0))
                            .text_color(muted_c()),
                    )
                    .child(
                        div()
                            .text_size(px(15.0))
                            .font_weight(FontWeight::SEMIBOLD)
                            .text_color(c(0x1B1D22))
                            .child("Sync a device to send files"),
                    )
                    .child(
                        div()
                            .text_size(px(12.0))
                            .text_color(secondary_c())
                            .text_align(TextAlign::Center)
                            .child("Pair your phone or mark a desktop as yours in Machines first — files never leave this device until a sync target exists."),
                    )
                    .child(
                        Button::new("go-sync")
                            .small()
                            .label("Go to Machines")
                            .icon(IconName::Cpu)
                            .on_click(cx.listener(|this, _, _, cx| {
                                this.tab = Tab::Machines;
                                cx.notify();
                            })),
                    ),
            );
        } else {
            let drop_view = cx.entity();

            view = view.child(
            div()
                .id("drop-zone")
                .rounded(px(14.0))
                .border_1()
                .border_color(accent())
                .bg(surface())
                .p_4()
                .flex()
                .flex_col()
                .items_center()
                .gap_2()
                .cursor_pointer()
                .hover(|this| this.bg(c(0xF4F8FF)))
                .drag_over::<ExternalPaths>(|this, _, _, _| {
                    this.bg(c(0xDCE7FF)).border_color(accent())
                })
                .on_click(cx.listener(|this, _, _, cx| {
                    this.choose_and_send(None, cx);
                }))
                .on_drop::<ExternalPaths>(move |paths, _window, cx| {
                    drop_view.update(cx, |view, cx| {
                        for path in &paths.0 {
                            view.send_path(path);
                        }
                        cx.notify();
                    });
                })
                .child(
                    Icon::new(IconName::FileText)
                        .with_size(px(28.0))
                        .text_color(accent()),
                )
                .child(
                    div()
                        .text_size(px(15.0))
                        .font_weight(FontWeight::SEMIBOLD)
                        .text_color(c(0x1B1D22))
                        .child("Click to choose files to send — or drag them here"),
                )
                .child(
                    div()
                        .text_size(px(12.0))
                        .text_color(muted_c())
                        .child("Transfers stay local, peer-to-peer — nothing touches a cloud"),
                ),
            );
        }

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

        // Throughput sampling: (progress delta * size) / dt, smoothed EMA.
        let now = Instant::now();
        let mut rates: std::collections::HashMap<String, f64> = std::collections::HashMap::new();
        for transfer in transfers.iter() {
            let tid = transfer.get("id").and_then(Value::as_str).unwrap_or("");
            let progress = transfer
                .get("progress")
                .and_then(Value::as_f64)
                .unwrap_or(0.0)
                .clamp(0.0, 1.0);
            let size = transfer.get("size").and_then(Value::as_u64).unwrap_or(0) as f64;
            let sample = self
                .transfer_rates
                .entry(tid.to_string())
                .or_insert((progress, now, 0.0));
            let (prev_progress, prev_time, prev_rate) = *sample;
            let dt = now.duration_since(prev_time).as_secs_f64();
            let rate = if dt > 0.25 {
                let instant = ((progress - prev_progress).max(0.0) * size) / dt;
                if prev_rate == 0.0 { instant } else { prev_rate * 0.7 + instant * 0.3 }
            } else {
                prev_rate
            };
            *sample = (progress, now, rate);
            rates.insert(tid.to_string(), rate);
        }
        // Drop samples for finished transfers.
        let live_ids: std::collections::HashSet<String> = transfers
            .iter()
            .filter_map(|t| t.get("id").and_then(Value::as_str).map(str::to_string))
            .collect();
        self.transfer_rates
            .retain(|id, _| live_ids.contains(id));

        for transfer in transfers {
            let id = transfer
                .get("id")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_string();
            let rid = id.clone();
            let pid = id.clone();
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
            let peer_id = transfer.get("peer").and_then(Value::as_str).unwrap_or("");
            let relayed = transfer.get("relayed").and_then(Value::as_bool) == Some(true);
            let peer_name = peers
                .iter()
                .find(|p| p.get("id").and_then(Value::as_str) == Some(peer_id))
                .and_then(|p| p.get("name"))
                .and_then(Value::as_str)
                .map(str::to_string)
                .unwrap_or_else(|| elide(peer_id, 10));
            let action = if direction == "outgoing" {
                "Sending to"
            } else {
                "Receiving from"
            };

            view = view.child(
                card()
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap_2()
                            .child(pill(&file_ext(&name), accent(), accent_tint()))
                            .child(
                                div()
                                    .text_size(px(13.5))
                                    .font_weight(FontWeight::SEMIBOLD)
                                    .text_color(c(0x1B1D22))
                                    .child(SharedString::from(name)),
                            )
                            .child(div().flex_1())
                            .child(pill(
                                if relayed { "Relayed" } else { "Direct" },
                                if relayed { warning() } else { success() },
                                if relayed { warning_tint() } else { success_tint() },
                            ))
                            .child(
                                Button::new(SharedString::from(format!("resume-x-{rid}")))
                                    .small()
                                    .label("Resume")
                    .icon(IconName::Play)
                                                        .on_click(cx.listener(move |this, _, _, cx| {
                                        this.act(
                                            json!({"cmd": "resume_transfer", "id": rid}),
                                            "Transfer resumed",
                                        );
                                        cx.notify();
                                    })),
                            )
                            .child(
                                Button::new(SharedString::from(format!("pause-x-{pid}")))
                                    .small()
                                    .label("Pause")
                    .icon(IconName::Pause)
                                                        .on_click(cx.listener(move |this, _, _, cx| {
                                        this.act(
                                            json!({"cmd": "cancel_transfer", "id": pid}),
                                            "Transfer paused",
                                        );
                                        cx.notify();
                                    })),
                            ),
                    )
                    .child(
                        div()
                            .text_size(px(11.0))
                            .text_color(c(0x5B5F68))
                            .child(SharedString::from(format!(
                                "{action} {peer_name} · {} / {}",
                                format_bytes(size as f64 * progress.clamp(0.0, 1.0) as f64),
                                format_bytes(size as f64)
                            ))),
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
                            .child(SharedString::from({
                                let rate = rates.get(&id).copied().unwrap_or(0.0);
                                let remaining = (size as f64 * (1.0 - progress.clamp(0.0, 1.0) as f64))
                                    .max(0.0);
                                if rate > 1024.0 && remaining > 0.0 {
                                    let secs = (remaining / rate) as u64;
                                    let left = if secs < 90 {
                                        format!("{}s left", secs)
                                    } else {
                                        format!("{}m {}s left", secs / 60, secs % 60)
                                    };
                                    format!("{:.1} MiB/s · {}", rate / 1_048_576.0, left)
                                } else {
                                    format!("{:.0}%", progress * 100.0)
                                }
                            })),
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

        let recent: Vec<Value> = history
            .iter()
            .rev()
            .take(self.history_shown)
            .cloned()
            .collect();
        let hidden = history.len().saturating_sub(self.history_shown);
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
            let ts = entry.get("ts_ms").and_then(Value::as_i64).unwrap_or(0);
            let id = entry
                .get("id")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_string();
            let rid = id.clone();
            let fid = id.clone();
            let fname = name.clone();
            let (tint, text) = match status_text.as_str() {
                "Delivered" => (success_tint(), success()),
                "Failed" => (error_tint(), error()),
                _ => (warning_tint(), warning()),
            };
            view = view.child(
                card()
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap_2()
                            .child(pill(&file_ext(&name), accent(), accent_tint()))
                            .child(
                                div()
                                    .text_size(px(12.5))
                                    .font_weight(FontWeight::SEMIBOLD)
                                    .text_color(c(0x1B1D22))
                                    .child(SharedString::from(name)),
                            )
                            .child(div().flex_1())
                            .child(
                                div()
                                    .text_size(px(10.5))
                                    .text_color(muted_c())
                                    .child(SharedString::from(relative_time(ts))),
                            )
                            .child(pill(&status_text, text, tint)),
                    )
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap_2()
                            .child(
                                div()
                                    .text_size(px(10.5))
                                    .text_color(muted_c())
                                    .child(SharedString::from(format_bytes(size as f64))),
                            )
                            .child(div().flex_1()),
                    )
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap_2()
                            .child(
                                Button::new(SharedString::from(format!("retry-x-{rid}")))
                                    .small()
                                    .label("Retry")
                    .icon(IconName::RotateCw)
                                                        .disabled(status_text != "Failed")
                                    .on_click(cx.listener(move |this, _, _, cx| {
                                        this.act(
                                            json!({"cmd": "resume_transfer", "id": rid}),
                                            "Retrying transfer",
                                        );
                                        cx.notify();
                                    })),
                            )
                            .child(
                                Button::new(SharedString::from(format!("finder-x-{fid}")))
                                    .small()
                                    .label("Show in Finder")
                    .icon(IconName::Folder)
                                                        .disabled(status_text != "Delivered")
                                    .on_click(cx.listener(move |this, _, _, _| {
                                        let inbox_path = this
                                            .snapshot
                                            .as_ref()
                                            .map(|s| s.inbox.clone())
                                            .unwrap_or_default()
                                            .iter()
                                            .find(|f| {
                                                f.get("name").and_then(Value::as_str)
                                                    == Some(fname.as_str())
                                            })
                                            .and_then(|f| {
                                                f.get("path").and_then(Value::as_str)
                                            })
                                            .map(str::to_string);
                                        match inbox_path {
                                            Some(p) => {
                                                #[cfg(target_os = "macos")]
                                                {
                                                    let _ = std::process::Command::new("open")
                                                        .arg("-R")
                                                        .arg(&p)
                                                        .spawn();
                                                }
                                                #[cfg(not(target_os = "macos"))]
                                                {
                                                    let _ = p;
                                                    this.toast("File is in the local inbox folder");
                                                }
                                            }
                                            None => {
                                                this.toast("File is on the paired device");
                                            }
                                        }
                                    })),
                            ),
                    ),
            );
        }

        if hidden > 0 {
            view = view.child(
                div().flex().justify_center().child(
                    Button::new("show-older")
                        .small()
                        .label(SharedString::from(format!(
                            "Show {} older transfers",
                            hidden.min(24)
                        )))
                        .on_click(cx.listener(|this, _, _, cx| {
                            this.history_shown += 24;
                            cx.notify();
                        })),
                ),
            );
        }

        view
    }

    // -----------------------------------------------------------------------
    // Help view
    // -----------------------------------------------------------------------
    fn help_view(&mut self, _cx: &mut Context<Self>) -> impl IntoElement {
        fn platform_card(name: &str, icon: IconName, lines: Vec<&str>) -> Div {
            let mut box_ = card()
                .gap_2()
                .child(
                    div()
                        .flex()
                        .items_center()
                        .gap_2()
                        .child(
                            Icon::new(icon)
                                .with_size(gpui_component::Size::Large)
                                .text_color(accent()),
                        )
                        .child(
                            div()
                                .text_size(px(14.0))
                                .font_weight(FontWeight::SEMIBOLD)
                                .text_color(c(0x1B1D22))
                                .child(SharedString::from(name)),
                        ),
                );
            for line in lines {
                box_ = box_.child(
                    div()
                        .text_size(px(12.0))
                        .text_color(c(0x5B5F68))
                        .child(SharedString::from(line)),
                );
            }
            box_
        }

        let mut view = div().flex().flex_col().gap_3().max_w(px(640.0));

        view = view.child(platform_card(
            "Desktop — macOS / Windows / Linux (this app)",
            IconName::Cpu,
            vec![
                "Launch the app: the pairing page opens first. Nothing is reachable until your devices are paired.",
                "Create a code here (New code) and enter it in the phone app within 60 seconds — or type a code from the other device and press Join pairing room.",
                "Inside, Live Feed mirrors every notification your phone sends: calls, messages, apps, system — no category filtering.",
                "File Transfers: click the drop zone or Send files to pick a file; it moves straight over the local network (QUIC, relay fallback), resumable and CRC-checked.",
                "Machines lists paired desktops — mark a device as yours to sync with it, or forget it to wipe its data.",
                "Unlink device (red, sidebar) removes the pairing and every mirrored file and notification from both sides.",
            ],
        ));

        view = view.child(platform_card(
            "Android phone",
            IconName::Globe,
            vec![
                "Install Sethu-0.1.x-android.apk, then open the app.",
                "Grant notification access when Android asks — that is what lets Sethu mirror your notifications.",
                "Set the desktop IP shown in the desktop app (Settings → Local IP), then pair with the code from the desktop's pairing page.",
                "Every notification that lands on the phone (calls, SMS, WhatsApp, anything) is mirrored to the desktop's Live Feed.",
                "Send files from the phone's send screen; files the desktop sends appear in the phone's inbox and can be opened or shared from there.",
            ],
        ));

        view = view.child(platform_card(
            "iPhone",
            IconName::Bell,
            vec![
                "The iOS build ships as an unsigned archive: sign it with your own Apple ID (Xcode, AltStore or similar) to install it.",
                "Pair with the desktop using the same 6-digit code flow.",
                "File transfer works: send files from the phone to the desktop and download the desktop's shared files.",
                "Limitation: iOS does not allow reading other apps' notifications, so the Live Feed mirroring is Android-only. Desktop-to-desktop mirroring works everywhere.",
            ],
        ));

        view = view.child(platform_card(
            "Desktop to desktop",
            IconName::Network,
            vec![
                "Run the app on both machines on the same network.",
                "Create a code on one, join with it from the other (Pair with a code from the other device).",
                "Each machine then appears under Machines — trust it once, and notifications mirror both ways between trusted desktops.",
            ],
        ));

        view = view.child(platform_card(
            "Privacy model",
            IconName::EyeOff,
            vec![
                "Every device pairs with a 6-digit code that expires in 60 seconds; pairing issues a long-lived token stored per device.",
                "Untrusted devices cannot send or receive anything, and cannot see your data.",
                "Notifications are session-scoped: mirrored content is wiped at every daemon restart, and unlinking purges everything on both sides.",
                "All traffic is TLS 1.3 over your local network (direct QUIC, relay only as fallback). Nothing touches a cloud.",
            ],
        ));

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
                    .icon(IconName::Close)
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
                    .icon(IconName::Bell)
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

        // macOS notification helper installer: mirror banners even without a
        // phone, by reading Notification Center via the accessibility bridge.
        #[cfg(target_os = "macos")]
        {
            let helper_configured = std::env::var("SETHU_NOTIFICATION_HELPER")
                .ok()
                .filter(|p| !p.trim().is_empty())
                .is_some()
                || dirs_helper_file().is_some();
            let helper_status = if helper_configured {
                "Enabled — restart the daemon to pick up changes"
            } else {
                "Not installed"
            };
            view = view.child(
                card()
                    .gap_2()
                    .child(
                        div()
                            .text_size(px(11.0))
                            .font_weight(FontWeight::SEMIBOLD)
                            .text_color(muted_c())
                            .child("NOTIFICATION HELPER (MACOS)"),
                    )
                    .child(
                        div()
                            .text_size(px(11.0))
                            .text_color(if helper_configured { success() } else { warning() })
                            .child(SharedString::from(helper_status)),
                    )
                    .child(
                        div()
                            .text_size(px(12.0))
                            .text_color(c(0x5B5F68))
                            .child("Mirrors your Mac's own banners into the feed (no phone needed). After installing, allow the helper under System Settings → Privacy & Security → Accessibility, then restart the daemon."),
                    )
                    .child(
                        div().flex().items_center().gap_2().child(
                            Button::new("helper-install")
                                .small()
                                .label(if helper_configured { "Reinstall" } else { "Install helper" })
                                .icon(IconName::Folder)
                                .on_click(cx.listener(|this, _, _, cx| {
                                    match install_notification_helper() {
                                        Ok(path) => {
                                            this.toast(SharedString::from(format!(
                                                "Helper installed — grant Accessibility, then restart the daemon: {}",
                                                path.display()
                                            )));
                                        }
                                        Err(e) => this.toast(SharedString::from(e)),
                                    }
                                    cx.notify();
                                })),
                        ),
                    )
                    .child(
                        div().flex().items_center().gap_2().child(
                            Button::new("helper-open-a11y")
                                .small()
                                .label("Open Accessibility settings")
                                .on_click(cx.listener(|this, _, _, _| {
                                    let _ = std::process::Command::new("open")
                                        .arg("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
                                        .spawn();
                                    this.toast("System Settings opened");
                                })),
                        ),
                    ),
            );
        }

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
    fn machines_view(&mut self, cx: &mut Context<Self>) -> impl IntoElement {
        let status = self.status();
        let trusted: Vec<String> = status
            .get("trusted_peers")
            .and_then(Value::as_array)
            .map(|a| {
                a.iter()
                    .filter_map(Value::as_str)
                    .map(str::to_string)
                    .collect()
            })
            .unwrap_or_default();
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

        let filter = self.search.read(cx).value().to_lowercase();
        if !filter.is_empty() {
            devices.retain(|d| {
                d.get("name")
                    .and_then(Value::as_str)
                    .unwrap_or("")
                    .to_lowercase()
                    .contains(&filter)
            });
        }

        let mut view = div().flex().flex_col().gap_3();
        view = view.child(
            div()
                .flex()
                .items_center()
                .gap_3()
                .child(
                    div()
                        .text_size(px(12.0))
                        .font_weight(FontWeight::SEMIBOLD)
                        .text_color(muted_c())
                        .child("DEVICES"),
                )
                .child(
                    div().flex_1().max_w(px(280.0)).child(
                        Input::new(&self.search)
                            .small()
                            .prefix(Icon::new(IconName::Search)),
                    ),
                ),
        );

        if devices.is_empty() {
            view = view.child(card().child(
                div()
                    .text_size(px(12.5))
                    .text_color(muted_c())
                    .child("No devices match"),
            ));
        }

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
            let os = device
                .get("os")
                .and_then(Value::as_str)
                .unwrap_or("—")
                .to_string();
            let is_local = device.get("local").and_then(Value::as_bool) == Some(true);
            let is_trusted = is_local || trusted.contains(&device_id);
            let id_copy = device_id.clone();
            let id_send = device_id.clone();
            let id_trust = device_id.clone();
            let id_untrust = device_id.clone();
            let id_forget = device_id.clone();
            let relayed = device.get("relayed").and_then(Value::as_bool) == Some(true);
            let rtt = device.get("rtt_ms").and_then(Value::as_u64).unwrap_or(0);
            let address = device
                .get("addrs")
                .and_then(Value::as_array)
                .and_then(|a| a.first())
                .and_then(Value::as_str)
                .unwrap_or("—")
                .to_string();

            let mut device_card = card()
                .child(
                    div()
                        .flex()
                        .items_center()
                        .gap_2()
                        .child(
                            Icon::new(IconName::Cpu)
                                .with_size(gpui_component::Size::Large)
                                .text_color(accent()),
                        )
                        .child(
                            div()
                                .text_size(px(14.0))
                                .font_weight(FontWeight::SEMIBOLD)
                                .text_color(c(0x1B1D22))
                                .child(SharedString::from(elide(&name, 26))),
                        )
                        .child(div().flex_1())
                        .child(pill("Online", success(), success_tint()))
                        .child(pill(
                            if is_local || is_trusted {
                                "YOUR DEVICE"
                            } else {
                                "OTHER PERSON"
                            },
                            if is_local || is_trusted {
                                accent()
                            } else {
                                warning()
                            },
                            if is_local || is_trusted {
                                accent_tint()
                            } else {
                                warning_tint()
                            },
                        )),
                )
                .child(
                    div()
                        .flex()
                        .items_center()
                        .gap_2()
                        .child(mono_text(SharedString::from(device_id.clone())))
                        .child(div().flex_1())
                        .child(
                            Button::new(SharedString::from(format!("copy-id-{id_copy}")))
                                .xsmall()
                                .label("Copy ID")
                    .icon(IconName::Copy)
                                                    .on_click(cx.listener(move |this, _, _, cx| {
                                    this.copy_text(&id_copy.clone(), "Device ID copied", cx);
                                    cx.notify();
                                })),
                        ),
                );

            fn kv(label: &str, value: String) -> Div {
                div()
                    .flex()
                    .items_center()
                    .justify_between()
                    .py(px(1.0))
                    .child(
                        div()
                            .text_size(px(12.0))
                            .text_color(muted_c())
                            .child(SharedString::from(label)),
                    )
                    .child(
                        div()
                            .text_size(px(12.0))
                            .font_weight(FontWeight::SEMIBOLD)
                            .text_color(c(0x1B1D22))
                            .child(SharedString::from(value)),
                    )
            }
            device_card = device_card
                .child(kv("OS", os))
                .child(kv("Address", address))
                .child(kv(
                    "Transport",
                    if relayed { "UDP Relay" } else { "Direct QUIC" }.into(),
                ))
                .child(kv("RTT", format!("{rtt} ms")));

            let mut actions = div().flex().items_center().flex_wrap().gap_2();
            if !is_local && is_trusted {
                actions = actions.child(
                    Button::new(SharedString::from(format!("send-file-{id_send}")))
                        .small()
                        .label("Send file")
                        .on_click(cx.listener(move |this, _, _, cx| {
                            this.choose_and_send(Some(id_send.clone()), cx);
                        })),
                );
            }
            if !is_local {
                if !is_trusted {
                    actions = actions.child(
                        Button::new(SharedString::from(format!("trust-b-{id_trust}")))
                            .small()
                            .label("Trust as my device")
                    .icon(IconName::Check)
                                                .on_click(cx.listener(move |this, _, _, cx| {
                                this.act(
                                    json!({"cmd": "set_trusted", "id": id_trust, "trusted": true}),
                                    "Device marked as yours",
                                );
                                cx.notify();
                            })),
                    );
                } else {
                    actions = actions.child(
                        Button::new(SharedString::from(format!("untrust-b-{id_untrust}")))
                            .small()
                            .label("Untrust")
                    .icon(IconName::EyeOff)
                                                .on_click(cx.listener(move |this, _, _, cx| {
                                this.act(
                                    json!({
                                        "cmd": "set_trusted", "id": id_untrust, "trusted": false
                                    }),
                                    "Device untrusted — its data is hidden",
                                );
                                cx.notify();
                            })),
                    );
                }
                actions = actions.child(
                    Button::new(SharedString::from(format!("forget-b-{id_forget}")))
                        .small()
                        .label("Forget")
                    .icon(IconName::Delete)
                                            .on_click(cx.listener(move |this, _, _, cx| {
                            this.act(
                                json!({"cmd": "forget_peer", "id": id_forget}),
                                "Peer and its data removed",
                            );
                            cx.notify();
                        })),
                );
            }

            device_card = device_card.child(actions);
            if !is_local && !is_trusted {
                device_card = device_card.child(
                    div()
                        .text_size(px(11.0))
                        .text_color(muted_c())
                        .child("Only devices you mark as yours can sync notifications or files."),
                );
            }

            view = view.child(device_card);
        }

        view
    }

    // -----------------------------------------------------------------------
    // Feed view
    // -----------------------------------------------------------------------
    fn feed_view(&mut self, cx: &mut Context<Self>) -> impl IntoElement {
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
                        .text_size(px(12.0))
                        .font_weight(FontWeight::SEMIBOLD)
                        .text_color(muted_c())
                        .child("INCOMING NOTIFICATIONS"),
                )
                .child(div().flex_1())
                .child(
                    div()
                        .text_size(px(11.0))
                        .text_color(c(0xD8453A))
                        .child("● LIVE"),
                ),
        );

        // Session / isolation card
        let profile = status
            .get("profile")
            .and_then(Value::as_str)
            .unwrap_or("default");
        let state_root = status
            .get("state_root")
            .and_then(Value::as_str)
            .unwrap_or("—");
        let scope = status
            .get("owner_scope")
            .and_then(Value::as_str)
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| {
                status
                    .get("device_id")
                    .and_then(Value::as_str)
                    .unwrap_or("—")
            })
            .to_string();
        let trusted_count = trusted.len();
        view = view.child(
            card()
                .child(
                    div()
                        .flex()
                        .items_center()
                        .gap_2()
                        .child(
                            Icon::new(IconName::CircleUser)
                                .with_size(gpui_component::Size::Large)
                                .text_color(accent()),
                        )
                        .child(
                            div()
                                .text_size(px(13.5))
                                .font_weight(FontWeight::SEMIBOLD)
                                .text_color(c(0x1B1D22))
                                .child("Session"),
                        )
                        .child(div().flex_1())
                        .child(pill("ISOLATED", success(), success_tint())),
                )
                .child(
                    div()
                        .flex()
                        .items_center()
                        .justify_between()
                        .py(px(1.0))
                        .child(
                            div()
                                .text_size(px(12.0))
                                .text_color(muted_c())
                                .child("Profile"),
                        )
                        .child(
                            div()
                                .text_size(px(12.0))
                                .font_weight(FontWeight::SEMIBOLD)
                                .text_color(c(0x1B1D22))
                                .child(SharedString::from(profile)),
                        ),
                )
                .child(
                    div()
                        .flex()
                        .items_center()
                        .justify_between()
                        .py(px(1.0))
                        .child(
                            div()
                                .text_size(px(12.0))
                                .text_color(muted_c())
                                .child("Trusted devices"),
                        )
                        .child(
                            div()
                                .text_size(px(12.0))
                                .font_weight(FontWeight::SEMIBOLD)
                                .text_color(c(0x1B1D22))
                                .child(SharedString::from(trusted_count.to_string())),
                        ),
                )
                .child(
                    div()
                        .flex()
                        .items_center()
                        .justify_between()
                        .py(px(1.0))
                        .child(
                            div()
                                .text_size(px(12.0))
                                .text_color(muted_c())
                                .child("State"),
                        )
                        .child(
                            div()
                                .text_size(px(11.0))
                                .font_weight(FontWeight::SEMIBOLD)
                                .text_color(c(0x1B1D22))
                                .child(SharedString::from(elide(state_root, 34))),
                        ),
                )
                .child(
                    div()
                        .flex()
                        .items_center()
                        .justify_between()
                        .py(px(1.0))
                        .child(
                            div()
                                .text_size(px(12.0))
                                .text_color(muted_c())
                                .child("Owner scope / device ID"),
                        )
                        .child(
                            div().flex().items_center().gap_2().child(
                                Button::new("copy-scope")
                                    .xsmall()
                                    .label("Copy")
                                    .on_click(cx.listener(move |this, _, _, cx| {
                                        this.copy_text(&scope.clone(), "Device ID copied", cx);
                                        cx.notify();
                                    })),
                            ),
                        ),
                )
                .child(
                    div()
                        .text_size(px(11.0))
                        .text_color(muted_c())
                        .child("This session has its own identity, certificate, trusted devices, notifications and inbox. Other sessions cannot see it."),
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
                            .child(Icon::new(category_icon(category)).text_color(color))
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
                .flex()
                .gap_3()
                .child(stat_tile("Latency", &format!("{avg_rtt} ms")))
                .child(stat_tile("Peers Reachable", &peers.len().to_string()))
                .child(stat_tile(
                    "Trusted",
                    &trusted_count_label(&status),
                )),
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

fn trusted_count_label(status: &Value) -> String {
    status
        .get("trusted_peers")
        .and_then(Value::as_array)
        .map(|a| a.len().to_string())
        .unwrap_or_else(|| "0".into())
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
    application().with_assets(AllAssets).run(|cx: &mut App| {
        // Must run after the platform installs its NSApplication subclass.
        dock_icon::apply_dock_icon();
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
