# Sethu

**Sethu** is a lightweight, self-hostable device-to-device sync tool written in Rust.
It mirrors notifications (calls, messages, app alerts) between paired devices and
transfers files and folders of any size with resumable, checksum-verified chunks.

This repository contains a **working MVP skeleton**: the transport, pairing,
notification pipeline and transfer engine all run and are covered by end-to-end
smoke tests. Native OS notification hooks are deliberately kept as thin adapters
around a universal bridge file (see [Platform integration](#platform-integration)).

---

## Quick start

```bash
cd sethu
cargo build --release

# Terminal 1 (on a machine reachable by both devices; can be self-hosted):
./target/release/sethu-signaling \
  --ws 0.0.0.0:8787 --relay 0.0.0.0:8788 --public-host <your-server-ip>

# On each device (leave running):
./target/release/sethu daemon --signaling ws://<server>:8787

# On device A:
./target/release/sethu pair create     # prints a six-digit code

# On device B:
./target/release/sethu pair join 123456

# Check the link:
./target/release/sethu status

# Mirror a notification (same format native helpers use):
./target/release/sethu notify --app com.example.messages \
  --title "Alice" --body "Are you free?" --category message

# Send a file or an entire folder to every connected peer:
./target/release/sethu send /path/to/folder
```

Received notifications are appended to `~/.sethu/received.jsonl`.
Received files and folders land in `~/.sethu/inbox/`.
Run `sethu init` to print this device's id and state paths.

### Desktop GUI

A native egui window is available:

```bash
./target/release/sethu-ui
```

It shows the live notification feed, paired devices and transfers, and lets you
create/join a pairing code, send a file or folder with the native picker, and
inject a test notification. It polls the same local daemon the CLI uses, so it
can be closed and reopened without dropping peer connections. To point it at a
non-default daemon, set `SETHU_CONTROL_PORT`.

Local testing helpers:

```bash
./scripts/smoke.sh         # two local daemons, direct P2P path
./scripts/smoke-relay.sh   # forces the UDP relay fallback path
cargo test --workspace
```

---

## Installing the downloaded builds

### macOS

1. Open `Sethu-…-macos-*.dmg` and drag **Sethu.app** into `Applications`.
2. The build is ad-hoc signed. If macOS blocks it, right-click the app and choose
   **Open**, or run:

   ```bash
   xattr -dr com.apple.quarantine /Applications/Sethu.app
   ```

   Then launch it normally. The daemon and UI start together; the notification
   helper needs Accessibility permission (System Settings → Privacy & Security).

### Windows

1. Extract `Sethu-…-windows-x64.zip`.
2. Run `sethu-ui.exe` (it starts the daemon automatically). If SmartScreen warns,
   click **More info → Run anyway**.

### Linux

```bash
tar -xzf Sethu-…-linux-x64.tar.gz
./sethu daemon --signaling ws://your-server:8787 &
./sethu-ui
```

### Android

Install the APK, then grant notification access and set your computer's LAN IP
in the app.

## Architecture

```
                     +---------------------------+
                     |  sethu-signaling (tiny)   |
                     |  WebSocket rooms + UDP    |
                     |  relay (opaque datagrams) |
                     +------------+--------------+
                       introduce  |  relay fallback
              +------------------+------------------+
              |                                     |
     +--------+---------+                   +--------+---------+
     |  Device A        |   QUIC/TLS 1.3    |  Device B        |
     |  sethu daemon    |<=================>|  sethu daemon    |
     |  --------------  |   mutual certs    |  --------------  |
     |  notification    |                   |  notification    |
     |  bridge watcher  |                   |  bridge watcher  |
     |  transfer engine |                   |  transfer engine |
     +------------------+                   +------------------+
```

* **Control plane** — WebSocket "rooms" keyed by a six-digit code. The server
  learns each device's candidate UDP addresses and introduces the two peers.
  It never sees notification or file contents.
* **Data plane** — QUIC with TLS 1.3 and mutually authenticated self-signed
  certificates. Each device id is embedded in a `sethu:<id>` URI SAN; the peer
  id from pairing is checked during the `Hello` exchange. Direct LAN/NAT
  traversal candidates are tried first; if none work, QUIC packets are carried
  through the server's UDP relay via a local transparent UDP shim.
* **Application protocol** — compact `postcard` frames, each carried in one
  QUIC unidirectional stream. Messages: `Hello`, `Notifications`,
  `NotificationAck`, `FileOffer`, `FileAccept`, `FileChunk`, `FileDone`,
  `FileCancel`, `KeepAlive`.

### Crates

| Crate | Purpose |
|---|---|
| `sethu-core` | Platform-neutral identity, notification/transfer models, wire protocol, signaling messages. No async runtime or OS dependencies. |
| `sethu-signaling` | Rendezvous server + minimal UDP relay. Stateless, ~1 MB release binary. |
| `sethu-node` | The `sethu` daemon and CLI: QUIC, pairing, notification bridge, transfer engine, local control server. ~2 MB release binary. Release profile uses `opt-level="z"`, LTO and stripping. |

---

## Platform integration

The Rust core is identical on every OS. Native helpers only need to append one
JSON object per line to `~/.sethu/notifications.jsonl`:

```json
{"category":"message","app":"com.whatsapp","title":"Alice","body":"Hello","sender":"Alice"}
```

`category` is one of `call`, `message`, `app`, `system`, `other`. Missing fields
get defaults; `id` and `ts_ms` are generated if absent. The daemon polls the
file, deduplicates by id, mirrors events to peers and writes everything it
receives to `~/.sethu/received.jsonl`. The `sethu notify` command writes the
same format, so the whole pipeline can be tested without a native helper.

### Native notification capture

Sethu accepts notifications from any source that produces the same JSON lines.
Two ingestion paths are built into the daemon:

1. **Bridge file** — append lines to `~/.sethu/notifications.jsonl`.
2. **Helper command** — set `SETHU_NOTIFICATION_HELPER` to a command that prints
   one notification JSON object per line to stdout. The daemon starts it and
   broadcasts every line.
3. **HTTP endpoint** — mobile helpers can `POST` a notification JSON object to
   `http://<device-ip>:9702/notify`.

Ready-made helpers live under `native/`:

| Platform | Helper | Notes |
|---|---|---|
| Linux | `native/linux` (`sethu-bridge-linux`) | Real D-Bus `org.freedesktop.Notifications.Notify` listener. Set `SETHU_NOTIFICATION_HELPER` to its path. |
| macOS | `native/macos/SethuNotificationHelper.swift` | Built with `swiftc`; reads Notification Center accessibility elements. Needs Accessibility permission. Best effort — protected/system notifications may be unavailable. |
| Windows | `native/windows/notification-bridge.ps1` | Tails the NotificationsRuntime operational log. Enable it with `wevtutil sl Microsoft-Windows-NotificationsRuntime/Operational /e:true`. |
| Android | `native/android/` | `NotificationListenerService` with user consent; forwards every observed notification, including calls and messages, over the HTTP endpoint. Pairing requires the 6-digit room code and issues a token; all notifications, uploads and downloads are scoped to that token, so another user's data is never mixed. The app shows `ACCESS NEEDED` → `NOT PAIRED` → `SYNCING`, has a **Forget pairing and data** option, and supports two-way file transfer. |
| iOS | `native/ios/SethuNotificationService.swift` | Notification Service Extension. Limited by iOS to notifications owned by its own app. |

All helpers emit the same fields: `category` (`call`, `message`, `app`, `system`,
`other`), `app`, `title`, `body`, and optional `sender`. No category is filtered
out by the sync pipeline — every event that reaches the daemon is mirrored.

Suggested native adapters:

| Platform | Integration point |
|---|---|
| **macOS** | A small Swift helper observing `UNUserNotificationCenter`; Shortcuts/Automator can also write bridge lines. Caller id for telephony needs the appropriate entitlement. |
| **Windows** | A WinRT toast-notification listener writing bridge lines. |
| **Linux** | A D-Bus monitor on `org.freedesktop.Notifications`. |
| **Android** | A `NotificationListenerService` (with user consent) can observe all notifications, including messaging and call apps, and write bridge lines. This is the richest supported source. |
| **iOS** | A Notification Service Extension only sees notifications targeted at its own app. System-wide notification/call capture is not permitted by iOS; only app-owned events can be synced. |

An earlier version of this idea assumed full call interception on every OS.
That is not possible on sandboxed platforms; Sethu mirrors what the OS allows
and preserves the original payload in `raw` for future interpretation.

---

## File and folder transfer

* A manifest records relative paths, sizes, directory markers and per-file CRC32.
* Data is streamed in 256 KiB chunks, each on its own QUIC stream, so transfer
  memory stays bounded regardless of file size.
* The receiver pre-sizes files, writes chunks at explicit offsets and persists
  progress to `~/.sethu/progress/<peer>_<transfer>.json`. Rerunning a transfer
  resumes from the recorded offset.
* After `FileDone`, the receiver recomputes the CRC32 of the concatenated file
  contents and compares it with the sender's value.
* Manifest paths are validated: absolute paths, `..` components, backslashes and
  symlinks are rejected to prevent path traversal.

---

## Session isolation

Each Sethu session is a separate profile with its own device identity, TLS
certificate, trusted-device list, notifications, transfer history and inbox.
Another person running the app under a different profile (or OS user) cannot
see this session's data.

```bash
# Default profile
sethu daemon --signaling ws://server:8787
sethu-ui

# An isolated profile (separate ~/.sethu/profiles/<name>)
sethu --profile alice daemon --signaling ws://server:8787
sethu-ui --profile alice
```

`SETHU_PROFILE` and `SETHU_HOME` are also honoured directly. The active profile,
owner scope and state path are shown under **Settings → Session**. All stored
records carry the owner scope of the session that received them, and the UI only
shows records matching the current scope and currently trusted devices.

## Data ownership and trust

Pairing alone does not give another device access to your content. In **Machines**,
a peer is shown as **OTHER PERSON** until you choose **Trust as my device**. Only
trusted peers may push notifications or send files; untrusted offers are rejected
and their events are dropped.

Each device stores data in its own state directory (`~/.sethu` by default, or
`SETHU_HOME`). Received notifications and transfer history are tagged with the
source device and an owner scope, and the UI only shows records from currently
trusted devices that belong to this device's scope. Incoming files are stored
under `inbox/<peer-id>/`, so one person's files never mix with another's.
**Forget** removes a peer together with its notifications, history and inbox data.

Use `Untrust` to hide a device's data without disconnecting it, and `Forget` to
remove it and its data entirely.

## Security notes

* QUIC provides TLS 1.3 encryption in both direct and relayed modes; the relay
  only forwards encrypted UDP datagrams.
* Self-signed certificates are generated once per device and pinned by device id
  during pairing. Unexpected peers are rejected.
* The signaling server can see device ids, names, IP addresses and connection
  timing, but not payloads. For higher privacy, self-host it on your own network.
* This is an MVP, not a hardened security product. In particular, the pairing
  code is short and the signaling channel is unauthenticated; add a PAKE or
  out-of-band fingerprint confirmation before production use.

---

## Configuration

Environment variables:

| Variable | Meaning |
|---|---|
| `SETHU_HOME` | State directory (default `~/.sethu`). Useful for running multiple instances. |
| `SETHU_CONTROL_PORT` | Local CLI control port (default `9700`). |
| `SETHU_NAME` | Device display name (default: hostname). |
| `SETHU_RELAY_ONLY` | Set to `1` to skip direct candidates and force relay (useful for testing). |
| `RUST_LOG` / `--log` | Logging filter. |

Server flags: `--ws`, `--relay`, `--public-host`.

---

## Current limitations / roadmap

* Notification capture is file-bridge based; native OS adapters are scaffolding,
  not full implementations yet.
* No STUN-based public address discovery: two devices on different networks will
  use the relay instead of attempting NAT hole punching.
* One active room per daemon at a time; transfers are auto-accepted into `inbox`.
* No GUI yet — everything is CLI + JSONL files.
* iOS cannot provide system-wide notification/call access.
* Future work: STUN/ICE candidates, multi-peer rooms, transfer acknowledgement
  UX, PAKE pairing confirmation, native helpers, desktop/mobile UI.

---

## License

MIT
