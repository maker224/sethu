//! In-memory ring buffer of structured daemon events for the GUI log tail.

use std::{
    collections::VecDeque,
    fmt::Debug,
    sync::{Arc, Mutex, OnceLock},
};
use tracing::{field::{Field, Visit}, Event, Subscriber};
use tracing_subscriber::{layer::Context, registry::LookupSpan, Layer};

const CAPACITY: usize = 500;

static RING: OnceLock<Arc<Mutex<VecDeque<String>>>> = OnceLock::new();

pub fn ring() -> Arc<Mutex<VecDeque<String>>> {
    RING.get_or_init(|| Arc::new(Mutex::new(VecDeque::with_capacity(CAPACITY))))
        .clone()
}

pub struct RingLayer;

struct FieldVisitor(String);

impl Visit for FieldVisitor {
    fn record_debug(&mut self, field: &Field, value: &dyn Debug) {
        self.0.push_str(&format!("{}={:?} ", field.name(), value));
    }

    fn record_str(&mut self, field: &Field, value: &str) {
        self.0.push_str(&format!("{}={} ", field.name(), value));
    }

    fn record_i64(&mut self, field: &Field, value: i64) {
        self.0.push_str(&format!("{}={} ", field.name(), value));
    }

    fn record_u64(&mut self, field: &Field, value: u64) {
        self.0.push_str(&format!("{}={} ", field.name(), value));
    }

    fn record_bool(&mut self, field: &Field, value: bool) {
        self.0.push_str(&format!("{}={} ", field.name(), value));
    }
}

impl<S> Layer<S> for RingLayer
where
    S: Subscriber + for<'a> LookupSpan<'a>,
{
    fn on_event(&self, event: &Event<'_>, _ctx: Context<'_, S>) {
        // Keep the GUI console focused on daemon-level telemetry, not QUIC's
        // per-packet trace stream.
        if *event.metadata().level() > tracing::Level::INFO {
            return;
        }
        let mut visitor = FieldVisitor(String::new());
        event.record(&mut visitor);
        let line = format!(
            "{} {} {}",
            event.metadata().level(),
            event.metadata().target(),
            visitor.0.trim_end()
        );
        if let Ok(mut buffer) = ring().lock() {
            if buffer.len() >= CAPACITY {
                buffer.pop_front();
            }
            buffer.push_back(line);
        }
    }
}

/// Return the most recent log lines, optionally filtered by substring.
pub fn tail(limit: usize, contains: Option<&str>) -> Vec<String> {
    let buffer = ring().lock().map(|b| b.clone()).unwrap_or_default();
    buffer
        .into_iter()
        .filter(|line| contains.map(|f| line.to_lowercase().contains(&f.to_lowercase())).unwrap_or(true))
        .rev()
        .take(limit)
        .collect::<Vec<_>>()
        .into_iter()
        .rev()
        .collect()
}
