# Sethu Continuity Surfaces — Architecture Proposal

Branch: `feature/sethu-continuity-redesign`

Sethu uses its own `sethu.*` protocol v8 transport, discovery, pairing and
service channels. Everything user-facing is organized into **4 Continuity
Surfaces** (Bridge, Drop, Remote, Feed) plus the Sethu service catalog. Both
ends advertise service-scoped Sethu packet types in identity capabilities;
richer continuity extensions are negotiated on top of the Sethu core channels.

## 1. `sethu.*` Packet Extensions

All packets are normal newline-delimited JSON packets over the existing
pinned TLS link. Bodies may carry unknown fields; receivers must ignore
unknown fields. New capability types are advertised in
`incomingCapabilities`/`outgoingCapabilities` automatically through plugin
descriptors (Swift) and `DeviceIdentity` (Android).

| Packet | Direction | Body | Purpose / fallback |
|---|---|---|---|
| `sethu.pasteboard.history` | bidirectional | `{id, kind: "text"\|"link"\|"code"\|"otp", text, timestamp}` | Adds one item to the 20-item Clipboard Timeline. Standard `sethu.clipboard.sync` / `clipboard.connect` still synchronizes the live clipboard. |
| `sethu.pasteboard.clear` | bidirectional | `{id?, before?}` | Future: remove one/all clipboard items. Not sent in first slice. |
| `sethu.otp` | bidirectional | `{code, source, expiresInSec}` | Transient OTP HUD event from a detected SMS/notification code. Receiver shows `Copy & Paste <code>`; copied clipboard auto-clears after 60s. |
| `sethu.context.activeApp` | macOS → Android | `{appName, bundleId?, context: "desktop"\|"media"\|"presentation"\|"code", timestamp}` | Drives the Adaptive Studio Remote surface morphing. Fallback: Desktop / Browser remote. |
| `sethu.vault.sync` | bidirectional | `{folderId, path, filename, size, mtime, chunk?}` | Future Drop Folder / chunked resumable vault sync; payload side-channel still uses `sethu.vault.share.request` for files. |
| `sethu.automation.event` | bidirectional | `{rule: "dnd"\|"callMute"\|"proximityLock"\|"stepAway", active, timestampMs, enabled?, graceSeconds?}` | Context Rules state and opt-in configuration: DND mirroring, call auto-mute, one-tap Step Away lock, LAN-drop grace auto-lock. `enabled`/`graceSeconds` appear only on rule-config events; state events omit them. Standard `sethu.people.telephony` remains the non-Sethu call fallback. |
| `sethu.bridge.metrics` | bidirectional | `{macBattery, macCharging, androidBattery, androidCharging, signalLevel, dndActive, latencyMs, throughputMbps, timestampMs, echoTimestampMs}` | Spatial Bridge heartbeat every 5s plus immediate RTT echo replies. Receiver merges both ends' battery, signal, DND, throughput and measured round-trip latency. |
| `sethu.notification.media` | bidirectional | `{notificationId, appName, mime: "image/jpeg", timestampMs}` + payload side-channel | Compressed notification thumbnail (JPEG/PNG, max 256 KiB). Sent only when both peers advertise the capability; standard `sethu.feed.notification` remains the baseline transport and carries the notification itself. Receiver validates size/signature, stores in the LRU thumbnail cache and publishes it to the Focus Feed. |
| `sethu.service.state` | bidirectional | `{services: {"link":"native", "vitals":"native", ...}, timestampMs}` | Sethu service directory exchanged after pairing. Advertises all eight Sethu-owned services (`link`, `vitals`, `clipboard`, `vault`, `feed`, `people`, `studio`, `sentinel`) as Sethu-native channels. Legacy Sethu peers never receive it; their capabilities are mapped into the same Sethu service model as compatibility fallback. |

Compatibility rule: every service has a Sethu core channel fallback (for
example `sethu.link.ping`, `sethu.vault.share.request`, `sethu.feed.notification`).
Sethu checks `peerCapabilities.incoming` before sending richer continuity
extensions; older Sethu peers can still operate through the core service
channels without any external protocol namespace.

## 1.5 Sethu Service Catalog (Slice 7)

Every core channel is grouped into one of Sethu's eight first-class services.
All packet types are Sethu-owned (`sethu.<service>.<action>`); richer
continuity extensions are layered on the same Sethu envelope. UI, capability
negotiation, settings and diagnostics speak Sethu service language end to end.
Shared catalog implementations: `Sources/KDCPlugins/SethuServices.swift` and
`Android/.../SethuServicesSupport.java`.

| Sethu service | Surface | Core service channels mapped | Sethu continuity channels | Sethu core fallback |
|---|---|---|---|---|
| **Sethu Link** | Bridge | `sethu.link.ping` | `sethu.service.state` | `sethu.link.ping` |
| **Sethu Vitals** | Bridge | `sethu.vitals.battery*`, `sethu.vitals.connectivity*`, keep-awake | `sethu.bridge.metrics` | battery / connectivity / keep-awake |
| **Sethu Clipboard** | Bridge | `sethu.clipboard.sync`, `sethu.clipboard.connect` | `sethu.pasteboard.history`, `sethu.otp` | clipboard sync / connect |
| **Sethu Vault** | Drop | `sethu.vault.share.request*`, `sethu.vault.sftp*` | `sethu.vault.sync` | share / sftp |
| **Sethu Feed** | Feed | `sethu.feed.notification*`, `sethu.feed.sms*` | `sethu.notification.media`, `sethu.otp` | notification / SMS |
| **Sethu People** | Feed | `sethu.people.contacts*`, `sethu.people.telephony*`, call audio | `sethu.automation.event` | contacts / telephony |
| **Sethu Studio** | Remote | `sethu.studio.mpris*`, `systemvolume*`, `mousepad*`, `presenter`, `digitizer*`, `runcommand*` | `sethu.context.activeApp`, `sethu.runcommand.cancel` | media / volume / input / actions |
| **Sethu Sentinel** | Safety | `sethu.sentinel.findmyphone.request`, `sethu.sentinel.lock*` | `sethu.automation.event`, `sethu.bridge.metrics` | find phone / lock |

Resolution modes:
- **Sethu native** — the peer advertises the service's Sethu-native packet(s)
  or announced the service in `sethu.service.state`.
- **Compatible** — peer only advertises the service's Sethu core channels; the
  service works through the silent Sethu core fallback.
- **Disabled** — the user turned that Sethu service off on the device.
- **Unavailable** — the peer advertises neither native nor fallback channels.

`SethuServicePlugin` (macOS) and `SethuCore` (Android) exchange the
`sethu.service.state` directory after pairing only with peers that advertise
the capability. The macOS device page replaces raw plugin toggles with a
Sethu Services card grid (per-service enable/disable, mode badges, expandable
architecture/safety details); Android device cards replace raw plugin action
buttons with a two-column Sethu Services grid and detail dialogs, while
Settings lists permissions by Sethu service and documents the catalog.

## 2. Navigation Architecture

### macOS — Menu Bar Popover + Flagship Window

- Primary daily entry: native `NSStatusItem` template icon with live link /
  transfer / unread state and menu-bar drag-and-drop, opening a 340px frosted
  `NSPopover` with Bridge header metrics, OTP/Pasteboard priority strip,
  active transfer bar, recent Focus Feed quick actions and quick Remote/window
  controls. Closing the main window keeps the daemon and popover running.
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

### Android — Frosted Bottom Bar + System Surfaces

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
5. **Settings** — theme, permissions, tile action selection, and Help & About.
- **Quick Settings Tile** (`SethuTileService`): live ACTIVE/INACTIVE state with
  Mac subtitle, configurable single-tap action (Push Clipboard, Step Away,
  Open File Drop), long-press Bridge preferences target.
- **Home Screen Widget** (`SethuWidgetProvider`): theme-aware frosted 2x2 and
  4x2 layouts with peer status, last seen, transfer/metrics line and quick
  actions (Clipboard, File, Step Away, plus Remote in 4x2), reactively updated
  without periodic polling.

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
4. **Bridge & Context Rules** (implemented in Slice 4):
   - **Spatial Bridge live telemetry** (`sethu.bridge.metrics`): 5s
     heartbeats with battery/charging, cellular signal, local DND, live
     throughput and RTT measured via immediate echo replies; graceful
     fallback to standard battery/connectivity packets for non-Sethu peers.
   - **macOS Bridge home header** (`Sources/App/BridgeViews.swift`): animated
     frosted signal beam between Mac/Android silhouettes, link health
     (`Direct LAN • TLS 1.2`), RTT/throughput using `monospacedDigit`,
     battery/signal readout, and quick-action pills (Ring Phone, Step Away,
     Push Clipboard, Send File, Refresh). Menu bar also shows the link summary
     and Step Away action when opted in.
   - **Android Spatial Bridge surface** (Bridge tab): custom animated beam
     canvas, link status/health pill, monospaced RTT/throughput/battery/signal,
     quick-action strip (Ring Phone, Step Away, Push Clipboard, Send File, Open
     Remote), followed by the existing connect/pair/device controls.
   - **Context Rules card** on both platforms: individual opt-in toggles, all
     off by default for DND mirroring, call auto-mute, Step Away lock and
     LAN-drop auto-lock, plus a 15/20/30s LAN grace picker. Rule toggles sync
     over `sethu.automation.event` (`enabled`/`graceSeconds`).
   - **Focus / DND mirroring**: Android polls the system interruption filter
     and reports changes; macOS polls its Focus assertion file
     (`~/Library/DoNotDisturb/DB/Assertions.json`) and reports changes.
     While either side is in DND and the opt-in rule is on, notification
     mirroring is suppressed (banners already shown are withdrawn; the Feed
     history still receives the item).
   - **Auto-mute on incoming call**: Android sends `callMute` state from its
     call-state tracker (plus standard `sethu.people.telephony`). When opted in,
     macOS pauses media only if it was playing and mutes the default audio
     output only if it was unmuted. On call end it restores that exact prior
     state — already-paused media stays paused and already-muted audio stays
     muted. The legacy `PauseMusicPlugin` yields when the opt-in rule owns the
     call journey.
   - **Step Away**: one-tap button on Android or macOS (plus menu bar) locks
     the Mac via the existing Accessibility-gated screen locker, pauses media
     if playing, pauses notification mirroring and clears once the Mac is
     unlocked. If the lock cannot engage (e.g. Accessibility not granted), the
     attempt is logged and immediately rolled back.
   - **LAN-drop auto-lock**: opt-in; when the paired Android link drops, a
     configurable 15–30s grace timer is armed. Reconnect cancels it with an
     activity log entry; expiry triggers the same Step Away lock path.
   - **Diagnostics**: every rule change, suppression, call action, Step Away
     transition and grace timer decision is published as
     `automationLog`/`automationRuntimeUpdated`, stored in per-device plugin
     state and shown in the Context Rules card activity list (macOS) or the
     Bridge card automation activity feed (Android events log).
5. **Grouped Focus Feed** (implemented in Slice 5):
   - **Models/grouping** (`Sources/KDCPlugins/FocusFeedModels.swift`,
     `Android/.../FeedStoreSupport.java`): categories (`All`/`Messages`/
     `Calls`/`Apps`/`System`), app + sender/conversation group keys, search
     across titles/senders/bodies, unread counts and active vs silenced
     sections. Rapid grouping/search/silence logic is shared pure code tested
     on both platforms.
   - **macOS Focus Feed** (`Sources/App/FocusFeedView.swift`): sidebar surface
     with frosted filter pills, instant search, spring-expanded app/
     conversation cards, unread count pills, inline conversation threads and
     reply bars, optimistic `sending` → `sent`/`failed` status, inline media
     thumbnails with click-to-expand Quick Look, per-card Dismiss, group Clear
     and Clear Feed. Dismissing sends `sethu.feed.notification.request` with
     `cancel` back to Android; clearing a group syncs every notification.
   - **Per-app Silence on Mac**: bell toggle on each group header persists the
     app in `SilencedAppsStore` (`sethu.feed.silencedApps` in macOS
     UserDefaults). Gated apps no longer present macOS banners and move into a
     collapsible Silenced section; Android continues delivering normally.
     Toggling silence withdraws already-presented banners.
   - **Inline media previews**: Android captures `Notification.EXTRA_PICTURE`,
     downscales to ≤320px and compresses to JPEG ≤96 KiB, keeps an in-memory
     LRU (`FeedStoreSupport.ThumbnailLru`), then streams it over the encrypted
     payload side-channel as `sethu.notification.media` when the Mac advertises
     the capability. macOS validates size/JPEG/PNG magic, stores in
     `~/.sethu/feed/thumbnails` with LRU count/byte caps and shows the preview
     inside the expanded card.
   - **Android Feed tab**: bottom bar is now `Bridge`, `Drop`, `Remote`,
     `Feed`, `Settings` (`Help & About` moved under Settings, tab migration
     `tab_v3_feed`). The Feed tab renders grouped app/conversation stacks with
     category pills, search, spring expansion, captured local thumbnails,
     incoming Mac notification threads, optimistic inline replies, per-item
     Dismiss and group Clear; clearing/dismissing sends the cancel request to
     the Mac.
   - **History/thumbnail cache + purge**: `FocusFeedStore` (`~/.sethu/feed`)
     caps notification history at 200, replies at 40 per notification and
     thumbnails at 48 items / 6 MiB with access-tick LRU eviction, all
     `0700`/`0600`. Android persists feed history in private SharedPreferences
     (200 cap) and keeps thumbnails in an LRU. Forget Device / Unpair All /
     Reset All Data / Clear Feed purge cached notifications, replies, and
     thumbnails from disk; Android unpair purges that peer's feed entries and
     thumbnail LRU.
   - **Focus / DND respect**: notifications arriving while DND/Step Away
     suppression is active still enter the Feed, increment a queued counter
     and surface a compact "arrived quietly while Focus was active" summary
     badge once Focus ends on both platforms. OTP interception still feeds the
     existing OTP HUD.
6. **System Surfaces** (implemented in Slice 6):
   - **macOS native `NSStatusItem` popover** (`Sources/App/MenuBarPopover.swift`,
     `SethuApp.swift`, `SystemSurfaceModels.swift`): template monochrome status
     icon with live connected dot, unread badge, Focus ring and determinate
     transfer progress ring. A transparent drag-and-drop overlay on the status
     item accepts files/folders/images and routes them through
     `MenuBarDropRouter` (folder flattening, dedupe, 20-file cap) into the
     existing Live Drop engine, and clicking toggles a 340px frosted
     `NSPopover`. The popover projects a testable view model:
     device header (name, battery in tabular digits, `Direct LAN • TLS 1.2` /
     fallback transport, RTT/throughput), quick icon actions (Ring Phone,
     Step Away, Push Clipboard, Open Full Window, Settings), priority strip
     (unexpired OTP Copy & Paste pill pinned above the latest 3 Pasteboard
     Timeline items with one-tap Copy/Push), active transfer bar (progress,
     speed, Pause/Resume/Cancel) or idle drop target, and top 3 unread Focus
     Feed groups with quick dismiss and inline optimistic reply. The main
     window is retained (`isReleasedWhenClosed=false`, `SystemWindowRegistry`)
     so closing it leaves the daemon/menu bar running; popover actions
     reopen the full window or jump to Settings/Feed via `sidebarRouteRequest`.
   - **Android Quick Settings Tile** (`SethuTileService`): registered tile
     with monochrome vector icon, `STATE_ACTIVE` + Mac name subtitle while
     paired/online and `STATE_INACTIVE` (`Disconnected` / `Pair to connect`)
     otherwise, driven by `SethuCore` listener updates. Single tap runs the
     Settings-selected action (`Push Clipboard to Mac` default, `Step Away /
     Lock Mac`, or `Open File Drop`); long-press uses the
     `QS_TILE_PREFERENCES` target on `MainActivity` to open the Bridge tab.
     Clipboard taps use the last clipboard captured while MainActivity was
     foregrounded due to Android 10+ background clipboard restrictions.
   - **Android home screen widget** (`SethuWidgetProvider`): frosted rounded
     2x2 compact and 4x2 expanded layouts (width-breakpoint chosen), theme-
     aware light/dark backgrounds, Mac name + `Online on LAN`/`Offline` +
     last-seen age, metric/transfer line, and quick actions Push Clipboard,
     Send File, Step Away plus Remote in expanded layout. `updatePeriodMillis`
     is 0 (no polling); `SethuCore.notifyChanged()` pushes a throttled state
     signature through `SystemSurfacesSupport.WidgetState` JSON and only
     broadcasts/updates when connection, transfer, battery or bridge metrics
     actually change.
   - **Unit tests**: `SystemSurfaceTests` (macOS projection OTP priority,
     expired OTP fallback, pasteboard/unread caps, transfer surface, drag-drop
     routing) and `SystemSurfacesSupportTest` (tile transitions/action
     normalization, widget serialization, snapshot bridge/transfer projection,
     last-seen formatting).

7. **Sethu Services redesign** (implemented in Slice 7):
   - Shared 8-service catalog (`link`, `vitals`, `clipboard`, `vault`,
     `feed`, `people`, `studio`, `sentinel`) covers all 22 legacy
     Sethu plugin IDs with unique ownership.
   - `sethu.service.state` directory plugin on macOS (`SethuServicePlugin`)
     and Android (`SethuCore`) exchanges native service announcements after
     pairing only with capable peers; legacy peers never see the packet.
   - Resolution supports Sethu-native, compatible fallback, disabled and
     unavailable modes with optional remote directory elevation.
   - macOS `SethuServicesView` replaces the raw "Plugins for this device"
     list with expandable service cards (enable/disable, mode badges,
     channel counts, safety notes) and renames panels to Sethu Vault / Feed /
     People / Studio / Sentinel.
   - Android `DeviceCard` is rebuilt around a compact two-column Sethu
     Services grid with mode badges and detail dialogs, removing raw
     ping/clipboard/ring/test-notification/share/mousepad/presenter controls;
     drawing canvas stays as Sethu Studio; Settings exposes Sethu Service
     Permissions, Tile action and the full service catalog.
   - Tests verify complete plugin coverage/mapping, native/fallback/disabled/
     unavailable resolution, remote announcement elevation and announcement
     serialization on both platforms.

