//! Sethu desktop UI — light native-macOS control surface.
//!
//! Everything shown here comes from the local daemon's control socket. The UI
//! holds no business logic: pairing, transfers, devices and logs are read from
//! the daemon, and actions are sent back as control requests.

use eframe::egui::{
    self, Align, Align2, Color32, CornerRadius, FontFamily, FontId, Layout, Rect, RichText,
    Sense, Shadow, Stroke, StrokeKind, Vec2,
};
use serde_json::{json, Value};
use std::{
    collections::{HashMap, HashSet},
    io::{BufRead, BufReader, Write},
    net::{SocketAddr, TcpStream},
    sync::mpsc::{self, Receiver},
    thread,
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};

// ---------------------------------------------------------------------------
// Design system
// ---------------------------------------------------------------------------
const BG: Color32 = Color32::from_rgb(251, 250, 246);
const SIDEBAR: Color32 = Color32::from_rgb(244, 241, 234);
const CARD: Color32 = Color32::from_rgb(255, 255, 255);
const BORDER: Color32 = Color32::from_rgb(228, 224, 214);
const SUBTLE: Color32 = Color32::from_rgb(238, 235, 227);
const TEXT: Color32 = Color32::from_rgb(27, 29, 34);
const SECONDARY: Color32 = Color32::from_rgb(91, 95, 104);
const MUTED: Color32 = Color32::from_rgb(154, 158, 166);
const ACCENT: Color32 = Color32::from_rgb(47, 91, 255);
const ACCENT_TINT: Color32 = Color32::from_rgb(232, 237, 255);
const SUCCESS: Color32 = Color32::from_rgb(23, 162, 107);
const SUCCESS_TINT: Color32 = Color32::from_rgb(227, 245, 236);
const WARNING: Color32 = Color32::from_rgb(217, 138, 20);
const WARNING_TINT: Color32 = Color32::from_rgb(251, 240, 220);
const ERROR: Color32 = Color32::from_rgb(216, 69, 58);
const ERROR_TINT: Color32 = Color32::from_rgb(251, 230, 227);

fn serif_family() -> FontFamily { FontFamily::Name(std::sync::Arc::from("sethu-serif")) }
const MONO: FontFamily = FontFamily::Monospace;

fn serif(size: f32, color: Color32) -> FontId {
    let _ = color;
    FontId::new(size, serif_family())
}
fn sans(size: f32) -> FontId {
    FontId::new(size, FontFamily::Proportional)
}
fn mono_id(size: f32) -> FontId {
    FontId::new(size, MONO)
}

fn control_addr() -> SocketAddr {
    let port = std::env::var("SETHU_CONTROL_PORT")
        .ok()
        .and_then(|s| s.parse::<u16>().ok())
        .unwrap_or(9700);
    format!("127.0.0.1:{port}").parse().unwrap()
}

fn call(payload: Value) -> Result<Value, String> {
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

fn install_fonts(ctx: &egui::Context) {
    // Prefer the native macOS faces; fall back gracefully on other platforms.
    let faces = [
        (
            "sethu-serif",
            "/System/Library/Fonts/NewYork.ttf",
            FontFamily::Name("sethu-serif".into()),
        ),
        (
            "sethu-rounded",
            "/System/Library/Fonts/SFNSRounded.ttf",
            FontFamily::Proportional,
        ),
        (
            "sethu-mono",
            "/System/Library/Fonts/SFNSMono.ttf",
            FontFamily::Monospace,
        ),
    ];
    for (name, path, family) in faces {
        if let Ok(bytes) = std::fs::read(path) {
            ctx.add_font(egui::FontInsert {
                name: name.to_string(),
                data: egui::FontData::from_owned(bytes),
                families: vec![egui::InsertFontFamily {
                    family,
                    priority: egui::FontPriority::Highest,
                }],
            });
        }
    }
    ctx.add_font_provider(std::sync::Arc::new(
        egui_system_font_provider::SystemFontProvider::new(),
    ));
}

// ---------------------------------------------------------------------------
// Small visual primitives
// ---------------------------------------------------------------------------

#[allow(dead_code)]
#[derive(Clone, Copy)]
enum Icon {
    Laptop,
    Machines,
    Feed,
    Transfers,
    Network,
    Settings,
    Plus,
    Copy,
    Search,
    Send,
    Pause,
    Close,
    Retry,
    Folder,
    Shield,
    Check,
    Clock,
    Bolt,
    Users,
    Upload,
    Download,
    Eye,
    Control,
}

fn draw_icon(ui: &mut egui::Ui, icon: Icon, color: Color32) {
    let (rect, _) = ui.allocate_exact_size(Vec2::splat(18.0), Sense::hover());
    let painter = ui.painter();
    let stroke = Stroke::new(1.8, color);
    let c = rect.center();
    let fill = Color32::TRANSPARENT;
    match icon {
        Icon::Laptop => {
            let r = Rect::from_center_size(c + Vec2::new(0.0, -2.0), Vec2::new(14.0, 9.0));
            painter.rect_stroke(r, CornerRadius::same(2), stroke, StrokeKind::Middle);
            painter.line_segment(
                [c + Vec2::new(-9.0, 7.0), c + Vec2::new(9.0, 7.0)],
                stroke,
            );
        }
        Icon::Machines => {
            for dx in [-5.0, 5.0] {
                let r = Rect::from_center_size(c + Vec2::new(dx, 0.0), Vec2::new(8.0, 8.0));
                painter.rect_stroke(r, CornerRadius::same(2), stroke, StrokeKind::Middle);
            }
        }
        Icon::Feed => {
            painter.line_segment([c + Vec2::new(-7.0, -5.0), c + Vec2::new(7.0, -5.0)], stroke);
            painter.line_segment([c + Vec2::new(-7.0, 0.0), c + Vec2::new(7.0, 0.0)], stroke);
            painter.line_segment([c + Vec2::new(-7.0, 5.0), c + Vec2::new(3.0, 5.0)], stroke);
        }
        Icon::Transfers => {
            painter.line_segment([c + Vec2::new(-7.0, -4.0), c + Vec2::new(7.0, -4.0)], stroke);
            painter.line_segment([c + Vec2::new(3.0, -8.0), c + Vec2::new(7.0, -4.0)], stroke);
            painter.line_segment([c + Vec2::new(7.0, 4.0), c + Vec2::new(-7.0, 4.0)], stroke);
            painter.line_segment([c + Vec2::new(-3.0, 0.0), c + Vec2::new(-7.0, 4.0)], stroke);
        }
        Icon::Network => {
            for p in [
                c + Vec2::new(-6.0, -5.0),
                c + Vec2::new(6.0, -5.0),
                c + Vec2::new(0.0, 6.0),
            ] {
                painter.circle_filled(p, 2.5, color);
            }
            painter.line_segment([c + Vec2::new(-6.0, -5.0), c + Vec2::new(6.0, -5.0)], stroke);
            painter.line_segment([c + Vec2::new(-6.0, -5.0), c + Vec2::new(0.0, 6.0)], stroke);
            painter.line_segment([c + Vec2::new(6.0, -5.0), c + Vec2::new(0.0, 6.0)], stroke);
        }
        Icon::Settings => {
            painter.circle_stroke(c, 6.0, stroke);
            painter.circle_stroke(c, 2.5, stroke);
            for i in 0..8 {
                let angle = i as f32 * std::f32::consts::PI / 4.0;
                let dir = Vec2::new(angle.cos(), angle.sin());
                painter.line_segment([c + dir * 7.0, c + dir * 9.0], stroke);
            }
        }
        Icon::Plus => {
            painter.line_segment([c + Vec2::new(-6.0, 0.0), c + Vec2::new(6.0, 0.0)], stroke);
            painter.line_segment([c + Vec2::new(0.0, -6.0), c + Vec2::new(0.0, 6.0)], stroke);
        }
        Icon::Copy => {
            let r1 = Rect::from_center_size(c + Vec2::new(-2.0, -2.0), Vec2::new(10.0, 10.0));
            let r2 = Rect::from_center_size(c + Vec2::new(2.0, 2.0), Vec2::new(10.0, 10.0));
            painter.rect_stroke(r1, CornerRadius::same(2), stroke, StrokeKind::Middle);
            painter.rect_filled(r2.intersect(r1), CornerRadius::same(2), fill);
            painter.rect_stroke(r2, CornerRadius::same(2), stroke, StrokeKind::Middle);
        }
        Icon::Search => {
            painter.circle_stroke(c + Vec2::new(-2.0, -2.0), 5.5, stroke);
            painter.line_segment([c + Vec2::new(2.0, 2.0), c + Vec2::new(7.0, 7.0)], stroke);
        }
        Icon::Send => {
            painter.line_segment([c + Vec2::new(-7.0, 0.0), c + Vec2::new(7.0, 0.0)], stroke);
            painter.line_segment([c + Vec2::new(2.0, -5.0), c + Vec2::new(7.0, 0.0)], stroke);
            painter.line_segment([c + Vec2::new(2.0, 5.0), c + Vec2::new(7.0, 0.0)], stroke);
        }
        Icon::Pause => {
            for dx in [-3.0, 3.0] {
                painter.line_segment(
                    [c + Vec2::new(dx, -6.0), c + Vec2::new(dx, 6.0)],
                    stroke,
                );
            }
        }
        Icon::Close => {
            painter.line_segment([c + Vec2::new(-6.0, -6.0), c + Vec2::new(6.0, 6.0)], stroke);
            painter.line_segment([c + Vec2::new(6.0, -6.0), c + Vec2::new(-6.0, 6.0)], stroke);
        }
        Icon::Retry => {
            painter.circle_stroke(c, 6.5, stroke);
            painter.line_segment([c + Vec2::new(0.0, -6.5), c + Vec2::new(0.0, -2.0)], stroke);
            painter.line_segment([c + Vec2::new(0.0, -2.0), c + Vec2::new(4.0, -4.0)], stroke);
        }
        Icon::Folder => {
            let r = Rect::from_center_size(c + Vec2::new(0.0, 1.0), Vec2::new(14.0, 10.0));
            painter.rect_stroke(r, CornerRadius::same(2), stroke, StrokeKind::Middle);
            painter.line_segment([c + Vec2::new(-7.0, -2.0), c + Vec2::new(-2.0, -2.0)], stroke);
        }
        Icon::Shield => {
            painter.add(egui::Shape::line(
                vec![
                    c + Vec2::new(0.0, -8.0),
                    c + Vec2::new(6.0, -5.0),
                    c + Vec2::new(6.0, 2.0),
                    c + Vec2::new(0.0, 8.0),
                    c + Vec2::new(-6.0, 2.0),
                    c + Vec2::new(-6.0, -5.0),
                    c + Vec2::new(0.0, -8.0),
                ],
                stroke,
            ));
        }
        Icon::Check => {
            painter.line_segment([c + Vec2::new(-6.0, 0.0), c + Vec2::new(-1.0, 5.0)], stroke);
            painter.line_segment([c + Vec2::new(-1.0, 5.0), c + Vec2::new(7.0, -5.0)], stroke);
        }
        Icon::Clock => {
            painter.circle_stroke(c, 7.0, stroke);
            painter.line_segment([c, c + Vec2::new(0.0, -4.0)], stroke);
            painter.line_segment([c, c + Vec2::new(4.0, 2.0)], stroke);
        }
        Icon::Bolt => {
            painter.add(egui::Shape::line(
                vec![
                    c + Vec2::new(2.0, -8.0),
                    c + Vec2::new(-4.0, 1.0),
                    c + Vec2::new(0.0, 1.0),
                    c + Vec2::new(-2.0, 8.0),
                    c + Vec2::new(5.0, -2.0),
                    c + Vec2::new(1.0, -2.0),
                ],
                stroke,
            ));
        }
        Icon::Users => {
            painter.circle_stroke(c + Vec2::new(-3.0, -3.0), 3.5, stroke);
            painter.circle_stroke(c + Vec2::new(4.0, -3.0), 3.0, stroke);
            painter.line_segment([c + Vec2::new(-8.0, 7.0), c + Vec2::new(2.0, 7.0)], stroke);
            painter.line_segment([c + Vec2::new(3.0, 7.0), c + Vec2::new(8.0, 7.0)], stroke);
        }
        Icon::Upload => {
            painter.line_segment([c + Vec2::new(0.0, 7.0), c + Vec2::new(0.0, -5.0)], stroke);
            painter.line_segment([c + Vec2::new(-4.0, -1.0), c + Vec2::new(0.0, -5.0)], stroke);
            painter.line_segment([c + Vec2::new(4.0, -1.0), c + Vec2::new(0.0, -5.0)], stroke);
        }
        Icon::Download => {
            painter.line_segment([c + Vec2::new(0.0, -7.0), c + Vec2::new(0.0, 5.0)], stroke);
            painter.line_segment([c + Vec2::new(-4.0, 1.0), c + Vec2::new(0.0, 5.0)], stroke);
            painter.line_segment([c + Vec2::new(4.0, 1.0), c + Vec2::new(0.0, 5.0)], stroke);
        }
        Icon::Eye => {
            painter.add(egui::Shape::line(
                vec![
                    c + Vec2::new(-8.0, 0.0),
                    c + Vec2::new(0.0, -5.0),
                    c + Vec2::new(8.0, 0.0),
                    c + Vec2::new(0.0, 5.0),
                    c + Vec2::new(-8.0, 0.0),
                ],
                stroke,
            ));
            painter.circle_filled(c, 2.5, color);
        }
        Icon::Control => {
            painter.circle_stroke(c + Vec2::new(-3.0, -3.0), 4.0, stroke);
            painter.line_segment([c + Vec2::new(0.0, 0.0), c + Vec2::new(7.0, 7.0)], stroke);
        }
    }
}

fn card(ui: &mut egui::Ui, add: impl FnOnce(&mut egui::Ui)) {
    let mut frame = egui::Frame::new()
        .fill(CARD)
        .corner_radius(CornerRadius::same(12))
        .stroke(Stroke::new(1.0, BORDER))
        .inner_margin(egui::Margin::same(14))
        .outer_margin(egui::Margin::symmetric(0, 4));
    frame.shadow = Shadow {
        offset: [0, 2],
        blur: 9,
        spread: 0,
        color: Color32::from_black_alpha(12),
    };
    frame.show(ui, add);
}

fn pill(ui: &mut egui::Ui, label: &str, text: Color32, tint: Color32) {
    egui::Frame::new()
        .fill(tint)
        .corner_radius(CornerRadius::same(6))
        .inner_margin(egui::Margin::symmetric(8, 3))
        .show(ui, |ui| {
            ui.label(RichText::new(label).font(sans(14.0)).color(text).strong());
        });
}

fn mono(ui: &mut egui::Ui, text: impl Into<String>, size: f32, color: Color32) {
    ui.label(RichText::new(text.into()).font(mono_id(size)).color(color));
}

/// Show a full device id / certificate SAN without truncating it.
fn full_id(ui: &mut egui::Ui, text: &str, color: Color32) -> egui::Response {
    ui.add(
        egui::Label::new(RichText::new(text.to_string()).font(mono_id(11.0)).color(color))
            .wrap_mode(egui::TextWrapMode::Wrap),
    )
}

fn elide(text: &str, max: usize) -> String {
    if text.chars().count() > max {
        format!("{}…", text.chars().take(max.saturating_sub(1)).collect::<String>())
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
    } else if seconds < 86_400 {
        format!("{}h ago", seconds / 3600)
    } else {
        format!("{}d ago", seconds / 86_400)
    }
}

fn file_ext(name: &str) -> &'static str {
    let ext = name.rsplit('.').next().unwrap_or("FILE").to_uppercase();
    match ext.as_str() {
        "ZIP" | "TAR" | "GZ" => "ZIP",
        "PDF" => "PDF",
        "MOV" | "MP4" | "MKV" => "MOV",
        "PNG" | "JPG" | "JPEG" | "HEIC" => "IMG",
        "MP3" | "WAV" | "FLAC" => "AUD",
        _ => "FILE",
    }
}

// ---------------------------------------------------------------------------
// Snapshot & state
// ---------------------------------------------------------------------------

struct Snapshot {
    status: Value,
    received: Vec<Value>,
    inbox: Vec<Value>,
    history: Vec<Value>,
    logs: Vec<String>,
    error: Option<String>,
}

#[derive(Clone, Copy, PartialEq)]
enum Tab {
    Transfers,
    Machines,
    Feed,
    Network,
    Settings,
}

struct App {
    rx: Receiver<Snapshot>,
    snapshot: Option<Snapshot>,
    tab: Tab,
    previous_tab: Tab,
    view_alpha: f32,
    started: Instant,
    search: String,
    pair_create: bool,
    join_digits: [String; 6],
    last_digits: [String; 6],
    created_code: Option<(String, Instant)>,
    last_code_refresh: Option<Instant>,
    drop_target: String,
    toast: Option<(String, Instant)>,
    restart_pending: Option<Instant>,
    log_filter: String,
    throughput: HashMap<String, (f32, Instant, f32)>,
    shown_progress: HashMap<String, f32>,
}

impl App {
    fn new(cc: &eframe::CreationContext<'_>) -> Self {
        install_fonts(&cc.egui_ctx);
        let mut visuals = egui::Visuals::light();
        visuals.window_fill = BG;
        visuals.panel_fill = BG;
        visuals.extreme_bg_color = CARD;
        visuals.faint_bg_color = SUBTLE;
        visuals.widgets.noninteractive.bg_fill = CARD;
        visuals.widgets.noninteractive.fg_stroke.color = TEXT;
        visuals.widgets.inactive.bg_fill = CARD;
        visuals.widgets.inactive.fg_stroke.color = SECONDARY;
        visuals.widgets.hovered.bg_fill = ACCENT_TINT;
        visuals.widgets.hovered.fg_stroke.color = ACCENT;
        visuals.widgets.active.bg_fill = ACCENT_TINT;
        visuals.selection.bg_fill = ACCENT_TINT;
        visuals.selection.stroke.color = ACCENT;
        cc.egui_ctx.set_visuals(visuals);
        cc.egui_ctx.set_pixels_per_point(1.3);
        cc.egui_ctx.all_styles_mut(|style| {
            style.text_styles.insert(egui::TextStyle::Body, sans(16.0));
            style.text_styles.insert(egui::TextStyle::Button, sans(15.0));
            style.text_styles.insert(egui::TextStyle::Small, sans(13.0));
            style.text_styles.insert(egui::TextStyle::Monospace, mono_id(14.0));
            style.text_styles.insert(egui::TextStyle::Heading, serif(24.0, TEXT));
        });

        let (tx, rx) = mpsc::channel();
        thread::spawn(move || loop {
            let status = call(json!({"cmd": "status"}));
            let received = call(json!({"cmd": "received", "limit": 200}));
            let inbox = call(json!({"cmd": "inbox"}));
            let history = call(json!({"cmd": "history"}));
            let logs = call(json!({"cmd": "logs", "limit": 200}));
            let snapshot = match (status, received, inbox, history, logs) {
                (Ok(status), Ok(received), Ok(inbox), Ok(history), Ok(logs)) => Snapshot {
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
                },
                (Err(e), _, _, _, _) | (_, Err(e), _, _, _) | (_, _, Err(e), _, _) | (_, _, _, Err(e), _) | (_, _, _, _, Err(e)) => Snapshot {
                    status: Value::Null,
                    received: Vec::new(),
                    inbox: Vec::new(),
                    history: Vec::new(),
                    logs: Vec::new(),
                    error: Some(e),
                },
            };
            if tx.send(snapshot).is_err() {
                break;
            }
            thread::sleep(Duration::from_millis(700));
        });

        Self {
            rx,
            snapshot: None,
            tab: match std::env::var("SETHU_UI_TAB").unwrap_or_default().as_str() {
                "machines" => Tab::Machines,
                "feed" => Tab::Feed,
                "network" => Tab::Network,
                "settings" => Tab::Settings,
                _ => Tab::Transfers,
            },
            previous_tab: Tab::Transfers,
            view_alpha: 0.0,
            started: Instant::now(),
            search: String::new(),
            pair_create: !matches!(
                std::env::var("SETHU_UI_PAIR").unwrap_or_default().as_str(),
                "join"
            ),
            join_digits: Default::default(),
            last_digits: Default::default(),
            created_code: None,
            last_code_refresh: None,
            drop_target: "all".to_string(),
            toast: None,
            restart_pending: None,
            log_filter: String::new(),
            throughput: HashMap::new(),
            shown_progress: HashMap::new(),
        }
    }

    fn toast(&mut self, message: impl Into<String>) {
        self.toast = Some((message.into(), Instant::now()));
    }

    fn act(&mut self, payload: Value, message: &str) {
        match call(payload) {
            Ok(data) => {
                self.toast(message);
                if let Some(code) = data.get("code").and_then(Value::as_str) {
                    self.created_code = Some((code.to_string(), Instant::now()));
                    self.last_code_refresh = Some(Instant::now());
                }
            }
            Err(e) => self.toast(e),
        }
    }

    fn choose_and_send(&mut self, peer: Option<String>) {
        let picked = rfd::FileDialog::new()
            .pick_file()
            .or_else(|| rfd::FileDialog::new().pick_folder());
        if let Some(path) = picked {
            let target = peer.unwrap_or_else(|| self.drop_target.clone());
            let payload = if target == "all" {
                json!({"cmd": "send", "path": path.display().to_string()})
            } else {
                json!({"cmd": "send_to", "path": path.display().to_string(), "peer": target})
            };
            self.act(payload, "Transfer started");
        }
    }
}

impl eframe::App for App {
    fn ui(&mut self, root: &mut egui::Ui, frame: &mut eframe::Frame) {
        let ctx = root.ctx().clone();
        let compact = root.available_width() < 860.0;

        // Drop files onto the window.
        let dropped = ctx.input(|i| i.raw.dropped_files.clone());
        for file in dropped {
            let path = file.path().to_string_lossy().to_string();
            let target = self.drop_target.clone();
            let payload = if target == "all" {
                json!({"cmd": "send", "path": path})
            } else {
                json!({"cmd": "send_to", "path": path, "peer": target})
            };
            self.act(payload, "Transfer started");
        }

        // Poll daemon snapshots and derive throughput.
        while let Ok(snapshot) = self.rx.try_recv() {
            let now = Instant::now();
            if let Some(transfers) = snapshot.status.get("transfers").and_then(Value::as_array) {
                for transfer in transfers {
                    let id = transfer.get("id").and_then(Value::as_str).unwrap_or("").to_string();
                    let progress = transfer.get("progress").and_then(Value::as_f64).unwrap_or(0.0) as f32;
                    let size = transfer.get("size").and_then(Value::as_u64).unwrap_or(0) as f32;
                    let rate = self.throughput.get(&id).map(|(previous, at, _)| {
                        let elapsed = now.duration_since(*at).as_secs_f32().max(0.001);
                        (progress - previous).max(0.0) * size / elapsed / 1_000_000.0
                    }).unwrap_or(0.0);
                    self.throughput.insert(id, (progress, now, rate));
                }
            }
            self.snapshot = Some(snapshot);
        }

        // Pairing code auto-refresh after its 60s TTL.
        if let Some((_, created)) = &self.created_code {
            if created.elapsed() >= Duration::from_secs(60) {
                let cooldown = self.last_code_refresh.map(|t| t.elapsed() > Duration::from_secs(2)).unwrap_or(true);
                if cooldown {
                    self.last_code_refresh = Some(Instant::now());
                    self.act(json!({"cmd": "pair_create"}), "New pairing code");
                }
            }
        }

        // OTP auto-advance / backspace / paste.
        self.handle_digits(&ctx);

        // Cross-fade on view change.
        if self.tab != self.previous_tab {
            self.previous_tab = self.tab;
            self.view_alpha = 0.35;
        }
        self.view_alpha = (self.view_alpha + ctx.input(|i| i.stable_dt).min(0.05) * 4.0).min(1.0);

        if let Some((_, at)) = &self.toast {
            if at.elapsed() > Duration::from_secs(3) {
                self.toast = None;
            }
        }
        if self.restart_pending.map(|at| at.elapsed() > Duration::from_millis(600)) == Some(true) {
            if let Ok(exe) = std::env::current_exe() {
                let _ = std::process::Command::new(exe).spawn();
            }
            std::process::exit(0);
        }

        if !compact {
            egui::Panel::left("sidebar")
                .size_range(272.0..=272.0)
                .show(root, |ui| self.sidebar(ui, &ctx, compact));
        }
        egui::CentralPanel::default().show(root, |ui| {
            ui.set_opacity(self.view_alpha);
            if compact {
                self.compact_nav(ui, &ctx);
            }
            self.workspace(ui, &ctx, frame, compact);
        });

        if let Some((message, _)) = &self.toast {
            egui::Area::new(egui::Id::new("sethu-toast"))
                .anchor(Align2::CENTER_BOTTOM, Vec2::new(0.0, -22.0))
                .show(&ctx, |ui| {
                    egui::Frame::new()
                        .fill(Color32::from_rgb(30, 32, 38))
                        .corner_radius(CornerRadius::same(9))
                        .inner_margin(egui::Margin::symmetric(14, 9))
                        .show(ui, |ui| {
                            ui.horizontal(|ui| {
                                draw_icon(ui, Icon::Check, Color32::from_rgb(140, 230, 180));
                                ui.add_space(4.0);
                                ui.label(RichText::new(message).font(sans(15.0)).color(Color32::WHITE));
                            });
                        });
                });
        }
    }
}

impl App {
    fn handle_digits(&mut self, ctx: &egui::Context) {
        let mut changed = None;
        for i in 0..6 {
            let digits: String = self.join_digits[i].chars().filter(|c| c.is_ascii_digit()).collect();
            if digits != self.last_digits[i] {
                changed = Some((i, digits.clone()));
                self.last_digits[i] = digits.clone();
                self.join_digits[i] = digits;
            }
        }
        if let Some((i, digits)) = changed {
            if !digits.is_empty() && i < 5 {
                ctx.memory_mut(|m| m.request_focus(egui::Id::new(format!("sethu-digit-{}", i + 1))));
            } else if digits.is_empty() && i > 0 {
                ctx.memory_mut(|m| m.request_focus(egui::Id::new(format!("sethu-digit-{}", i - 1))));
            }
        }
        // Paste all six digits into the first box.
        let first: String = self.join_digits[0].chars().filter(|c| c.is_ascii_digit()).collect();
        if first.len() >= 6 {
            let chars: Vec<char> = first.chars().take(6).collect();
            for (i, ch) in chars.iter().enumerate() {
                self.join_digits[i] = ch.to_string();
                self.last_digits[i] = ch.to_string();
            }
        }
    }

    // -----------------------------------------------------------------------
    // Sidebar
    // -----------------------------------------------------------------------
    fn sidebar(&mut self, ui: &mut egui::Ui, ctx: &egui::Context, _compact: bool) {
        ui.add_space(14.0);
        ui.horizontal(|ui| {
            let logo = egui::Frame::new()
                .fill(ACCENT)
                .corner_radius(CornerRadius::same(10))
                .inner_margin(egui::Margin::symmetric(11, 9))
                .show(ui, |ui| {
                    ui.label(RichText::new("S").font(serif(22.0, Color32::WHITE)).strong());
                });
            let _ = logo;
            ui.add_space(8.0);
            ui.vertical(|ui| {
                ui.label(RichText::new("Sethu").font(serif(22.0, TEXT)).strong());
                ui.label(RichText::new("Local control surface").font(sans(14.0)).color(SECONDARY));
            });
        });
        ui.add_space(10.0);

        if ui
            .add(
                egui::Button::new(
                    RichText::new("Pair device").font(sans(16.0)).color(Color32::WHITE).strong(),
                )
                .fill(ACCENT)
                .min_size(egui::vec2(0.0, 36.0)),
            )
            .clicked()
        {
            self.pair_create = true;
            self.act(json!({"cmd": "pair_create"}), "Pairing code created");
        }

        let status = self
            .snapshot
            .as_ref()
            .map(|s| s.status.clone())
            .unwrap_or(Value::Null);
        let name = status.get("name").and_then(Value::as_str).unwrap_or("This device");
        let id = status.get("device_id").and_then(Value::as_str).unwrap_or("");
        let san = status.get("cert_san").and_then(Value::as_str).unwrap_or("sethu:…");

        ui.add_space(8.0);
        card(ui, |ui| {
            ui.horizontal(|ui| {
                draw_icon(ui, Icon::Laptop, ACCENT);
                ui.add_space(5.0);
                let short = elide(name, 22);
                ui.label(RichText::new(&short).font(sans(15.0)).strong())
                    .on_hover_text(name);
                ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                    pill(ui, "THIS MAC", SECONDARY, SUBTLE);
                });
            });
            ui.add_space(6.0);
            egui::Frame::new()
                .fill(SIDEBAR)
                .corner_radius(CornerRadius::same(7))
                .inner_margin(egui::Margin::symmetric(8, 6))
                .show(ui, |ui| {
                    ui.horizontal(|ui| {
                        full_id(ui, san, SECONDARY);
                        ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                            let copy = ui.add(egui::Button::new("").min_size(Vec2::new(18.0, 18.0)));
                            draw_icon(ui, Icon::Copy, ACCENT);
                            if copy.clicked() && !id.is_empty() {
                                ctx.output_mut(|o| {
                                    o.commands
                                        .push(egui::OutputCommand::CopyText(id.to_string()))
                                });
                                self.toast("Device ID copied");
                            }
                            copy.on_hover_text("Copy device ID");
                        });
                    });
                });
        });

        ui.add_space(10.0);
        ui.label(RichText::new("WORKSPACE").font(sans(13.0)).color(MUTED).strong());
        ui.add_space(3.0);
        let feed_count = self.snapshot.as_ref().map(|s| s.received.len()).unwrap_or(0);
        let transfer_count = status
            .get("transfers")
            .and_then(Value::as_array)
            .map(Vec::len)
            .unwrap_or(0);
        let peer_count = status.get("peers").and_then(Value::as_array).map(Vec::len).unwrap_or(0);
        let nav = [
            (Tab::Transfers, "File Transfers", transfer_count, Icon::Transfers),
            (Tab::Machines, "Machines", peer_count, Icon::Machines),
            (Tab::Feed, "Live Feed", feed_count, Icon::Feed),
            (Tab::Network, "Network & Logs", 0, Icon::Network),
            (Tab::Settings, "Settings", 0, Icon::Settings),
        ];
        for (tab, label, count, icon) in nav {
            let active = self.tab == tab;
            let text = if count > 0 {
                format!("{label}     {count}")
            } else {
                label.to_string()
            };
            let button = egui::Button::new(
                RichText::new(text)
                    .font(sans(15.0))
                    .color(if active { TEXT } else { SECONDARY })
                    .strong(),
            )
            .fill(if active { CARD } else { Color32::TRANSPARENT })
            .stroke(Stroke::new(
                1.0,
                if active { BORDER } else { Color32::TRANSPARENT },
            ))
            .min_size(egui::vec2(0.0, 36.0));

            ui.horizontal(|ui| {
                ui.add_space(8.0);
                draw_icon(ui, icon, if active { ACCENT } else { SECONDARY });
                ui.add_space(2.0);
                if ui.add(button).clicked() {
                    self.tab = tab;
                }
            });
        }

        ui.add_space(8.0);
        card(ui, |ui| {
            ui.label(RichText::new("QUICK PAIR").font(sans(13.0)).color(MUTED).strong());
            ui.add_space(5.0);
            ui.horizontal(|ui| {
                for (create, label) in [(true, "Create code"), (false, "Join code")] {
                    let active = self.pair_create == create;
                    let button = egui::Button::new(
                        RichText::new(label).font(sans(14.0)).color(if active { ACCENT } else { SECONDARY }),
                    )
                    .fill(if active { ACCENT_TINT } else { Color32::TRANSPARENT })
                    .stroke(Stroke::new(1.0, if active { ACCENT } else { SUBTLE }));
                    if ui.add(button).clicked() {
                        self.pair_create = create;
                    }
                }
            });
            ui.add_space(6.0);
            if self.pair_create {
                if ui.button("New code").clicked() {
                    self.act(json!({"cmd": "pair_create"}), "New pairing code");
                }
                if let Some((code, created)) = self.created_code.clone() {
                    let remaining = (60.0 - created.elapsed().as_secs_f32()).max(0.0) / 60.0;
                    ui.add_space(4.0);
                    let grouped = if code.len() == 6 {
                        format!("{} {}", &code[..3], &code[3..])
                    } else {
                        code.clone()
                    };
                    ui.horizontal(|ui| {
                        mono(ui, grouped, 20.0, ACCENT);
                        if ui.small_button("Copy").clicked() {
                            ctx.output_mut(|o| {
                                o.commands.push(egui::OutputCommand::CopyText(code.clone()))
                            });
                            self.toast("Pairing code copied");
                        }
                    });
                    ui.add(egui::ProgressBar::new(remaining).desired_height(3.0).fill(ACCENT));
                    mono(ui, format!("Expires in {}s", (remaining * 60.0) as i32), 13.0, MUTED);
                }
            } else {
                ui.horizontal(|ui| {
                    for i in 0..6 {
                        if i == 3 {
                            ui.label(RichText::new("–").font(sans(16.5)).color(MUTED));
                        }
                        let response = ui.add(
                            egui::TextEdit::singleline(&mut self.join_digits[i])
                                .id(egui::Id::new(format!("sethu-digit-{i}")))
                                .align(Align2::CENTER_CENTER)
                                .font(mono_id(17.0))
                                .char_limit(1)
                                .desired_width(30.0)
                                .frame(
                                    egui::Frame::new()
                                        .fill(CARD)
                                        .corner_radius(CornerRadius::same(8))
                                        .stroke(Stroke::new(1.0, BORDER))
                                        .inner_margin(egui::Margin::symmetric(5, 4)),
                                ),
                        );
                        if !response.has_focus() && i == 0 && self.join_digits.iter().all(|d| d.is_empty()) {
                            response.request_focus();
                        }
                    }
                });
                let complete = self.join_digits.iter().all(|d| d.len() == 1);
                ui.add_enabled(complete, egui::Button::new("Connect")).clicked().then(|| {
                    let code: String = self.join_digits.iter().map(|d| d.as_str()).collect();
                    self.act(json!({"cmd": "pair_join", "code": code}), "Connecting to peer");
                });
            }
        });

        // Pinned status footer.
        let footer_top = ui.available_height() - 92.0;
        if footer_top > 0.0 {
            ui.add_space(footer_top);
        }
        ui.separator();
        ui.horizontal(|ui| {
            let daemon_error = self.snapshot.as_ref().and_then(|s| s.error.clone());
            let online = daemon_error.is_none();
            ui.colored_label(if online { SUCCESS } else { ERROR }, "●");
            let text = daemon_error
                .unwrap_or_else(|| "Online on local network".to_string());
            ui.label(RichText::new(elide(&text, 30)).font(sans(14.0)).color(SECONDARY))
                .on_hover_text(text);
        });
        for (label, value) in [
            ("Port", control_addr().port().to_string()),
            ("Local IP", local_ip(&status)),
            ("Encryption", "TLS 1.3".to_string()),
        ] {
            ui.horizontal(|ui| {
                ui.label(RichText::new(label).font(sans(13.5)).color(MUTED));
                ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                    mono(ui, value, 13.0, SECONDARY);
                });
            });
        }
    }

    fn compact_nav(&mut self, ui: &mut egui::Ui, _ctx: &egui::Context) {
        ui.horizontal(|ui| {
            for (tab, label) in [
                (Tab::Transfers, "Transfers"),
                (Tab::Machines, "Machines"),
                (Tab::Feed, "Feed"),
                (Tab::Network, "Logs"),
                (Tab::Settings, "Settings"),
            ] {
                let active = self.tab == tab;
                if ui.add(egui::Button::new(RichText::new(label).font(sans(14.5))).fill(if active { ACCENT } else { SUBTLE })).clicked() {
                    self.tab = tab;
                }
            }
        });
        ui.separator();
    }

    // -----------------------------------------------------------------------
    // Main panel
    // -----------------------------------------------------------------------
    fn workspace(&mut self, ui: &mut egui::Ui, ctx: &egui::Context, _frame: &mut eframe::Frame, compact: bool) {
        let (title, subtitle) = match self.tab {
            Tab::Transfers => ("File Transfers", "Local peer-to-peer, no cloud"),
            Tab::Machines => ("Machines", "Devices available on your network"),
            Tab::Feed => ("Live Feed", "Notifications mirrored from paired devices"),
            Tab::Network => ("Network & Logs", "Daemon telemetry and transport state"),
            Tab::Settings => ("Settings", "Application and daemon configuration"),
        };
        let entrance = (self.started.elapsed().as_secs_f32() / 0.45).min(1.0);
        ui.add_space((1.0 - entrance) * 14.0);

        ui.horizontal(|ui| {
            ui.vertical(|ui| {
                ui.label(RichText::new(title).font(serif(28.0, TEXT)).strong());
                ui.label(RichText::new(self.dynamic_subtitle(subtitle)).font(sans(14.5)).color(MUTED));
            });
            ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                if ui.button(RichText::new("Send files").font(sans(15.0))).clicked() {
                    self.choose_and_send(None);
                }
                ui.add_space(6.0);
                ui.add(
                    egui::TextEdit::singleline(&mut self.search)
                        .hint_text("Search…")
                        .desired_width(if compact { 130.0 } else { 210.0 }),
                );
            });
        });
        ui.add_space(10.0);

        match self.tab {
            Tab::Transfers => self.transfers(ui, ctx, compact),
            Tab::Machines => self.machines(ui, ctx, compact),
            Tab::Feed => self.feed(ui, compact),
            Tab::Network => self.network(ui, compact),
            Tab::Settings => self.settings(ui, ctx, compact),
        }
    }

    fn dynamic_subtitle(&self, fallback: &str) -> String {
        let status = self.snapshot.as_ref().map(|s| s.status.clone()).unwrap_or(Value::Null);
        let peers = status.get("peers").and_then(Value::as_array).map(Vec::len).unwrap_or(0);
        let history = self.snapshot.as_ref().map(|s| s.history.clone()).unwrap_or_default();
        let week_ms = 7 * 24 * 3600 * 1000i64;
        let now = SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_millis() as i64).unwrap_or(0);
        let moved: u64 = history
            .iter()
            .filter(|h| h.get("status").and_then(Value::as_str) == Some("Delivered"))
            .filter(|h| now - h.get("ts_ms").and_then(Value::as_i64).unwrap_or(0) < week_ms)
            .filter_map(|h| h.get("size").and_then(Value::as_u64))
            .sum();
        match self.tab {
            Tab::Transfers => format!("{peers} active · {} moved this week", format_bytes(moved as f64)),
            Tab::Machines => format!("{peers} device(s) reachable"),
            _ => fallback.to_string(),
        }
    }

    // -----------------------------------------------------------------------
    // File Transfers
    // -----------------------------------------------------------------------
    fn transfers(&mut self, ui: &mut egui::Ui, ctx: &egui::Context, compact: bool) {
        let status = self.snapshot.as_ref().map(|s| s.status.clone()).unwrap_or(Value::Null);
        let trusted = trusted_ids(&status);
        let peers: Vec<Value> = status
            .get("peers")
            .and_then(Value::as_array)
            .cloned()
            .unwrap_or_default()
            .into_iter()
            .filter(|p| trusted.contains(p.get("id").and_then(Value::as_str).unwrap_or("")))
            .collect();

        // Drop zone.
        let hovered = ui.available_width();
        let mut drop_frame = egui::Frame::new()
            .fill(CARD)
            .corner_radius(CornerRadius::same(14))
            .stroke(Stroke::new(1.5, ACCENT))
            .inner_margin(egui::Margin::same(18));
        drop_frame.shadow = Shadow { offset: [0, 2], blur: 10, spread: 0, color: Color32::from_black_alpha(12) };
        drop_frame.show(ui, |ui| {
            ui.vertical_centered(|ui| {
                draw_icon(ui, Icon::Upload, ACCENT);
                ui.add_space(4.0);
                ui.label(RichText::new("Drop files here to send").font(serif(20.0, TEXT)).strong());
                ui.label(RichText::new("Transfers stay local, peer-to-peer — nothing touches a cloud").font(sans(14.5)).color(SECONDARY));
                ui.add_space(7.0);
                ui.horizontal(|ui| {
                    let mut target = self.drop_target.clone();
                    egui::ComboBox::from_id_salt("drop-target")
                        .selected_text(if target == "all" {
                            "All paired devices".to_string()
                        } else {
                            peers.iter()
                                .find(|p| p.get("id").and_then(Value::as_str) == Some(target.as_str()))
                                .and_then(Value::as_str_name)
                                .map(str::to_string)
                                .unwrap_or_else(|| "All paired devices".to_string())
                        })
                        .show_ui(ui, |ui| {
                            ui.selectable_value(&mut target, "all".to_string(), "All paired devices");
                            for peer in &peers {
                                let id = peer.get("id").and_then(Value::as_str).unwrap_or("").to_string();
                                let name = peer.get("name").and_then(Value::as_str).unwrap_or("device").to_string();
                                ui.selectable_value(&mut target, id, name);
                            }
                        });
                    self.drop_target = target;
                    if ui.button("Choose file").clicked() {
                        self.choose_and_send(None);
                    }
                });
            });
        });
        let _ = (hovered, ctx);

        // Summary stats.
        let history = self.snapshot.as_ref().map(|s| s.history.clone()).unwrap_or_default();
        let transfers = status.get("transfers").and_then(Value::as_array).cloned().unwrap_or_default();
        let week_ms = 7 * 24 * 3600 * 1000i64;
        let now = SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_millis() as i64).unwrap_or(0);
        let sent_week: u64 = history.iter()
            .filter(|h| h.get("direction").and_then(Value::as_str) == Some("outgoing"))
            .filter(|h| h.get("status").and_then(Value::as_str) == Some("Delivered"))
            .filter(|h| now - h.get("ts_ms").and_then(Value::as_i64).unwrap_or(0) < week_ms)
            .filter_map(|h| h.get("size").and_then(Value::as_u64)).sum();
        let delivered = history.iter().filter(|h| h.get("status").and_then(Value::as_str) == Some("Delivered")).count();
        let success = if history.is_empty() { 100.0 } else { delivered as f64 / history.len() as f64 * 100.0 };
        let speed: f64 = self.throughput.values().map(|(_, _, r)| *r as f64).sum();
        let columns = if compact { 2 } else { 4 };
        ui.add_space(10.0);
        ui.columns(columns, |cols| {
            stat_tile(&mut cols[0], Icon::Bolt, "Current Speed", format!("{speed:.1} MB/s"), ACCENT);
            stat_tile(&mut cols[1], Icon::Transfers, "Files in Queue", transfers.len().to_string(), ACCENT);
            if columns == 4 {
                stat_tile(&mut cols[2], Icon::Upload, "Sent This Week", format_bytes(sent_week as f64), TEXT);
                stat_tile(&mut cols[3], Icon::Check, "Success Rate", format!("{success:.0}%"), SUCCESS);
            } else {
                stat_tile(&mut cols[1], Icon::Upload, "Sent This Week", format_bytes(sent_week as f64), TEXT);
            }
        });

        // Active transfers.
        ui.add_space(12.0);
        ui.label(RichText::new("ACTIVE").font(sans(13.5)).color(MUTED).strong());
        if transfers.is_empty() {
            card(ui, |ui| {
                ui.label(RichText::new("No transfers in progress").font(sans(15.0)).color(MUTED));
            });
        }
        for transfer in transfers {
            let id = transfer.get("id").and_then(Value::as_str).unwrap_or("").to_string();
            let name = transfer.get("name").and_then(Value::as_str).unwrap_or("transfer").to_string();
            let size = transfer.get("size").and_then(Value::as_u64).unwrap_or(0);
            let target = transfer.get("progress").and_then(Value::as_f64).unwrap_or(0.0) as f32;
            let shown = self.shown_progress.entry(id.clone()).or_insert(target);
            *shown += (target - *shown) * 0.18;
            let progress = *shown;
            let direction = transfer.get("direction").and_then(Value::as_str).unwrap_or("");
            let peer_id = transfer.get("peer").and_then(Value::as_str).unwrap_or("");
            let peer_name = peers
                .iter()
                .find(|p| p.get("id").and_then(Value::as_str) == Some(peer_id))
                .and_then(Value::as_str_name)
                .map(str::to_string)
                .unwrap_or_else(|| elide(peer_id, 10));
            let relayed = transfer.get("relayed").and_then(Value::as_bool) == Some(true);

            card(ui, |ui| {
                ui.horizontal(|ui| {
                    pill(ui, file_ext(&name), ACCENT, ACCENT_TINT);
                    ui.vertical(|ui| {
                        ui.label(RichText::new(&name).font(sans(15.5)).strong());
                        let action = if direction == "outgoing" { "Sending to" } else { "Receiving from" };
                        ui.label(RichText::new(format!("{action} {peer_name}")).font(sans(14.0)).color(SECONDARY));
                    });
                    ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                        pill(ui, if relayed { "Relayed" } else { "Direct" }, if relayed { WARNING } else { SUCCESS }, if relayed { WARNING_TINT } else { SUCCESS_TINT });
                        if ui.add(egui::Button::new("").min_size(Vec2::new(20.0, 20.0))).clicked() {
                            self.act(json!({"cmd": "cancel_transfer", "id": id}), "Transfer paused");
                        }
                        draw_icon(ui, Icon::Close, ERROR);
                        if ui.add(egui::Button::new("").min_size(Vec2::new(20.0, 20.0))).clicked() {
                            self.act(json!({"cmd": "cancel_transfer", "id": id}), "Transfer paused");
                        }
                        draw_icon(ui, Icon::Pause, ACCENT);
                    });
                });
                ui.add_space(6.0);
                ui.add(egui::ProgressBar::new(progress).desired_height(7.0).fill(ACCENT));
                ui.horizontal(|ui| {
                    mono(ui, format!("{} / {}", format_bytes(size as f64 * progress as f64), format_bytes(size as f64)), 13.0, SECONDARY);
                    ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                        mono(ui, format!("{:.0}%", progress * 100.0), 13.0, ACCENT);
                    });
                });
            });
        }

        // Recent history.
        ui.add_space(12.0);
        ui.label(RichText::new("RECENT").font(sans(13.5)).color(MUTED).strong());
        let recent: Vec<Value> = self.snapshot.as_ref().map(|s| s.history.clone()).unwrap_or_default()
            .into_iter().rev().take(12).collect();
        if recent.is_empty() {
            card(ui, |ui| { ui.label(RichText::new("No completed transfers yet").font(sans(15.0)).color(MUTED)); });
        }
        for entry in recent {
            let name = entry.get("name").and_then(Value::as_str).unwrap_or("transfer").to_string();
            let status_text = entry.get("status").and_then(Value::as_str).unwrap_or("Waiting").to_string();
            let size = entry.get("size").and_then(Value::as_u64).unwrap_or(0);
            let ts = entry.get("ts_ms").and_then(Value::as_i64).unwrap_or(0);
            let id = entry.get("id").and_then(Value::as_str).unwrap_or("").to_string();
            let (tint, text) = match status_text.as_str() {
                "Delivered" => (SUCCESS_TINT, SUCCESS),
                "Failed" => (ERROR_TINT, ERROR),
                _ => (WARNING_TINT, WARNING),
            };
            card(ui, |ui| {
                ui.horizontal(|ui| {
                    pill(ui, file_ext(&name), ACCENT, ACCENT_TINT);
                    ui.vertical(|ui| {
                        ui.label(RichText::new(&name).font(sans(15.0)).strong());
                        if !compact {
                            mono(ui, format_bytes(size as f64), 13.0, MUTED);
                        }
                    });
                    ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                        if status_text == "Failed" {
                            if ui.button("Retry").clicked() {
                                self.act(json!({"cmd": "resume_transfer", "id": id}), "Retrying transfer");
                            }
                        } else if status_text == "Delivered" {
                            if ui.button("Show in Finder").clicked() {
                                let target = self.snapshot.as_ref()
                                    .and_then(|s| s.inbox.iter().find(|f| f.get("name").and_then(Value::as_str) == Some(name.as_str())))
                                    .and_then(|f| f.get("path").and_then(Value::as_str))
                                    .unwrap_or("");
                                if !target.is_empty() {
                                    let _ = std::process::Command::new("open").arg("-R").arg(target).spawn();
                                } else {
                                    self.toast("File is on the paired device");
                                }
                            }
                        }
                        pill(ui, &status_text, text, tint);
                        mono(ui, relative_time(ts), 13.0, MUTED);
                    });
                });
            });
        }
    }

    // -----------------------------------------------------------------------
    // Machines
    // -----------------------------------------------------------------------
    fn machines(&mut self, ui: &mut egui::Ui, ctx: &egui::Context, compact: bool) {
        let status = self.snapshot.as_ref().map(|s| s.status.clone()).unwrap_or(Value::Null);
        let trusted = trusted_ids(&status);
        let mut devices: Vec<Value> = status.get("peers").and_then(Value::as_array).cloned().unwrap_or_default();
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

        let search = self.search.to_lowercase();
        devices.retain(|d| search.is_empty() || d.get("name").and_then(Value::as_str).unwrap_or("").to_lowercase().contains(&search));

        let columns = if compact { 1 } else { 2 };
        ui.columns(columns, |cols| {
            for (i, device) in devices.iter().enumerate() {
                let ui = &mut cols[i % columns];
                card(ui, |ui| {
                    let is_local = device.get("local").and_then(Value::as_bool) == Some(true);
                    let relayed = device.get("relayed").and_then(Value::as_bool) == Some(true);
                    ui.horizontal(|ui| {
                        draw_icon(ui, Icon::Laptop, ACCENT);
                        ui.vertical(|ui| {
                            ui.label(RichText::new(elide(device.get("name").and_then(Value::as_str).unwrap_or("device"), 26)).font(sans(16.0)).strong());
                            full_id(ui, device.get("id").and_then(Value::as_str).unwrap_or("—"), MUTED);
                        });
                        ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                            pill(ui, "Online", SUCCESS, SUCCESS_TINT);
                            let id = device.get("id").and_then(Value::as_str).unwrap_or("");
                            if is_local || trusted.contains(id) {
                                pill(ui, "YOUR DEVICE", ACCENT, ACCENT_TINT);
                            } else {
                                pill(ui, "OTHER PERSON", WARNING, WARNING_TINT);
                            }
                        });
                    });
                    ui.add_space(6.0);
                    for (label, value) in [
                        ("OS", device.get("os").and_then(Value::as_str).unwrap_or("—").to_string()),
                        ("Address", device.get("addrs").and_then(Value::as_array).and_then(|a| a.first()).and_then(Value::as_str).unwrap_or("—").to_string()),
                        ("Transport", if relayed { "UDP Relay" } else { "Direct QUIC" }.to_string()),
                        ("RTT", format!("{} ms", device.get("rtt_ms").and_then(Value::as_u64).unwrap_or(0))),
                    ] {
                        ui.horizontal(|ui| {
                            ui.label(RichText::new(label).font(sans(14.0)).color(MUTED));
                            ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                                mono(ui, value, 13.0, SECONDARY);
                            });
                        });
                    }
                    ui.add_space(6.0);
                    let device_id = device.get("id").and_then(Value::as_str).unwrap_or("").to_string();
                    let is_trusted = is_local || trusted.contains(&device_id);
                    ui.horizontal(|ui| {
                        if !is_local && is_trusted && ui.button("Send file").clicked() {
                            self.choose_and_send(Some(device_id.clone()));
                        }
                        if !is_local {
                            if !is_trusted {
                                if ui.button("Trust as my device").clicked() {
                                    self.act(
                                        json!({"cmd": "set_trusted", "id": device_id, "trusted": true}),
                                        "Device marked as yours",
                                    );
                                }
                            } else if ui.button("Untrust").clicked() {
                                self.act(
                                    json!({"cmd": "set_trusted", "id": device_id, "trusted": false}),
                                    "Device untrusted — its data is hidden",
                                );
                            }
                            if ui.button("Forget").clicked() {
                                self.act(
                                    json!({"cmd": "forget_peer", "id": device_id}),
                                    "Peer and its data removed",
                                );
                            }
                        }
                        let view = ui.add(egui::Button::new("").min_size(Vec2::new(20.0, 20.0)));
                        draw_icon(ui, Icon::Eye, ACCENT);
                        if view.clicked() {
                            ctx.output_mut(|o| o.commands.push(egui::OutputCommand::CopyText(device_id.clone())));
                            self.toast("Device ID copied");
                        }
                        view.on_hover_text("Copy device ID");
                    });
                    if !is_local && !is_trusted {
                        ui.label(
                            RichText::new("Only devices you mark as yours can sync notifications or files.")
                                .font(sans(11.5))
                                .color(MUTED),
                        );
                    }
                });
            }
        });
    }

    // -----------------------------------------------------------------------
    // Live Feed — a real notification stream, never synthetic media.
    // -----------------------------------------------------------------------
    fn feed(&mut self, ui: &mut egui::Ui, compact: bool) {
        let status = self.snapshot.as_ref().map(|s| s.status.clone()).unwrap_or(Value::Null);
        let trusted = trusted_ids(&status);
        let owner = status.get("device_id").and_then(Value::as_str).unwrap_or("");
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
        let rtt = status.get("peers").and_then(Value::as_array).and_then(|p| p.first())
            .and_then(|p| p.get("rtt_ms").and_then(Value::as_u64)).unwrap_or(0);

        let mut frame = egui::Frame::new()
            .fill(CARD)
            .corner_radius(CornerRadius::same(14))
            .stroke(Stroke::new(1.0, BORDER))
            .inner_margin(egui::Margin::same(16));
        frame.shadow = Shadow { offset: [0, 2], blur: 10, spread: 0, color: Color32::from_black_alpha(12) };
        frame.show(ui, |ui| {
            ui.horizontal(|ui| {
                pill(ui, "● LIVE", ERROR, ERROR_TINT);
                ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                    mono(ui, format!("{} events · {rtt} ms", received.len()), 13.5, SECONDARY);
                });
            });
            ui.add_space(8.0);
            let height = if compact { 220.0 } else { ui.available_height() * 0.45 };
            egui::ScrollArea::vertical().max_height(height).show(ui, |ui| {
                if received.is_empty() {
                    ui.vertical_centered(|ui| {
                        ui.add_space(30.0);
                        ui.label(RichText::new("Waiting for notifications").font(serif(20.0, SECONDARY)).strong());
                        ui.label(RichText::new("Events from paired devices appear here in real time").font(sans(14.5)).color(MUTED));
                    });
                }
                for item in received.iter().rev() {
                    let category = item.get("category").and_then(Value::as_str).unwrap_or("app");
                    let (color, tint) = match category {
                        "call" => (ERROR, ERROR_TINT),
                        "message" => (SUCCESS, SUCCESS_TINT),
                        "system" => (WARNING, WARNING_TINT),
                        _ => (ACCENT, ACCENT_TINT),
                    };
                    let is_call = category == "call";
                    let mut item_frame = egui::Frame::new()
                        .fill(if is_call { ERROR_TINT } else { CARD })
                        .corner_radius(CornerRadius::same(10))
                        .stroke(Stroke::new(1.0, if is_call { ERROR } else { SUBTLE }))
                        .inner_margin(egui::Margin::same(10))
                        .outer_margin(egui::Margin::symmetric(0, 4));
                    item_frame.show(ui, |ui| {
                        ui.horizontal(|ui| {
                            pill(ui, category, color, tint);
                            let from = item.get("from").and_then(Value::as_str).unwrap_or("");
                            if from == owner {
                                pill(ui, "this device", ACCENT, ACCENT_TINT);
                            } else if !from.is_empty() {
                                pill(ui, &format!("peer {}", elide(from, 6)), ACCENT, ACCENT_TINT);
                            }
                            mono(ui, item.get("app").and_then(Value::as_str).unwrap_or("app"), 13.5, MUTED);
                            ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                                if item.get("acked").and_then(Value::as_bool) == Some(true) {
                                    ui.colored_label(SUCCESS, "✓");
                                }
                                mono(ui, relative_time(item.get("ts_ms").and_then(Value::as_i64).unwrap_or(0)), 13.0, MUTED);
                            });
                        });
                        ui.label(RichText::new(item.get("title").and_then(Value::as_str).unwrap_or("")).font(sans(15.5)).strong());
                        let body = item.get("body").and_then(Value::as_str).unwrap_or("");
                        if !body.is_empty() {
                            ui.label(RichText::new(body).font(sans(14.5)).color(SECONDARY));
                        }
                        if let Some(sender) = item.get("sender").and_then(Value::as_str) {
                            ui.label(RichText::new(format!("from {sender}")).font(sans(12.0)).color(MUTED));
                        }
                    });
                }
            });
            ui.add_space(8.0);
            ui.horizontal(|ui| {
                ui.label(RichText::new("Source: paired devices").font(sans(14.0)).color(MUTED));
                let disabled = ui.add_enabled(false, egui::Button::new("Request control"));
                disabled.on_hover_text("Remote screen control is not available in this build");
                let stop = ui.add_enabled(false, egui::Button::new("Stop"));
                stop.on_hover_text("No active stream");
            });
        });
    }

    // -----------------------------------------------------------------------
    // Network & Logs
    // -----------------------------------------------------------------------
    fn network(&mut self, ui: &mut egui::Ui, compact: bool) {
        let status = self.snapshot.as_ref().map(|s| s.status.clone()).unwrap_or(Value::Null);
        let peers = status.get("peers").and_then(Value::as_array).cloned().unwrap_or_default();
        let avg_rtt = if peers.is_empty() { 0 } else {
            peers.iter().map(|p| p.get("rtt_ms").and_then(Value::as_u64).unwrap_or(0)).sum::<u64>() / peers.len() as u64
        };
        let speed: f64 = self.throughput.values().map(|(_, _, r)| *r as f64).sum();
        let columns = if compact { 2 } else { 4 };
        ui.columns(columns, |cols| {
            stat_tile(&mut cols[0], Icon::Clock, "Latency", format!("{avg_rtt} ms"), ACCENT);
            stat_tile(&mut cols[1], Icon::Users, "Peers Reachable", peers.len().to_string(), SUCCESS);
            if columns == 4 {
                stat_tile(&mut cols[2], Icon::Upload, "Upload", format!("{speed:.1} MB/s"), ACCENT);
                stat_tile(&mut cols[3], Icon::Download, "Download", format!("{speed:.1} MB/s"), SUCCESS);
            } else {
                stat_tile(&mut cols[1], Icon::Bolt, "Throughput", format!("{speed:.1} MB/s"), ACCENT);
            }
        });

        ui.add_space(12.0);
        ui.label(RichText::new("Daemon log").font(sans(14.5)).color(SECONDARY).strong());
        ui.add(egui::TextEdit::singleline(&mut self.log_filter).hint_text("Filter logs…").desired_width(200.0));
        ui.add_space(6.0);
        card(ui, |ui| {
            let logs = self.snapshot.as_ref().map(|s| s.logs.clone()).unwrap_or_default();
            egui::ScrollArea::vertical().max_height(ui.available_height().max(180.0)).show(ui, |ui| {
                for line in logs.iter().rev() {
                    if !self.log_filter.is_empty() && !line.to_lowercase().contains(&self.log_filter.to_lowercase()) { continue; }
                    let (color, tag) = if line.contains("WARN") { (WARNING, "WARN") }
                        else if line.contains("ERROR") { (ERROR, "ERR") }
                        else if line.contains("complete") || line.contains("verified") { (SUCCESS, "OK") }
                        else { (ACCENT, "INFO") };
                    ui.horizontal(|ui| {
                        mono(ui, tag, 13.0, color);
                        mono(ui, elide(line, 140), 13.0, SECONDARY);
                    });
                }
            });
        });
    }

    // -----------------------------------------------------------------------
    // Settings
    // -----------------------------------------------------------------------
    fn settings(&mut self, ui: &mut egui::Ui, ctx: &egui::Context, compact: bool) {
        let status = self
            .snapshot
            .as_ref()
            .map(|s| s.status.clone())
            .unwrap_or(Value::Null);
        let exe = std::env::current_exe()
            .map(|p| p.display().to_string())
            .unwrap_or_else(|_| "unknown".to_string());

        card(ui, |ui| {
            ui.horizontal(|ui| {
                draw_icon(ui, Icon::Users, ACCENT);
                ui.label(RichText::new("Session").font(sans(14.5)).strong());
                ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                    pill(ui, "ISOLATED", SUCCESS, SUCCESS_TINT);
                });
            });
            ui.add_space(6.0);
            let profile = status.get("profile").and_then(Value::as_str).unwrap_or("default");
            let scope = status
                .get("owner_scope")
                .and_then(Value::as_str)
                .unwrap_or_else(|| status.get("device_id").and_then(Value::as_str).unwrap_or("—"));
            let trusted = trusted_ids(&status).len();
            for (label, value) in [
                ("Profile", profile.to_string()),
                ("Trusted devices", trusted.to_string()),
                (
                    "State",
                    status
                        .get("state_root")
                        .and_then(Value::as_str)
                        .unwrap_or("—")
                        .to_string(),
                ),
            ] {
                ui.horizontal(|ui| {
                    ui.label(RichText::new(label).font(sans(12.5)).color(SECONDARY));
                    ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                        ui.label(
                            RichText::new(elide(&value, if compact { 18 } else { 34 }))
                                .font(mono_id(11.0))
                                .color(TEXT),
                        )
                        .on_hover_text(value);
                    });
                });
            }
            ui.add_space(4.0);
            ui.label(RichText::new("Owner scope / device ID").font(sans(12.0)).color(SECONDARY));
            ui.horizontal(|ui| {
                full_id(ui, scope, TEXT);
                ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                    if ui.small_button("Copy").clicked() {
                        ctx.output_mut(|o| {
                            o.commands
                                .push(egui::OutputCommand::CopyText(scope.to_string()))
                        });
                        self.toast("Device ID copied");
                    }
                });
            });
            ui.add_space(6.0);
            ui.label(
                RichText::new(
                    "This session has its own identity, certificate, trusted devices, notifications and inbox. Other sessions cannot see it.",
                )
                .font(sans(11.5))
                .color(MUTED),
            );
        });

        ui.add_space(4.0);
        card(ui, |ui| {
            ui.horizontal(|ui| {
                draw_icon(ui, Icon::Settings, ACCENT);
                ui.label(RichText::new("Application").font(sans(14.5)).strong());
            });
            ui.add_space(6.0);
            for (label, value) in [
                ("Name", "Sethu".to_string()),
                ("Version", env!("CARGO_PKG_VERSION").to_string()),
                ("Executable", exe),
                ("Appearance", "Light · native macOS".to_string()),
                ("Scale", format!("{:.2}x", ctx.pixels_per_point())),
            ] {
                ui.horizontal(|ui| {
                    ui.label(RichText::new(label).font(sans(12.5)).color(SECONDARY));
                    ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                        mono(ui, value, 11.0, TEXT);
                    });
                });
            }
        });

        ui.add_space(4.0);
        card(ui, |ui| {
            ui.horizontal(|ui| {
                draw_icon(ui, Icon::Network, ACCENT);
                ui.label(RichText::new("Connection").font(sans(14.5)).strong());
            });
            ui.add_space(6.0);
            for (label, value) in [
                (
                    "Control socket",
                    status
                        .get("control_addr")
                        .and_then(Value::as_str)
                        .unwrap_or("127.0.0.1:9700")
                        .to_string(),
                ),
                (
                    "Signaling",
                    status
                        .get("signaling_url")
                        .and_then(Value::as_str)
                        .unwrap_or("—")
                        .to_string(),
                ),
                (
                    "UDP relay",
                    status
                        .get("relay")
                        .and_then(Value::as_str)
                        .unwrap_or("—")
                        .to_string(),
                ),
                (
                    "Device",
                    status
                        .get("device_id")
                        .and_then(Value::as_str)
                        .unwrap_or("—")
                        .to_string(),
                ),
                (
                    "Certificate SAN",
                    status
                        .get("cert_san")
                        .and_then(Value::as_str)
                        .unwrap_or("—")
                        .to_string(),
                ),
            ] {
                ui.horizontal(|ui| {
                    ui.label(RichText::new(label).font(sans(12.5)).color(SECONDARY));
                    ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                        let shown = elide(&value, if compact { 18 } else { 36 });
                        ui.label(RichText::new(shown).font(mono_id(11.0)).color(TEXT))
                            .on_hover_text(value);
                    });
                });
            }
        });

        ui.add_space(4.0);
        card(ui, |ui| {
            ui.horizontal(|ui| {
                draw_icon(ui, Icon::Retry, ACCENT);
                ui.label(RichText::new("Restart").font(sans(14.5)).strong());
            });
            ui.add_space(4.0);
            ui.label(
                RichText::new(
                    "Restart the Sethu window. The background daemon and peer connections stay live.",
                )
                .font(sans(12.0))
                .color(SECONDARY),
            );
            ui.add_space(8.0);
            if ui
                .add(
                    egui::Button::new(
                        RichText::new("Restart application")
                            .font(sans(13.0))
                            .color(Color32::WHITE)
                            .strong(),
                    )
                    .fill(ACCENT)
                    .min_size(egui::vec2(0.0, 34.0)),
                )
                .clicked()
            {
                self.toast("Restarting Sethu…");
                self.restart_pending = Some(Instant::now());
            }
        });
    }
}

fn stat_tile(ui: &mut egui::Ui, icon: Icon, label: &str, value: String, color: Color32) {
    card(ui, |ui| {
        ui.horizontal(|ui| {
            draw_icon(ui, icon, color);
            ui.label(RichText::new(label).font(sans(14.0)).color(SECONDARY));
        });
        ui.label(RichText::new(value).font(serif(24.0, color)).strong());
    });
}

fn format_bytes(bytes: f64) -> String {
    if bytes >= 1_000_000_000.0 {
        format!("{:.1} GB", bytes / 1_000_000_000.0)
    } else if bytes >= 1_000_000.0 {
        format!("{:.1} MB", bytes / 1_000_000.0)
    } else if bytes >= 1_000.0 {
        format!("{:.0} KB", bytes / 1_000.0)
    } else {
        format!("{bytes:.0} B")
    }
}

fn trusted_ids(status: &Value) -> HashSet<String> {
    status
        .get("trusted_peers")
        .and_then(Value::as_array)
        .map(|ids| ids.iter().filter_map(Value::as_str).map(str::to_string).collect())
        .unwrap_or_default()
}

fn local_ip(status: &Value) -> String {
    status
        .get("direct_addrs")
        .and_then(Value::as_array)
        .and_then(|a| a.iter().filter_map(Value::as_str).find(|s| !s.starts_with("127.")))
        .and_then(|s| s.split(':').next())
        .unwrap_or("127.0.0.1")
        .to_string()
}

trait ValueName {
    fn as_str_name(&self) -> Option<&str>;
}
impl ValueName for Value {
    fn as_str_name(&self) -> Option<&str> {
        self.get("name").and_then(Value::as_str)
    }
}

fn main() -> eframe::Result<()> {
    let profile = std::env::args()
        .position(|arg| arg == "--profile")
        .and_then(|i| std::env::args().nth(i + 1));
    if let Some(profile) = profile {
        std::env::set_var("SETHU_PROFILE", profile);
    }

    let options = eframe::NativeOptions {
        viewport: egui::ViewportBuilder::default()
            .with_inner_size([1180.0, 760.0])
            .with_min_inner_size([760.0, 560.0])
            .with_title("Sethu — device sync"),
        ..Default::default()
    };
    eframe::run_native("Sethu", options, Box::new(|cc| Ok(Box::new(App::new(cc)))))
}
