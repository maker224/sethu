# Sethu Continuity Surfaces — Architecture Proposal

Branch: `feature/sethu-continuity-redesign`

Sethu keeps the official `kdeconnect.*` protocol v8 transport, discovery,
pairing and fallback packets. Everything user-facing is being reorganized from
a flat plugin list into **4 Continuity Surfaces** (Bridge, Drop, Remote, Feed).
Two Sethu ends advertise custom packet types in identity capabilities; when a
peer advertises them, Sethu uses `sethu.*` packets for richer state and falls
back to `kdeconnect.*` for third-party KDE Connect peers.

## 1. `sethu.*` Packet Extensions

All packets are normal newline-delimited JSON packets over the existing
pinned TLS link. Bodies may carry unknown fields; receivers must ignore
unknown fields. New capability types are advertised in
`incomingCapabilities`/`outgoingCapabilities` automatically through plugin
descriptors (Swift) and `DeviceIdentity` (Android).

| Packet | Direction | Body | Purpose / fallback |
|---|---|---|---|
| `sethu.pasteboard.history` | bidirectional | `{id, kind: "text"\|"link"\|"code"\|"otp", text, timestamp}` | Adds one item to the 20-item Clipboard Timeline. Standard `kdeconnect.clipboard` / `clipboard.connect` still synchronizes the live clipboard. |
| `sethu.pasteboard.clear` | bidirectional | `{id?, before?}` | Future: remove one/all clipboard items. Not sent in first slice. |
| `sethu.otp` | bidirectional | `{code, source, expiresInSec}` | Transient OTP HUD event from a detected SMS/notification code. Receiver shows `Copy & Paste <code>`; copied clipboard auto-clears after 60s. |
| `sethu.context.activeApp` | macOS → Android | `{appName, bundleId?, context: "desktop"\|"media"\|"presentation"\|"code", timestamp}` | Drives the Adaptive Studio Remote surface morphing. Fallback: Desktop / Browser remote. |
| `sethu.vault.sync` | bidirectional | `{folderId, path, filename, size, mtime, chunk?}` | Future Drop Folder / chunked resumable vault sync; payload side-channel still uses `kdeconnect.share.request` for files. |
| `sethu.automation.event` | bidirectional | `{rule: "dnd"\|"callMute"\|"proximityLock"\|"stepAway", active, timestamp}` | Future Context Rules two-way automation state (DND sync, call mute, proximity/Step Away lock). |
| `sethu.bridge.metrics` | bidirectional | `{latencyMs, throughputMbps, batteryMac, batteryAndroid, signal, timestamp}` | Future Spatial Bridge Card live telemetry (also read from existing battery/connectivity plus ping RTT first). |

Compatibility rule: official KDE Connect peers never see required `sethu.*`
packets; Sethu checks `peerCapabilities.incoming` before sending custom state.
Standard clipboard, notifications, files, media, input, SMS/contact/SFTP/run
command traffic remains operational as fallback.

## 2. Navigation Architecture

### macOS — Menu Bar Popover + Flagship Window

- Primary daily entry: `NSStatusItem` popover with Bridge summary (spatial
  link/beam metrics, battery rings), quick Drop Shelf, latest Clipboard/OTP
  items, and quick Remote actions.
- Full window sidebar becomes 4 continuity surfaces:
  1. **Bridge** — ambient spatial link cards, Context Rules, device pairing.
  2. **Drop** — floating Drop Shelf + persistent Vault with live preview,
     speed graph, pause/resume/cancel, synced Drop Folder.
  3. **Remote** — Mac-side context status + active-app bridge; incoming remote
     input controls and Action Deck editor.
  4. **Feed** — grouped Focus Feed (notifications), Clipboard Timeline and
     OTP history, quick-reply threads, silence-app controls.
- Settings / Permissions / Onboarding / Help move under a gear in the window
  footer; the existing transparent frosted header scrim remains.

### Android — Frosted 4-Tab Bottom Bar

1. **Bridge** — Spatial Bridge Card (devices linked by animated beam, latency,
   throughput, battery rings, signal), pairing, Context Rules, Step Away tile.
2. **Drop** — Quick Share Sheet + Transfer Vault with speed/progress/preview,
   synced Drop Folder status.
3. **Remote** — one Adaptive Studio Remote surface that morphs by macOS active
   context: Desktop/Browser (trackpad + keyboard + scroll/tab), Media (blurred
   album-art deck + scrubber/volume/output), Presentation (slide timer + laser
   pad), Code (Action Deck icon grid + streaming output sheets).
4. **Feed** — grouped notification cards with quick replies and inline images,
   Clipboard Timeline (last 20) and OTP HUD.
- Also planned: Android Quick Settings Tile (`TileService`) and Home Screen
  AppWidget for Bridge/Step Away.

## 3. Phased Implementation Plan

1. **Foundation + Smart Pasteboard & OTP HUD** (implemented in this branch
   slice): `sethu.pasteboard.history`, `sethu.otp`, persisted 20-item timeline
   on macOS + Android, macOS frosted Clipboard Timeline view + transient OTP
   HUD pill with 60s clipboard auto-clear, Android Clipboard Timeline card +
   OTP dialog/HUD. Keeps standard clipboard sync.
2. **Adaptive Studio Remote** (implemented in Slice 2):
   `sethu.context.activeApp` from macOS active application classification
   (`media` / `presentation` / `code` / `desktop`) with 300ms debounce;
   Android Remote tab with Auto/Trackpad/Media/Presenter/Actions segmented
   override, animated mode morphing, glass trackpad + quick keys, media deck,
   presenter timer/laser pad, Action Deck 2-column tiles, and live streaming
   output bottom sheet (Copy / Re-run / Cancel via `sethu.runcommand.cancel`).
3. **Live Drop & Vault** (implemented in Slice 3 core):
   macOS Drop Shelf window + drag/drop, Vault Quick Look/thumbnails/retry;
   live speed sparkline + MB/s/ETA; pause/resume/cancel transfer jobs kept on
   the open payload socket; persisted resume metadata in `~/.sethu/progress`
   (macOS) / app prefs (Android); Android Active Transfer cards + inline
   image/PDF/text/APK viewer + Share Sheet; `sethu.vault.sync` manifest/delta/
   delete/ack models, conflict naming, traversal/symlink validation and delta
   reconciliation. Folder watcher background loop is the next wiring slice.
4. **Bridge & Context Rules**: Spatial Bridge Card metrics/animation, DND,
   call mute, proximity/Step Away lock (`sethu.bridge.metrics`,
   `sethu.automation.event`).
5. **Grouped Focus Feed**: app-grouped notification cards, image previews,
   quick-reply threads, silence-app-on-Mac, OTP interception from SMS.
6. **Platform polish**: macOS `NSStatusItem` popover, Android Quick Settings
   Tile + Home Screen Widget, final navigation replacement and visual QA.
