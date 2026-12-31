# Changelog

All notable changes to Sethu are documented here.

## [1.3.3] - 2026-12-31

- **Release pipeline:** added `version.json` as the single source of truth (synced to macOS project/Info.plist inputs, Windows csproj/assembly manifest/installer, and read directly by Android Gradle); universal macOS DMG + updater ZIP with Developer ID/hardened-runtime/notarization automation; per-user Windows MSI via wixl and Inno Setup EXE with Start Menu shortcut, optional launch-at-login and config-preserving/purge uninstall options; R8-minified release APK + AAB with keep rules; `release-manifest.json` with SHA-256 checksums consumed by the macOS/Windows in-app updaters; tag-driven `release.yml` (tests → parallel builds → checksums/manifest → draft GitHub Release).
- **Android UI polish:** System Surfaces 2x2 uniform 48dp/14dp tile grid with short labels; all primary/secondary buttons standardized to 48dp min height + 14dp corners + balanced padding; Drop actions reorganized (full-width Send text / link + equal Choose file/Send clipboard row); relay URL input weight(1) with compact 104dp min-width Save relay button.
- **Permission toggles:** replaced 8 stacked permission buttons with hairline-separated Switch rows (Notification Access, Background Sync, Call Sync & Caller ID, SMS Sync, Contacts Sync, Lock Screen Accessibility, Device Admin Lock, Full Storage SFTP) with live granted state and permission/settings intents; refresh on ON_RESUME.
- **Copy cleanup:** System Surfaces subtitle shortened; Remote Sync single concise description + self-hosting moved to Help; Drop Handoff/Pasteboard/Received descriptions trimmed and Received uses "Saved to Sethu Downloads".
- **Bottom nav:** 72dp bar with 8dp vertical padding, navigation-bar inset clearance, persisted Show Bottom Bar Labels toggle (default ON) under Settings → Navigation with icon-only centered mode when OFF.
- **Tests:** Android **111/111** JVM (new grid label test) + lint 0 errors; macOS 267/267, Windows 40/40 retained.
- **Version:** macOS 1.3.3 build 40 / Android 1.3.3 versionCode 40 / Windows 1.3.3.40; fingerprint `5b2e30f56cc352760069`.

## [1.3.2] - 2026-12-31

- **Light theme across all formats:** extended the Android Light theme to macOS (`Preferences → Appearance → Light`, Aqua appearance, daylight backdrop, white cards/ink text/blue default accent, light shadows/borders) and Windows (`Settings → Theme → Light`, Avalonia light theme variant, daylight gradient resources, light Fluent controls/brand accents). Legacy `light`/`daylight` prefs map to Light on all platforms.
- **Tests:** macOS **267/267** XCTest (PersistenceTests expanded for 8 themes + Light); Android **110/110** JVM + lint 0 errors; Windows App builds cleanly.
- **Version:** macOS 1.3.2 build 39 / Android 1.3.2 versionCode 39 / Windows 1.3.2.39; fingerprint `db1d213cb412dda84f1a`.

## [1.3.1] - 2026-12-31

- **Android Light theme:** added `Light` ("Clean daylight clarity") to Settings → Appearance — `#F4F6FB` background, white cards, `#101828` ink text, `#5B677A` muted, `#2563EB` blue accent, `#4F46E5` secondary; automatic dark system-bar icons, daylight-aware backdrop glows and bordered Light swatch. Legacy `light`/`daylight` prefs map to Light; ThemeSupport tests updated for 8 themes and light contrast.
- **Tests:** Android **110/110** JVM tests + lint 0 errors; macOS **267/267** retained.
- **Version:** macOS 1.3.1 build 38 / Android 1.3.1 versionCode 38 / Windows 1.3.1.38; fingerprint `a05643fa2b614f8ec4c6`.

## [1.3.0] - 2026-12-31

- **Android UI redesigned from scratch (1.3.0):** new top app bar with custom Sethu gradient brand mark + icon History/Refresh actions; new 5-item bottom nav with vector icons, active capsule highlight and page transitions; layered theme-driven ink backdrop with accent glows; modern gradient surfaces, 24–30 pt radii, typography scale, hero page headers, gradient primary buttons and soft secondary buttons; redesigned Bridge hero/rules, Drop/Remote hero cards, service tiles and inputs. All Sethu protocol/services/permissions/theme catalogue behavior retained.
- **Toolchain:** Android Studio 2026.2 project + Gradle wrapper; debug/release compilation and lint clean.
- **Tests:** Android **110/110** JVM tests, lint 0 errors; macOS **267/267** XCTest retained.
- **Version:** macOS 1.3.0 build 37 / Android 1.3.0 versionCode 37 / Windows 1.3.0.37; fingerprint `cea0baf262fdd24270ca`.

## [1.2.6] - 2026-12-31

- **Shortcuts live in Help:** removed the duplicate `Shortcuts` section and `shortcutRow` helper from the macOS sidebar; Help → Shortcuts is now the single home for Settings (⌘,), Refresh devices (⇧⌘R), Ping selected device (⇧⌘P), Ring/Lock quick actions and Send file/text guidance.
- **Sidebar flow:** sidebar now shows `Devices`, `Library`, then the compact scrollable `Add device by IP` / `Manual endpoints` section directly below; native titlebar safe area and no-clipping flow retained.
- **Tests:** macOS **267/267** XCTest; Android **110/110** JVM + lint 0 errors.
- **Version:** macOS 1.2.6 build 36 / Android 1.2.6 versionCode 36 / Windows 1.2.6.36; fingerprint `a7a165d52d38079ffb98`.

## [1.2.5] - 2026-12-31

- **macOS sidebar spacing:** removed the manual 52 pt top spacer above `Devices` so native `NavigationSplitView` titlebar safe area provides exact clearance below traffic lights/sidebar toggle.
- **Sidebar bottom flow:** moved `Add device by IP`, `Manual endpoints`, status and discovery errors into the scrollable sidebar `List` after `Shortcuts` as a compact `SidebarAddDeviceSection`; removed fixed footer/Divider and blank status reservation so manual endpoints are fully visible/scrollable with no bottom void or clipping.
- **Tests:** macOS **267/267** XCTest; Android **110/110** JVM + lint 0 errors; Debug screenshot verified native top clearance and compact flow.
- **Version:** macOS 1.2.5 build 35 / Android 1.2.5 versionCode 35 / Windows 1.2.5.35; fingerprint `d699c679b5a4ab2936ac`.

## [1.2.4] - 2026-12-31

- **Lock Device follow-up fix (macOS sender):** `LockDevicePlugin.lockPeer` now waits for a real peer `lockResult`/`isLocked` response instead of returning after TLS write; silent legacy peers fall through after 1.5 s to `sethu.sentinel.lock.request`, then `sethu.automation.event` (`rule: lock`), with timeout/fallback logging. Old Android generic `lockResult:false` replies and all-channel timeouts now surface the exact inline `Enable Lock Screen permission on <device>` message instead of generic/indefinite status. Works with both older Android builds and the 1.2.3+ Accessibility/Admin receiver.
- **Sidebar fully isolated from plugin/lock updates (macOS):** stored `sidebarDevices` projection updates only when sidebar-visible fields change; `ContentView` no longer observes `model.devices`; `DetailRouterView` and `SidebarFooter` are separate subviews so lock/plugin snapshots never re-evaluate `NavigationSplitView` or the sidebar `List`. Selection/scroll/focus remain untouched; titlebar 52 pt clipped layout retained.
- **Tests:** macOS **267/267** XCTest (new peer-response wait, silent-legacy sentinel fallback, no-response permission message, generic legacy failure permission event); Android **110/110** JVM + `lintRelease` 0 errors.
- **Version:** macOS 1.2.4 build 34 / Android 1.2.4 versionCode 34 / Windows 1.2.4.34; fingerprint `2a43da235ab9623f5fa2`.

## [1.2.3] - 2026-12-31

- **macOS titlebar-safe layout:** removed the `MacWindowHeaderBackdrop` overlay with `.ignoresSafeArea(edges: .top)` above the split view (only static window/theme backgrounds ignore safe area now); reserved the 52 pt native toolbar band in sidebar and detail columns and applied `.clipped()` to the sidebar `List` and all detail `ScrollView`s so scrolled rows never appear behind traffic lights or the top-right Refresh button.
- **Sidebar stability on quick actions:** added lightweight `SidebarDeviceItem` projection (ignores lock `pluginState` churn), `SidebarSelectionPolicy` (preserve valid selection; one-time initial auto-select only), and a fixed-height sidebar status slot so Lock Device and other quick actions never change selection or reset list scroll offset.
- **Lock Device sender (macOS):** sends exact legacy `kdeconnect.lock.request` `{"setLocked": true}` over active TLS first, falls back to sentinel/automation on send failure, logs every attempt/failure via `os.Logger`, surfaces failures inline, and waits for the peer's `lockResult`/`isLocked` instead of reporting success on send.
- **Lock Device receiver (Android):** `NetworkPacket.parse` accepts explicit `kdeconnect.lock[.request]` fallback; new `SethuLockAccessibilityService` locks via `GLOBAL_ACTION_LOCK_SCREEN` (Android 9+) with `DevicePolicyManager.lockNow()` fallback; missing permissions reply `lockResult:false` + `lockError:"permission_required"`, log, toast and post an actionable permission notification/settings buttons; successful lock emits `isLocked:true` so macOS shows `Peer locked`.
- **Permission inline message (macOS):** Android permission failures surface via new `.lockPermissionRequired` event as `Enable Lock Screen permission on CPH1933` inline in Device Detail and the sidebar status.
- **Tests:** macOS **263/263** XCTest; Android **110/110** JVM tests + `lintRelease` 0 errors; macOS Debug screenshot/click verification. New tests cover exact legacy packet/body, send-failure surfacing, permission-required events/messages, sidebar projection neutrality, selection policy and legacy lock parsing.
- **Version:** macOS 1.2.3 build 33 / Android 1.2.3 versionCode 33 / Windows 1.2.3.33; fingerprint `a7fbce94f6f3492a2281`.

## [1.2.2] - 2026-12-31

- **macOS full-width detail + sidebar dedupe:** removed `maxWidth` caps on detail surfaces (device detail/Spatial Bridge, Context Rules, Quick Actions, Transfers, Pasteboard Timeline, Focus Feed, Help) with 20–24 px padding; `DeviceListDeduplicator` collapses duplicate rows by canonical `deviceId` and normalized identity with connected sessions winning over stale offline/disconnected/failed duplicates; vanished selections follow the canonical row.
- **macOS fallback-only Connection card + safe-area sidebar:** `ConnectionCardPolicy` hides the manual Connection card during normal discovery/connecting/connected states and shows it only after hard failures or reconnect timeout; Pair/Unpair/Refresh stay in the device header menu. Sidebar gets a 42 px top inset below the traffic lights/titlebar.
- **Lock Device reliability (macOS + Android):** macOS sends sentinel lock first with `sethu.automation.event` (`rule: lock`) and legacy `kdeconnect.lock.request` fallbacks; Android handles sentinel/legacy/automation lock requests, never locks on a state-only query, and reports missing Device Admin via `lockResult: false`, log, and permission notification; macOS surfaces lock failure explicitly.
- **File received confirmation + sender ack (macOS + Android):** verified incoming files show immediate `Received <filename> from <device>` (macOS HUD with Open/Reveal + optional notification; Android toast + notification with Open/Reveal + `Received · verified` transfer state); new capability-negotiated `sethu.vault.share.received` ack updates sender transfers from `Sent · confirming…` to `Delivered` and persists delivery confirmation.
- **Peer-aware Ring labels (macOS + Android):** `Ring Phone` / `Ring Mac` / `Ring PC` (+ tablet/TV/device fallbacks) replace hardcoded Ring Phone labels across macOS detail/Bridge/menu bar/Drop/sidebar/menu, and Android Bridge, Remote quick actions, Quick Settings Tile and small/wide widgets (new ring tile widget action/icon).
- **Tests:** macOS **256/256** XCTest; Android **107/107** JVM + `lintRelease` 0 errors. New tests cover dedupe (connected wins), fallback-only Connection card policy, peer-aware Ring formatting, file-received confirmation/delivery state, lock automation/legacy fallbacks and legacy packet validation.
- **Version:** macOS 1.2.2 build 32 / Android 1.2.2 versionCode 32 / Windows 1.2.2.32; fingerprint `1e117a3a15bb7778323d`.

## [1.2.1] - 2026-12-30

- **True in-app self-updates with automatic cleanup on all platforms:**
  - **Windows:** Update Now no longer opens a browser or saves an installer to Downloads. It downloads the GitHub installer internally to `%TEMP%\SethuUpdate`, verifies size + GitHub SHA-256 digest, launches a hidden PowerShell helper that waits for Sethu to exit, runs the Inno Setup installer silently over the existing install, deletes the temp installer, removes old Sethu installers from Downloads/Desktop, and relaunches the installed app. Stale temp folder is cleaned at startup. One-time migration: Windows 1.1.28/1.2.0 builds only knew browser download; install 1.2.1 once, then future updates are fully in-app.
  - **macOS:** `MacUpdateInstaller.cleanupStaleArtifacts()` removes stale `.Sethu-update-*`/`.Sethu-backup-*` staging and temp folders at launch, restores a backup if the target app is missing, removes staged copies on failed swap, and deletes old Sethu downloadable artifacts from `~/Downloads` and `~/Desktop` after a successful in-place replacement.
  - **Android:** update APK stays in app-private cache; `cleanupInstalledUpdateCache()` deletes the cached APK/`.part`/prefs at startup/resume once the installed version catches up; clear UI copy that the old version is replaced in place.
- **Tests:** macOS **248/248** (new `InAppUpdaterCleanupTests`), Android **105/105** (new `UpdateCacheSupport` test) + lint 0 errors, Windows Core **40/40**.
- **Version:** macOS 1.2.1 build 31 / Android 1.2.1 versionCode 31 / Windows 1.2.1.31; fingerprint `2e74a262d0071842c536`.

## [1.2.0] — Windows-only Fluent UI flagship (Windows tag `vv1.2.0`)

- Windows desktop UI overhauled to Windows 11 Fluent / WinUI 3-inspired design: Mica/Acrylic backdrop, frosted cards, Inter typography/tabular numerals, refactored sidebar, Spatial Bridge hero with animated beam/telemetry/unified actions, 2×2 Context Rules, compact Services tiles; min window 960×640.
- Windows-only release re-tagged `vv1.2.0` so the shipped Windows 1.1.28 updater sees 1.2.0 while macOS/Android ignore the tag. Windows 1.2.1 supersedes it with the full in-app updater.

## [1.1.28] - 2026-12-30

- **Mirrored notifications dropped / silent:** Android's `handleNotificationRequest` sent every active notification twice (in-memory `outgoingNotifications` + `getActiveNotifications()`), and repeated `onNotificationPosted` updates could resend identical visible content with a new `requestReplyId`. macOS issued duplicate `UNUserNotificationCenter.add` calls with the same identifier; the system cancelled the in-flight request (`CancellationError`) or updated the delivered record with `present:false`, so no banner/sound appeared. Android now dedupes keys per request; macOS `NotificationPlugin` fingerprints visible content per device+notification ID, still updates the active reply ID and Feed, and skips duplicate presentation while genuine content updates still present. Cancel/dismiss/suppression clears the fingerprint.
- **Stale Focus summary:** clearing the last queued notification now clears `focusSummaryPending`, removing the lingering "N alerts arrived quietly while Focus / DND was active" banner.
- **Tests:** added `NotificationTests.testDuplicateNotificationContentDoesNotPresentTwice` — duplicate resync with fresh reply ID presents once; new message text presents again; cancel + redelivery presents again. macOS **247/247**, Android **104/104**, lint 0 errors.
- **Version:** 1.1.28 build 30 / Android versionCode 30 / Windows 1.1.28.30; fingerprint `9ebf8ac9eb9eec54cf2f`.

## [1.1.27] - 2026-12-30

- **Connection flipping — actual root cause fixed (macOS):** SecureTransport's read callback returned a single `recv()` as `errSecSuccess` even when it read fewer bytes than the TLS header/record requested. On Wi-Fi a record arrives across TCP segments (`[r5>c5][r8216>c2891]`), so `SSLRead` failed with `errSecParam` (`tlsReadFailed(-50)`) and closed the link ~50–300 ms after connecting; Android saw `Broken pipe`/`Connection reset` and reconnected endlessly. The callback now loops `recv` until the exact requested record bytes arrive (1 s timed blocking reads, 10 s no-progress abort) and never reports a short read as success. Handshake idle sockets still surface `errSSLWouldBlock` for the existing deadline loop; `close()` shuts down the socket to wake blocked reads. Supersedes the 1.1.26 diagnosis: the 8 KiB Android record cap was not sufficient or the actual cause (1.1.26 logs showed 8,216-byte records still failing with -50).
- **Tests:** new `FragmentedTLSReadTests` with a TCP proxy that splits every forwarded read into a 5-byte teaser + delayed chunks: 30 KB packet + burst pass; the old 1.1.26 callback fails this test with `tlsHandshakeTimedOut`/`tlsReadFailed(-50)`. A 2.5 s mid-record delay test verifies slow fragmented records complete and the link stays usable. macOS **246/246** tests, Android **104/104**, lint 0 errors.
- **Live verification:** debug build with fix connected to phone on 1.1.26: one `Connected to …`, zero `Active link closed` / `Disconnected` for the full 2+ minute run.
- **Version:** 1.1.27 build 29 / Android versionCode 29 / Windows 1.1.27.29; fingerprint `bfc820ea12ae135e9179`.

## [1.1.26] - 2026-12-30

- **Superseded diagnosis (see 1.1.27):** the 16,408-byte TLS record explanation below was incomplete; capping Android records at 8 KiB did not stop macOS `tlsReadFailed(-50)`. The real defect was the macOS read callback returning partial `recv` bytes as success. The Android 8 KiB cap and transport tests are kept.
- **Connection flipping root cause:** Android's `TlsConnection.writeBytes` passed up to the full remaining packet buffer to `SSLEngine.wrap`, so large responses (SMS conversations, system volume list, initial state bursts) were emitted as **16,408-byte TLS 1.2 ciphertext records** (observed `17 03 03 40 18`). Apple's SecureTransport `SSLRead` on macOS rejected these records with `errSecParam` (`tlsReadFailed(-50)`), closing the link ~50–300ms after connect; Android then saw `Broken pipe`/`Connection reset` and reconnected, producing the endless Connected/Disconnected flipping.
- **Android fix:** `TlsConnection.writeBytes` now wraps at most **8 KiB of plaintext per TLS record**, keeping ciphertext records below 16 KiB for Apple SecureTransport compatibility.
- **macOS hardening:** `TLSChannel.readNextPacket` reads with a 64 KiB buffer (larger than any TLS 1.2 record); `readRaw` reuses its buffer across `errSSLWouldBlock` retries and holds the TLS I/O lock across mid-record partial reads so concurrent `SSLWrite` cannot interleave with a pending `SSLRead` (another source of `errSecParam`/`-50`). Added idle-after-burst, concurrent bidirectional read/write, and large multi-record packet transport tests.
- **Android tests:** added concurrent multi-thread `writeLine` framing test (`PayloadChannelTest`).
- **Version:** 1.1.26 build 28 / Android versionCode 28 / Windows 1.1.26.28; fingerprint `cb46410221a628b6f0fe`; macOS 244/244 tests, Android 104/104, lint 0 errors.

## [1.1.25] - 2026-12-30

- **Connection stability (macOS):** made `AppModel.start()` re-entrancy-safe and shared it process-wide so launch/window restoration cannot create two DeviceManager/DiscoveryService stacks (duplicate UDP sockets + TCP listeners 1716/1717) that fight over the same phone link; guarded duplicate status-bar controllers. Fixed inbound link adoption overwriting the peer's listening TCP port with its ephemeral source port (which broke reconnects/manual IP).
- **Diagnostics for remaining Android-side disconnect:** Android now reports `appVersion`, `lastEvent` (readLoop EOF/error or send failure) and `lastCrash` (uncaught exception handler) in `sethu.service.state` `access`, surfaced in macOS connection logs (`Peer access status`); Adopt/duplicate/close lifecycle logs added. Added idle-after-burst and bidirectional TLS read/write transport regression test.
- **Version:** 1.1.25 build 27 / Android versionCode 27 / Windows 1.1.25.27; fingerprint `c76a66c6e5579d59ce2a`; macOS 243/243 tests, Android 103/103, lint 0 errors.

## [1.1.24] - 2026-12-30

- **macOS sidebar cleanup:** removed the Settings row from the sidebar panel (Settings remains available from the menu-bar gear and ⌘,).
- **Sidebar Shortcuts section:** added a compact Shortcuts list below Help showing Settings `⌘,`, Refresh Devices `⇧⌘R`, and Ping Selected Device `⇧⌘P`; the Help page shortcuts list is updated to match.
- **Version:** 1.1.24 build 26 / Android versionCode 26 / Windows 1.1.24.26; fingerprint `95f60e230b86dfeac980`; macOS 242/242 tests, Android 103/103, lint 0 errors.

## [1.1.23] - 2026-12-29

- **Manual IP connections fixed (macOS + Android):** manual endpoints on macOS persist across launches, are re-probed every 3s, seed disconnected paired devices on launch and dial immediately from "Add device by IP"; both platforms now send a rate-limited unicast identity reply to received identity packets (flagged `discoveryReply`) so discovery succeeds when broadcasts are filtered; Android manual hosts use UDP 1716 and hold Wi-Fi multicast/high-performance locks; Android Settings adds a disable-battery-optimization action.
- **Focus Feed notifications fixed:** Android detects Notification Access directly, prompts to re-enable it after reinstall/update, requests listener rebind, announces access status (`sethu.service.state` `access`) to the Mac, and resends all active notifications on listener connect or Mac request. macOS Focus Feed/Notifications panel shows an explicit "Phone notification access is off" banner and per-permission status.
- **Background clipboard sync:** Mac→Android clipboard text arriving while Sethu is backgrounded is queued with a "Clipboard from Mac — tap to sync" notification and applied on app open without overwriting newer local text (Android 10+ blocks background clipboard writes/reads).
- **Sync ordering & reliability:** macOS serializes packet handling per plugin/device to prevent out-of-order notification/clipboard/SMS updates; macOS discovery broadcasts every 5s instead of 30s; Android stops sending local-only automation rule enablement (removes noisy ignored-rule logs).
- **macOS Settings visible:** restored a Settings row in the main sidebar that opens the dedicated Settings window (General + Permissions; also ⌘,).
- **Version:** 1.1.23 build 25 / Android versionCode 25 / Windows 1.1.23.25; fingerprint `fe31f5634cf4f120fcdc`; tests macOS 242/242, Android 103/103 + lint 0 errors, Windows Core 39/39 via CI.

## [1.1.22] - 2026-12-29

- **Android LAN connection fallback:** fixed inability to connect/pair when macOS discovers the phone over UDP but inbound TCP to the phone times out (`SYN_SENT`/host unreachable due to Android VPN/firewall/AP isolation/doze). Added `ConnectSupport` policy: preferred paired initiator still dials immediately; non-preferred paired side dials after a 6s fallback; discovered unpaired Macs get a 4s Android outbound dial so fresh installs/reinstalls can pair even when Mac→phone TCP is blocked. 3 new `ConnectSupportTest` cases.
- Includes all 1.1.21 audit, security, stability, UI smoothness and Android release-signing changes.
- Version 1.1.22 build 24 / Android versionCode 24 / Windows 1.1.22.24; fingerprint `1753d28a814d9d95615f`; tests macOS 240/240, Android 102/102, Windows Core 39/39 via CI.

## [1.1.21] - 2026-12-29

### Security, stability & UI

- **Security/privacy:** OTPs no longer persist in clipboard history; Forget Device purges clipboard history, Handoff queue/inbox files, transfer records, in-memory plugin state and plugin settings; pairing blocks self-pairing, timestamp-echo bypass, send/state races, expiry bypass and rejected-peer re-prompts; incoming `open:true`/URL auto-open disabled by default and restricted to safe preview types; Android private key Keystore-wrapped, pairing codes redacted, constant-time pin compare, bounded unpaired sockets; Android updater fails closed on missing/malformed digest and restricts HTTPS redirects to GitHub release hosts.
- **Transfer/Handoff/automation:** Share progress O(n²) hashing fixed; attachments stream to disk instead of 2 GiB RAM buffering; Handoff retry backoff/ack races/authorization fixed; automation rules local-only, LAN-drop timers per device, call-mute runtime fixed; relay payloads fail fast with clear UI caveat; relay/compatibility labels corrected.
- **Android fixes:** API 26–28 crashes fixed (`GradientDrawable` padding, clipboard clear, telephony signal level); notification post/remove race fixed with serialized worker; feed overflow/jank fixed (expandable long body, scrollable action row, revision signature); widget receiver protected, state change signature stabilized, offline refresh; periodic tasks use fixed delay; SMS attachment stream leak fixed; full `lintRelease` 0 errors.
- **UI smoothness:** Android transfer cards reused in place, cached gradients/shaders/backdrop/sparkline allocations, larger localized widget text; macOS Release build warning-clean; menu bar popover theme/accent updates immediately; macOS/Android relay and Sethu-peer copy corrected.
- **Android release signing:** releases now use a dedicated Sethu release key instead of the public debug keystore. Existing debug-signed 1.1.20 installs require a one-time uninstall/reinstall for 1.1.21.
- **Version:** 1.1.21 build 23 / Android versionCode 23 / Windows 1.1.21.23; fingerprint `66b44da7a68e494b43e9`; tests macOS 240/240, Android 99/99, Windows Core 39/39 via CI.

## [1.1.20] - 2026-12-29

- **Android connection/Bridge status fix:** `updateBridgeUi` now falls back to live paired `snapshot.devices` when the bridge snapshot lags (connected devices no longer show WAITING / "Waiting for Mac"); waiting text no longer claims Wi-Fi only. macOS AppModel forces a snapshot refresh on connect/disconnect so the Connection panel clears stale waiting text.
- **Android clipboard preview fix (THIS PHONE):** new single-line clipboard row with leading clipboard icon, `maxLines=1` + ellipsis; `ClipboardPreviewSupport` formats URLs as `Clipboard: Copied Link • <host>` (query params hidden) and flattens plain text/newlines, caps at 160 chars with `…`. Added `ClipboardPreviewSupportTest` (2 tests).
- Version bumped to 1.1.20 / build 22 / versionCode 22; fingerprint `b4aedd752afa5c1f7104`; tests macOS 237/237, Android 95/95, Windows Core 39/39; release v1.1.20 published.

## [1.1.19] - 2026-12-29

### Added / Fixed

- **New visible version 1.1.19 (build 21 / versionCode 21)** across macOS, Android and Windows so 1.1.18 installs detect the update; `scripts/bump-version.sh` now also bumps Windows metadata.
- **Liquid Glass flagship theme** on macOS and Android (seventh theme: frosted translucency, behind-window vibrancy on macOS, radial midnight backdrop + RenderEffect blur on Android 12+, directional 1px specular rims, prism picker swatch, cyan `#38BDF8` + indigo `#6366F1` accents).
- **Cross-network sync via Sethu Relay** (macOS + Android): optional self-hosted relay (`scripts/sethu-relay.py`, Settings → Remote Sync), opaque pair key from device IDs + pinned SPKI, end-to-end mutual TLS unchanged.
- **Connection stability fix:** deterministic LAN auto-connect initiator (smaller device ID) and preferred-link replacement on macOS/Android fix the simultaneous-connect loop (`tlsReadFailed(-50)` / no active link); macOS serializes whole-packet TLS writes.
- **Native trailing toolbar Refresh** on macOS; White default accent and 9 accents; native six developer themes.
- **Tests:** macOS 237/237, Android 93/93, Windows Core 39/39; release artifacts rebuilt and verified at fingerprint `9e6069786ffb5bd428cd`.

## [Unreleased] - 2026-12-28

### Added — Sethu Handoff

- **Protocol:** `sethu.handoff.item`, `sethu.handoff.ack` and
  `sethu.handoff.sync` advertised in post-TLS `sethu.identity` capabilities on
  macOS and Android; standard Sethu fallback channels untouched. Unified
  `HandoffItem` schema (`id`, `kind`, `createdAtMs`, `sourceDeviceId`, `title`,
  `textContent`, optional `ocrText`, `attachment` with filename/size/MIME/
  SHA-256/CRC32/payload info, `status`).
- **Offline queue & delivery:** persistent FIFO queue
  (`~/Library/Application Support/Sethu/handoff-queue.json`, 0600, on macOS;
  internal `handoff-queue.json` on Android), offline `queued` state, automatic
  FIFO flush on reconnect, delivery only after `sethu.handoff.ack`, disconnect
  requeue and id-based deduplication with duplicate acks. Direct peer-IP /
  Tailscale `100.64.0.0/10` endpoints reuse manual discovery/reconnect.
- **macOS:** menu-bar **Handoff Shelf** dropzone for files, folders, images and
  URLs plus Cmd+V paste; unified Inbox timeline with thumbnails, Copy, Open,
  Reveal in Finder, Dismiss, **Copy Text (OCR)** and **Send to Flowlist**
  (configurable URL template → installed Flowlist CLI `add --stdin` → JSONL hook
  → clipboard-formatted task); opt-in FSEvents screenshot watcher; on-device
  Vision `VNRecognizeTextRequest` OCR for incoming and outgoing images.
- **Android:** exported **Send to Sethu Handoff** translucent Share Sheet target
  (`ACTION_SEND` / `ACTION_SEND_MULTIPLE` text, URLs, screenshots, photos and
  files) that queues immediately and toasts `Queued for Mac` / `Sent to Mac`;
  **Handoff Inbox** in the Drop tab with inline image/link previews and Copy,
  Copy OCR Text, Open and Share actions; OCR text from macOS acks updates
  Android items.
- **Security & reliability hardening:** handoff acks are bound to the peer an
  item was queued for; incoming sourceDeviceId is trusted from the
  authenticated TLS peer rather than the packet body; attachment byteSize must
  match the advertised payload and stay within 2 GiB before receiving; corrupt
  queue files are backed up (`.corrupt-*`) before recovery; Android Share Sheet
  inputs are capped at 20 items; stored queue history is capped at 500 with
  queued/transferring items preserved.
- **Performance:** macOS computes SHA-256 + CRC32 in one file pass and starts
  Vision OCR concurrently with hashing; both platforms use bounded-size cached
  image thumbnails (no full-resolution decode in the inbox); Android skips
  rebuilding unchanged Handoff Inbox, pasteboard, manual-host and received-file
  lists; queue JSON writes are compact.
- **Audit bug fixes:** Android Share Target now stays alive until URI streams are copied and queued (temporary read grants remain valid); shared files use resolved `OpenableColumns.DISPLAY_NAME` for filenames and screenshot classification; macOS screenshot filtering recognizes localized screenshot names (German, French, Spanish, Italian, Japanese, Russian, etc.); Send to Flowlist runs CLI/hook work off the main actor; Android Drop-tab text/link send runs on a worker thread; Android Handoff toasts wait for the actual flush/ack outcome before saying Sent to Mac; Android label is now **Copy OCR Text**.
- **Release refresh (2026-12-29, commit `73c2db0`, fingerprint `55ac2e2bc9ba599a52d8`, same 1.1.18/build 20):** rebuilt and uploaded all platform downloads including the new Liquid Glass flagship theme on macOS/Android, encrypted cross-network relay sync, the other developer themes, White default accent, native trailing titlebar Refresh button, Handoff, hardening and audit fixes: `Sethu-1.1.18-unsigned.dmg` (3,688,730 B, SHA-256 `dbff12116b2768dd092b18154bf7f6bb5966443fd3340fe72a1a10229750b252`), `Sethu-1.1.18-android.apk` (1,065,099 B, SHA-256 `906d88235362dc5d357419cf7cc01f3f0187ed56e5b113c2ba1067492664d955`), `Sethu-1.1.18-win-x64-preview.exe` (45,308,889 B, SHA-256 `d34a2920b537651e1fa5436f633ffe2b6cb301b826704769d0817b20d4e35c61`) and `Sethu-Setup-1.1.18-win-x64.exe` (40,530,004 B, SHA-256 `2132958153753032e8b3954ade3c521cff95c266a003a30d9a774b1490fa2317`), with refreshed `SHA256SUMS.txt`, `SHA256SUMS-windows-preview.txt` and release-notes metadata marker.
- **White accent + new default (2026-12-28):** added **White** to accent colors (9 total on macOS/Windows), moved it to the front of the accent picker and made it the default for new/reset preferences. macOS schema v5 migrates the old default Blue to White while preserving explicit custom accents; the white picker checkmark uses dark contrast for visibility. Windows preferences v2 migrate legacy Blue to White while preserving explicitly saved Blue in v2 files; default summary/chips updated.
- **Header refresh placement (2026-12-28):** moved the macOS Refresh action into the window title bar via the detail column's `.toolbar` (`ToolbarSpacer` + `ToolbarItem(placement: .primaryAction)` on macOS 26+, `.secondaryAction` trailing fallback), so it sits on the trailing (right) edge aligned with the sidebar toggle and traffic lights. The button is now a plain native toolbar `Button` with `Label("Refresh", systemImage: "arrow.clockwise")` and `.help("Refresh")` (no custom circle/background/overlay/fixed frame/custom button style) so it uses the system toolbar capsule without a double-ring look. Removed the floating top-right content overlay. Android Refresh remains rightmost in its frosted header; local `/Applications/Sethu.app` rebuilt/relaunched.
- **Native macOS toolbar refresh chrome (2026-12-28):** removed the custom `HeaderRefreshButton` (fixed 28×28 frame, `.ultraThinMaterial` circle background, stroke overlay, hover scale, custom `ButtonStyle`) after it created a double-ring/oval look inside the system toolbar capsule; the toolbar item now renders the plain `Label("Refresh", systemImage: "arrow.clockwise")` button with native chrome.
- **Connection loop fix (macOS + Android, 2026-12-29):** diagnosed logs showing repeated `Connected → Disconnected: tlsReadFailed(-50)` every 0.4–1 s on both-active devices. Root cause: both paired devices auto-initiated a LAN TLS connection at the same time; each side adopted its own socket and closed the other's, so both live links died repeatedly. Fix: deterministic auto-connect initiator (only lexicographically smaller device ID dials automatically; manual endpoints still dial either way), deterministic preferred-link replacement on both platforms if duplicates arrive, and `TransportLink` write serialization for concurrent plugin packets. Verified macOS 237/237, Android 93/93, release builds compile; updated APK/DMG uploaded.
- **Cross-network sync via Sethu Relay (macOS + Android):** added optional `relayEndpoint` preference + **Settings → Remote Sync** field on macOS and **Remote Sync** card on Android. New `RelayProtocol`/`RelaySupport` compute deterministic roles (lexicographic device ID: initiator = pre-TLS sender/TLS server; acceptor = pre-TLS receiver/TLS client), opaque SHA-256 pair key from sorted device IDs + pinned SPKI base64 keys, and wire preamble `SETHU-RELAY 1 <pairKey> <initiator|acceptor>\n`. `DeviceManager` and `SethuCore` connect paired devices outbound through the relay when LAN discovery is unavailable, with backoff/retry, reusing the existing mutual-TLS + certificate-pinning handshake end-to-end over the relayed TCP stream. Added self-hosted `scripts/sethu-relay.py` (Python 3 stdlib asyncio; pairs matching rooms and splices bytes, never reads plaintext), UI copy/help updates, and `RelaySupportTest` (Android) + persistence/relay tests (macOS). Pair once on the same Wi-Fi (or via Tailscale/manual IP), then configure the same `host:port` relay on both devices to sync across different Wi-Fi/cellular networks.
- **Liquid Glass flagship theme (macOS + Android, 2026-12-28):** added `AppearanceMode.liquidGlass` / `ThemeSupport` key `liquidGlass` as the seventh theme ("Liquid Glass" — "Frosted prism & deep translucency") alongside Catppuccin, Nord, Gruvbox, Everforest, Tokyo Night and Rose Pine (Windows preview keeps the six palettes).
  - macOS: picker card swatch uses diagonal `#0B101B`→`#1E3A5F`→`#38BDF8` (35%) gradient with diagonal white gloss sheen, 1px `rgba(255,255,255,0.28)` border and luminous `#38BDF8` dot; selected card uses crisp luminous cyan-white border, outer glow and filled cyan checkmark. `WindowVibrancyBackdrop` enables behind-window `NSVisualEffectView` `.hudWindow` vibrancy with `#0A0F1A` at 72% opacity + subtle radial midnight/cyan/indigo glow. Glass `ThemeBackground`, `ThemedGroupBoxStyle`, sidebar, `MenuBarPopoverView`, `OTPGlassHUD`, Spatial Bridge/Context Rules cards, Feed/Pasteboard/Handoff/Drop Shelf/service cards use `.ultraThinMaterial` + 7% white fill + directional 1px `#FFFFFF` 26%→5% specular rim. `effectiveAccentColor` returns cyan `#38BDF8` for Liquid Glass with `#6366F1` secondary accent and text tokens `#F8FAFC`/`#CBD5E1`/`#94A3B8`. Raw values: `liquidGlass` (aliases `liquid glass`, `liquid_glass`, `liquid-glass`); legacy `glass` still migrates to Catppuccin.
  - Android: `ThemeSupport` adds `liquidGlass` to `KEYS`/`NAMES`/`SWATCHES` + new `SUBTITLES`, `secondary` and `secondaryAccent` palette fields, and exact tokens (`bg #0A0F1A`, `card #14FFFFFF` = 8% white, `border #47FFFFFF`, text/muted/secondary `#F8FAFC`/`#94A3B8`/`#CBD5E1`, accent `#38BDF8`, highlight `#6366F1`). `MainActivity` adds `LiquidGlassBackdropView` (radial `#080D18`→`#0F172A` + cyan/indigo glows, `RenderEffect.createBlurEffect` on API 31+ with translucent tint fallback), `GlassSurfaceDrawable` (frosted dark base + translucent fill + 1dp top-left→bottom-right `#FFFFFF` 26%→5% rim, luminous cyan-white selected rim/inner glow), and `LiquidGlassSwatchView` (prism gradient/gloss/rim/cyan dot). Glass surfaces cover header, `cardContainer()` cards (Bridge, Drop Vault, Handoff, Remote, Settings, Feed, Help), inputs, bottom nav, remote decks/tiles, buttons; theme grid shows subtitles and glass selected card badge. Alpha-aware `blendColor` preserves translucency.
  - Tests: macOS `PersistenceTests` covers 7 themes, Liquid Glass subtitle/normalization/round-trip/persisted JSON; Android `ThemeSupportTest` now 4 tests covers 7 themes, subtitles/swatches, legacy + Liquid Glass aliases, contrast on translucent glass card, and exact visual tokens. Verified Android 91/91; macOS 236/236.
- **Verification:** macOS **236/236** XCTest tests (20 Handoff tests covering
  schema, capability gating, queue FIFO/dedupe/ack, reconnect flush, file
  payload/checksum, ack-source binding and spoofed-source rejection, corrupt
  queue backup, thumbnail downsampling, Vision OCR and live FSEvents filtering,
  localised screenshot names, off-main Flowlist exporter); Android **87/87**
  JVM tests (6 Handoff tests + 4 `ThemeSupportTest` theme/palette/token tests
  + 2 `RelaySupportTest` tests = 93 total);
  Windows Core **39/39**; Windows app Debug build succeeds; macOS Release build
  succeeds; release APK built, signed and verified via
  `scripts/build-android.sh 1.1.18` (versionName 1.1.18, versionCode 20).

## [1.1.18] - 2026-12-24 (refreshed 2026-12-27)

### Fixed — 2026-12-27 refresh

- **In-app update checks select the newest stable release on Windows, macOS
  and Android:** all three clients now read GitHub's release list
  (`releases?per_page=100`), skip drafts and prereleases, compare numeric
  versions, and choose the highest stable version instead of trusting
  `releases/latest` (which is ordered by creation time, so `0.1.2` could be
  offered while `0.1.3` existed). An installed newer version is never offered
  an older release.
- **Windows current version display:** Settings and sidebar read `1.1.18` from
  the running app assembly at runtime instead of a hardcoded version string.
- **Regression tests:** Windows Core 39/39, macOS 216/216, and Android
  `UpdateCheckerTest` 9/9 plus CI `build-android.sh` cover release-list
  selection, draft/prerelease filtering, HTTP endpoint/header checks, and
  no-downgrade behavior.
- **Live verification:** Windows and Android checkers against the real GitHub
  API selected `v1.1.18`; `1.1.17` reported update available and `1.1.18` /
  `1.1.19` reported up to date with no downgrade.
- **Refreshed release assets (same version/build 20, fingerprint
  `1fd2a156f965ff157502`):** `Sethu-1.1.18-unsigned.dmg` (3,342,960 bytes,
  SHA-256 `9e41e8546e88e3e267e5c925630175130553fcf1dcefd70d8a6ce5e23c645568`),
  `Sethu-1.1.18-android.apk` (1,035,835 bytes, SHA-256
  `a11f1f2df07528b1eb9db230c9ac8a76ed199b40d2197810fd32494d91957dec`),
  `Sethu-1.1.18-win-x64-preview.exe` (45,308,889 bytes, SHA-256
  `2b91026f5ccf15d8a2ee84819436383a15180cb5218e45054c1ad28b83f83f94`) and
  `Sethu-Setup-1.1.18-win-x64.exe` (40,528,872 bytes, SHA-256
  `637d0fd303346a25fbf516ce8fe267ef387ad8ea4385b3d23d2cbcd359c1d241`)
  uploaded to GitHub release `v1.1.18` with refreshed combined
  `SHA256SUMS.txt` and release notes metadata. The refreshed macOS/Android
  fingerprint lets installed 1.1.18 builds detect the refreshed download.

### Fixed

- **Android in-app updater cache reuse:** downloaded APK is stored with
  version/URL/SHA-256 metadata; valid cached update changes the button to
  **Install Update** and launches the system installer without downloading
  again. Up-to-date check removes stale cached APK/metadata.
- **No phantom update for local builds:** an empty local fingerprint now defers
  to version/versionCode comparison instead of always differing from the
  release fingerprint.
- Permission-return path reuses cache-aware update handling; cached APK SHA-256
  is re-verified before install.

### Tests

- macOS **177/177**, Android **53/53** (updated empty-fingerprint test).
- Emulator: empty-fingerprint 1.1.17 debug build reports up to date; 1.1.16
  build downloads 1.1.17 once, then shows "already downloaded — ready to
  install" + Install Update and opens installer with cache mtime unchanged.
- Release `v1.1.18` refreshed artifacts (fingerprint
  `1fd2a156f965ff157502`): `Sethu-1.1.18-unsigned.dmg` (3,342,960 bytes,
  SHA-256 `9e41e8546e88e3e267e5c925630175130553fcf1dcefd70d8a6ce5e23c645568`),
  `Sethu-1.1.18-android.apk` (1,035,835 bytes, SHA-256
  `a11f1f2df07528b1eb9db230c9ac8a76ed199b40d2197810fd32494d91957dec`),
  `Sethu-1.1.18-win-x64-preview.exe` (45,308,889 bytes, SHA-256
  `2b91026f5ccf15d8a2ee84819436383a15180cb5218e45054c1ad28b83f83f94`) and
  `Sethu-Setup-1.1.18-win-x64.exe` (40,528,872 bytes, SHA-256
  `637d0fd303346a25fbf516ce8fe267ef387ad8ea4385b3d23d2cbcd359c1d241`).

## [1.1.17] - 2026-12-24

### Fixed

- **Android → Mac file sending:** added Sethu inverted-payload capability
  (`sethu.vault.payload.inverted`); when both ends support it Android acts
  as TLS client and Mac as TLS server (same role pairing as the working main
  connection), avoiding macOS SecureTransport client `tlsReadFailed(-50)` with
  older Android TLS stacks. Standard Sethu peers keep normal roles.
- **Android send status:** `sendShareFile` now uses the returned payload error
  and records `completed` only on success; early/no-connection errors and
  failure reasons are persisted and shown. Android payload sender uses 16KB TLS
  chunks.
- Verified two sequential Mac → Android sends with exact reported filenames
  and sizes: both saved, recorded completed and visible in Transfer UI. Keeps
  1.1.15/1.1.16 destination fallback, retries, 60s read timeout, legacy failed
  row cleanup and exact failure reasons.

### Tests

- macOS **177/177**, Android **53/53**; emulator Android→Mac 216,243-byte file
  received with inverted `macServer` role; Mac→Android 58,843 B + 381,912 B
  sequential saved and shown.
- Release `v1.1.17` artifacts: `Sethu-1.1.17-unsigned.dmg` (2,608,053 bytes,
  SHA-256 `599332820be175ebac983e887061c0bfd64c494dd4da22ce992efe1822938083`)
  and `Sethu-1.1.17-android.apk` (953,755 bytes, SHA-256
  `7721f95adda0aae33b84acf0fbf2d9c274351687b78f2eddfcd96597fa93595f`); both
  carry fingerprint `63689acca38803571315` (macOS 1.1.17 build 19, Android
  versionName 1.1.17 versionCode 19).

## [1.1.16] - 2026-12-24

### Fixed

- **Stale failed transfer rows on Android:** loadTransfers drops legacy failed
  entries with no stored error (v1.1.14 format), and a completed incoming
  transfer removes earlier failed incoming rows for the same filename so a
  successful resend no longer leaves an old failed status behind. Keeps v1.1.15
  destination fallback, connect retries, 60s read timeout and exact failure
  reasons.

### Tests

- macOS **177/177**, Android **53/53**; earlier end-to-end emulator receive
  path retained (370,244-byte Swift KDC sender transfer completed).
- Release `v1.1.16` artifacts: `Sethu-1.1.16-unsigned.dmg` (2,607,562 bytes,
  SHA-256 `ff152dc1b936276b043fe010b1546208e74d3091874d8cab72e931da06998e4e`)
  and `Sethu-1.1.16-android.apk` (953,251 bytes, SHA-256
  `959b7a45be485363c512b8c9b872ed4f870a755330d779c631759291c56a5f12`); both
  carry fingerprint `d8b0951c752f9765a1ca` (macOS 1.1.16 build 18, Android
  versionName 1.1.16 versionCode 18).

## [1.1.15] - 2026-12-24

### Fixed

- **Android incoming transfers:** receive destination now falls back from Sethu
  Downloads (external app storage) to internal app Downloads/cache when a
  directory cannot be created or opened; payload connect retries up to 3 times
  (3s connect timeout) and read timeout increased to 60s; successful files are
  recorded outside the receive catch so bookkeeping errors cannot delete a
  received file; failure reasons are stored and shown in RECENT TRANSFER
  ACTIVITY as `— failed: <reason>`.
- `SethuFileProvider` resolves by exact path query across all receive
  directories so Open works with fallback directories.

### Tests

- macOS **177/177**, Android **53/53**; emulator end-to-end Swift KDC sender to
  Android app received a 370,244-byte file, saved it and recorded `completed`.
- Release `v1.1.15` artifacts: `Sethu-1.1.15-unsigned.dmg` (2,607,574 bytes,
  SHA-256 `8aae106d990aea8edbf64adc0d36e694ddc423e450ae83ec11dd3f68c2e113e2`)
  and `Sethu-1.1.15-android.apk` (953,143 bytes, SHA-256
  `c66d10e12cf6ca1fbba2cd386b93387d11065861ec2636998ebe5c0c9c7e5be9`); both
  carry fingerprint `c25171bb581a3895356b` (macOS 1.1.15 build 17, Android
  versionName 1.1.15 versionCode 17).

## [1.1.14] - 2026-12-24

### Added / Fixed

- **Transfer visibility on Android:** Transfer page RECEIVED FROM MAC card now
  lists received files with filename, size, timestamp, sender and an **Open**
  button (row tap also opens); new read-only `SethuFileProvider` serves files
  from Sethu Downloads via content URI; existing files in Sethu Downloads are
  scanned/listed even if received before this update.
- **Persisted transfer history on Android:** incoming/outgoing transfers saved
  in app preferences (latest 100) with filename, direction, peer, size, time
  and state; RECENT TRANSFER ACTIVITY displays them across restarts (activity
  log fallback kept).
- **Persisted transfer history on macOS:** SharePlugin stores finished
  transfers (latest 200) in `share-transfers.json` (0600) and reloads them at
  launch; Transfers sidebar/panel merge live + persisted history; every row
  shows a timestamp and **Open** + **Reveal** buttons for sent and received
  files when the local file exists (including restored history).
- Added ShareTransfer/State Codable support and persistence regression tests.

### Tests

- macOS **177/177** (2 new persistence/Codable tests), Android **53/53**;
  emulator v1.1.14 APK verified received file listed with Open and resolver
  launch. Release `v1.1.14` artifacts:
  `Sethu-1.1.14-unsigned.dmg` (2,607,564 bytes, SHA-256
  `cd1aca0f3ad51d629bb915d4a3340314e05ed1f98b12dbdd2c85609b53598691`) and
  `Sethu-1.1.14-android.apk` (952,203 bytes, SHA-256
  `eb317927d50d66a7b542cd1dd7977d811984014f83cf71f744ea0991e005dc5c`); both
  carry fingerprint `1e89347e5e7df8d85071` (macOS 1.1.14 build 16, Android
  versionName 1.1.14 versionCode 16).

## [1.1.13] - 2026-12-24

### Fixed

- **Stale previous device sessions on macOS:** unpaired discovered devices now
  vanish on `deviceLost` instead of lingering offline; duplicate unpaired rows
  for the same phone name/type are pruned on rediscovery/connection; old paired
  sessions with the same name/type are removed from store/devices when a new
  pairing completes; startup keeps only the most recently paired identity per
  phone name/type. Added regression tests for duplicate discovery and startup
  paired dedupe.

### Tests

- macOS **175/175**, Android **53/53** tests; release `v1.1.13` artifacts:
  `Sethu-1.1.13-unsigned.dmg` (2,594,200 bytes, SHA-256
  `0ad529b1ac9713c6dbfcf309c07597928903f4aa3825ceb91965cce8061e054d`) and
  `Sethu-1.1.13-android.apk` (947,487 bytes, SHA-256
  `efb8b53df5afea57cef01944abce3ef1918a5742694ad9c0081ffe5c23ac2418`); both
  carry fingerprint `4b849ce8080f0bef87bb` (macOS 1.1.13 build 15, Android
  versionName 1.1.13 versionCode 15).

## [1.1.12] - 2026-12-24

### Changed

- **Android floating compact glass header:** header is now a floating rounded
  frosted card with 10dp side margins, 2dp top / 4dp bottom margins, 24dp corners,
  light border and elevation shadow; dynamic height `statusBarHeight + 56dp`
  (~80dp total), 21sp title, 11sp Connection status and compact 11sp
  History/Refresh pills; highlight/divider/tint retained.

### Tests

- macOS **173/173**, Android **53/53**; emulator v1.1.12 APK verified floating
  compact frosted header card + 10-theme grid.
- Release `v1.1.12` artifacts: `Sethu-1.1.12-unsigned.dmg` (2,585,794 bytes,
  SHA-256 `65accdd976f31f153d3a23d10ab37e59f55bd4f280b715513b16817d9edfde36`)
  and `Sethu-1.1.12-android.apk` (947,483 bytes, SHA-256
  `dca9d2ffc1898128a99af745c0ccfa79f47901e4c293bf9eead3453744124c7f`); both
  carry fingerprint `2a7365fb40c888ed3ab5` (macOS 1.1.12 build 14, Android
  versionName 1.1.12 versionCode 14).

## [1.1.11] - 2026-12-24

### Fixed

- **Android header too large:** header height is now dynamic
  (`statusBarHeight + 66dp`, ~90dp vs fixed 136dp), with 24sp title, 12sp
  Connection status, tighter padding, 22dp corner radius and compact
  History/Refresh pill buttons; frosted highlight/divider/border/shadow remain
  clearly visible and fixed controls stay readable above content.

### Tests

- macOS **173/173**, Android **53/53** tests; emulator v1.1.11 APK verified
  compact header bounds (Sethu y79-164, Connection y164-207, content starts
  y400) and clean 10-theme grid.
- Release `v1.1.11` artifacts: `Sethu-1.1.11-unsigned.dmg` (2,585,773 bytes,
  SHA-256 `b54a30b2d6b64da60545fe38ec875138387dd9514cefb38abe59e8847e62ebd2`)
  and `Sethu-1.1.11-android.apk` (947,439 bytes, SHA-256
  `5deb4c321b59e219d5452bbaa73c83eac41b83032061bbf17f74501389fec6d5`); both
  carry fingerprint `46db0fe45a101b821d4e` (macOS 1.1.11 build 13, Android
  versionName 1.1.11 versionCode 13).

## [1.1.10] - 2026-12-24

### Fixed

- **Android transparent header scrim:** applied the same frosted-glass scrim
  treatment as macOS to the Android header — subtle top highlight gradient,
  hairline bottom divider, theme-aware ~40% glass tint over the blurred backdrop,
  light border and soft shadow — keeping fixed Sethu/Connection/History/Refresh
  readable and visually separated from content.

### Tests

- macOS **173/173**, Android **53/53** tests; emulator v1.1.10 APK verified
  frosted transparent header + 10-theme two-column Settings grid.
- Release `v1.1.10` artifacts: `Sethu-1.1.10-unsigned.dmg` (2,585,761 bytes,
  SHA-256 `47b2bfffbd7c04f9f0b4efab4a8a1966edb0092f19a93ce509b79ae68c303883`)
  and `Sethu-1.1.10-android.apk` (947,415 bytes, SHA-256
  `51c590d568d864ecdb84564bbaf26a9c6f4d78c91e149bb72d93d0e00c909f2b`); both
  carry fingerprint `e25078670b57079f2900` (macOS 1.1.10 build 12, Android
  versionName 1.1.10 versionCode 12).

## [1.1.9] - 2026-12-24

### Fixed

- **macOS transparent header readability:** added `MacWindowHeaderBackdrop`, a
  frosted `ultraThinMaterial` scrim with subtle theme-aware tint and hairline
  divider behind the transparent titlebar/toolbar. Scrolled Settings/device
  content now blurs beneath the header instead of mixing with the fixed
  “Sethu” title and Refresh control, while keeping the immersive edge-to-edge
  look.

### Tests

- macOS **173/173**, Android **53/53** tests; temp v1.1.9 Release app scrolled
  Settings verified header scrim readability.
- Release `v1.1.9` artifacts: `Sethu-1.1.9-unsigned.dmg` (2,585,745 bytes,
  SHA-256 `0a40481b74d24add9cc81fef0bdea0b3d529eb89fee4af69d6c7d2293569da95`)
  and `Sethu-1.1.9-android.apk` (947,427 bytes, SHA-256
  `6f2fa46cd6b01376cdef1a574800f08a405af9cc0c37f5d50fa0834c96ea9cf6`); both
  carry fingerprint `41c1ec7392f8a373bc18` (macOS 1.1.9 build 11, Android
  versionName 1.1.9 versionCode 11).

## [1.1.8] - 2026-12-24

### Added

- **Expanded themes on macOS + Android:** System, Light, Dark, Glass, Midnight,
  Ocean, Sunset, Forest, Aurora and Rose. macOS Settings → Appearance shows all
  10 theme cards (Aurora northern-lights teal/green/violet, Rose soft rose
  daylight added); Android Settings → Appearance shows all 10 in a compact
  two-column swatch grid with persistence and live app-wide re-theme.
- **Transparent immersive headers:** macOS window now uses transparent titlebar/
  toolbar + full-size content view with hidden title text and themed window
  background so content runs edge-to-edge behind traffic lights/toolbar. Android
  header glass tint reduced to ~40% with stronger backdrop blur, brighter light
  border and shadow; title/Connection/History/Refresh remain opaque.

### Tests

- macOS **173/173** tests pass (theme count updated to 10); temp Release app
  screenshot verified transparent titlebar/toolbar and 10 theme cards.
- Android **53/53** JVM tests pass; emulator screenshot verified 10-theme
  two-column Settings grid and more transparent frosted header.
- Release `v1.1.8` artifacts: `Sethu-1.1.8-unsigned.dmg` (2,577,792 bytes,
  SHA-256 `4497c4ee84dba6bbc1cd1696dd2c1fa54606e3290918e6a682b9614cc3723cfa`)
  and `Sethu-1.1.8-android.apk` (947,423 bytes, SHA-256
  `71e20edd9493322c944ba006a77628299c6ce9e8fae80eedc2600a47468e9d80`); both
  carry fingerprint `22648fdb325dc3cd2422` (macOS 1.1.8 build 10, Android
  versionName 1.1.8 versionCode 10).

## [1.1.7] - 2026-12-24

### Added

- **Android redesign:** frosted-glass top header (blurred gradient backdrop,
  60% glass tint, light border, soft shadow, opaque Sethu/Connection text +
  History/Refresh pill buttons), smooth gradient ripple buttons, elevated
  rounded cards, bottom navigation with Devices / Transfer / Settings / Help
  tabs, dedicated Transfer-from-phone-to-Mac page (text, link, clipboard, file,
  target status, received folder, recent transfer activity), selectable app
  themes (Light, Dark, Ocean, Sunset, Forest) persisted and applied app-wide,
  History dialog, and Help page.
- **Android contacts permission UX:** foreground Contacts permission popup or
  high-priority notification (`Allow contacts sync`) when the Mac requests
  contacts; tap notification deep-links to prompt; granting permission
  proactively sends UID/timestamp list to connected paired Macs; Settings
  includes Allow contacts sync control.
- **macOS:** smooth rounded button border shape + upgraded Glass button style
  (gradient translucent fill, light outline, soft shadow, press scale), full
  width/leading alignment for connected-device detail sections/cards.

### Fixed

- **macOS Keychain prompts eliminated:** default CertificateStore uses only
  0600 files in Application Support; process-wide Keychain prompt guard
  disables UI at startup; temporary TLS identity keychain explicitly unlocked
  and configured never to lock on sleep/time interval; prepareForTLS runs before
  every handshake including offline reconnects.
- Android Contacts sync no longer requires keeping the app open in the
  foreground before access can be granted.

### Tests

- macOS **173/173**, Android **53/53** tests pass; emulator screenshots verified
  redesigned Devices/Transfer/Settings/Help tabs, live Light→Dark theme switch,
  frosted header, smooth pill buttons and Contacts permission dialog/deep link.
- Release `v1.1.7` artifacts: `Sethu-1.1.7-unsigned.dmg` (2,572,836 bytes,
  SHA-256 `c093a98c4e169142a95ec1fb73e7a76b0aab50029afc0426fbc91dd4b99d61d2`)
  and `Sethu-1.1.7-android.apk` (946,755 bytes, SHA-256
  `713afb4125e7aa35156551a9021255898b011c3c0118205a7dca935045937c72`); both
  carry fingerprint `7344c4d016577a5a3c94` (macOS 1.1.7 build 9, Android
  versionName 1.1.7 versionCode 9).

## [1.1.6] - 2026-12-23

### Fixed

- **Add device by IP / manual endpoints (HIGH):** removed synthetic
  `manual:host:port` devices; manual endpoints are tracked separately with a
  sidebar list + Remove control, unicast discovery triggers real identity
  registration, and Connect uses real protocol device IDs (`DiscoveryService`,
  `DeviceManager`, `AppModel`, `ContentView`).
- **Glass theme button contrast (MEDIUM):** `GlassReadableButtonStyle` /
  theme-aware modifiers give standard and bordered buttons dark translucent
  fills with light labels over frosted panels; picker/control contrast uses
  light appearance in Glass.
- **Stale plugin error banner (MEDIUM):** per-device `lastPluginErrorDeviceId`
  scoping + `pluginError(for:)`/`clearPluginError(for:)`, cleared on
  connection/pairing/disconnection/selection; SMS panel requests only when
  connected+paired+supported and retries on pairing/connection changes.
- **Outgoing Reveal (LOW):** outgoing `ShareTransfer.sourceURL` retained;
  Reveal selects the source file in Finder.
- **Android device name field (LOW):** Save writes the sanitized saved name
  back to `nameInput`; refresh syncs external name changes; toast reports the
  normalized value.
- **Help pairing code copy (LOW):** now 8-character.
- **Ping shortcut consistency (LOW):** Device → Ping Selected Device uses ⇧⌘P
  and targets the selected connected device; duplicate detail shortcut removed;
  menu-bar Pair disabled while disconnected.
- **Connectivity header noise (LOW):** `ConnectivitySummaryFormatter` hides
  UNKNOWN/IWLAN/zero-strength entries, avoids duplicate UNKNOWN, formats clean
  names/types.
- **SFTP panel stale credentials (LOW):** `sftpConnectionUpdated` carries
  `SFTPConnectionInfo`; `DevicePluginState.sftpConnectionInfo` drives the panel
  directly, updating on restarted sessions.
- **Offline Connect/Pair actions (LOW):** Connect/Connect Now gated on known
  address/port with waiting guidance; `DeviceManager.connect` throws
  `missingEndpoint`; disconnected unpaired devices cannot trigger Pair from
  context/menu-bar menus.
- **Android manual hosts (LOW):** `SethuCore.normalizeManualHost` validates and
  normalizes hosts/ports; invalid input keeps field text with inline error +
  Toast; persisted hosts render with Remove buttons.

### Tests

- macOS **173/173** unit tests pass; Android **53/53** JVM unit tests pass.
- Release `v1.1.6` artifacts: `Sethu-1.1.6-unsigned.dmg` (2,565,636 bytes,
  SHA-256 `ecc72923ffaccd0de84480ba72bafa788d63fd4b1696c72da25623cc5fa6cadc`)
  and `Sethu-1.1.6-android.apk` (938,295 bytes, SHA-256
  `a8429906b9566f5c599acb81ca2fdc7beff6395112793de36f8294c5ef35cfad`); both
  carry fingerprint `dccd66d6c75d78d4d9ad` (macOS 1.1.6 build 8, Android
  versionName 1.1.6 versionCode 8).

## [1.1.5] - 2026-12-23

### Changed

- Refreshed release with the in-app update feature from 1.1.4 (macOS 1.1.5
  build 7 / Android 1.1.5 versionCode 7, fingerprint
  `986932b11d39c06b8841`) so v1.1.4 apps can upgrade entirely in-app via
  **Update Now**. macOS **169/169**, Android **52/52** tests pass.
- Release artifacts: `Sethu-1.1.5-unsigned.dmg` (2,515,282 bytes, SHA-256
  `997e4a9983a5380a83f42ffe21002009c003fc3facd6b9669c6029193857f049`) and
  `Sethu-1.1.5-android.apk` (937,027 bytes, SHA-256
  `9eb72b17e664228ad0ac008c29b9e5d27821436297dec43330bc9bd821c1fcbc`).

## [1.1.4] - 2026-12-23

### Added

- **In-app updates (macOS + Android):** the available-update action is now
  **Update Now** and completes inside Sethu instead of opening a browser.
  - macOS `MacUpdateInstaller` + `InAppUpdateError`/`PreparedUpdate`:
    downloads the published DMG with `URLSession`, verifies GitHub asset SHA-256
    digest, mounts read-only with `hdiutil`, validates the enclosed `Sethu.app`
    version/build/fingerprint and code signature, stages it beside the installed
    bundle, then a detached helper waits for the old process to exit, swaps the
    app, clears quarantine and relaunches the new version. `AppModel` tracks
    `isInstallingUpdate`, reports errors in Settings, and `UpdateChecker` now
    parses asset `digest`/`size`.
  - Android `MainActivity`: **Update Now** checks
    `REQUEST_INSTALL_PACKAGES`/unknown-app permission, downloads the release APK
    on the update executor with progress, verifies the GitHub asset SHA-256
    digest (`UpdateChecker.computeSha256Hex`/`matchesSha256Digest`), stores it in
    app cache and opens the system package installer via the new read-only
    `ApkFileProvider` content URI (no `file://` exposure). Manifest declares the
    install permission and provider.
- Regression tests for in-app install success/failure and SHA-256 digest
  verification; macOS **169/169**, Android **52/52** tests pass.
- Release `v1.1.4` artifacts: `Sethu-1.1.4-unsigned.dmg` (2,515,274 bytes,
  SHA-256 `fdf5a9a6d1dd8ec499935239185dcc5f32c74fa09d6c7be5c72273e0415c74e4`)
  and `Sethu-1.1.4-android.apk` (937,023 bytes, SHA-256
  `27279f2b8236c86c76f977256c7c4c36737f0960f54c31060d8614d12ed19690`); both
  carry fingerprint `3252d241859871399c6b` (macOS 1.1.4 build 6, Android
  versionName 1.1.4 versionCode 6).

## [1.1.3] - 2026-12-23

### Fixed

- **Release-note marker parsing (macOS + Android):** parsers now skip malformed
  or example `sethu-release` marker text in the notes prose and continue scanning
  for the real metadata marker instead of stopping at the first marker-like
  substring. Supersedes v1.1.2.

- **In-app update check missed refreshed downloadables (macOS + Android):** the
  checkers only compared the marketing version/tag, so refreshing DMG/APK assets
  with new changes (same version, higher build/versionCode, or rebuilt source)
  still reported “up to date”. macOS now compares `CFBundleVersion` and Android
  compares `versionCode`; both also compare an embedded source fingerprint so a
  re-uploaded downloadable with the same version/build is offered as an update.
- **Release metadata for update checks:** `package-release.sh` and
  `build-android.sh` embed a deterministic source fingerprint (`SethuBuildFingerprint`
  in Info.plist / `BuildConfig.SETHU_BUILD_FINGERPRINT` in the APK), write
  `dist/release-metadata-<platform>.json`, and place a hidden
  `<!-- sethu-release: {...} -->` marker in `docs/release-notes.md`. The GitHub
  release workflow merges both platforms’ metadata into the published release
  body (including `gh release edit` when refreshing an existing tag). Parsers
  fall back to the human-readable `macOS X (build N)` / `Android X (versionCode N)`
  line in older release notes such as v1.1.1.
- **XcodeGen plist overwrite:** moved `SethuBuildFingerprint` into
  `project.yml` `info.properties` so `xcodegen generate` no longer erases the
  key from `Resources/Info.plist` during release builds.
- **Version display cleanup (macOS + Android):** Settings and update status
  text no longer show the internal build count (removed `(3)` / `(build N)` /
  `(versionCode N)` from user-facing labels). They show the marketing version
  only: e.g. “Sethu 1.1.1”, “Sethu 1.1.1 is up to date.” and “Update available:
  Sethu 1.2.0.” Build/versionCode and fingerprint remain internal comparison
  fields so refreshed downloadables are still detected.
- **`bump-version.sh` now requires a strictly greater marketing version:**
  updated downloadables must use a new version (not just a new build count) so
  installing the update visibly changes the version shown in the app.

### Tests

- macOS: **167/167** unit tests pass (added marker/human build parsing,
  malformed/example marker skipping, same-version newer-build,
  refreshed-fingerprint, prerelease, AppModel newer-build, and
  version-display-without-build tests); live GitHub checks verified 1.1.0/1.1.1
  → update available, 1.1.3 build 5 matching fingerprint → up to date, refreshed
  fingerprint → update available; live Settings UI shows “Sethu 1.1.3 is up to
  date.” with no build suffix.
- Android: **51/51** JVM unit tests pass (build/versionCode + fingerprint +
  human-readable versionCode parsing + example-marker skipping tests; update
  text has no build count).
- Release `v1.1.3` artifacts: `Sethu-1.1.3-unsigned.dmg` (2,486,496 bytes,
  SHA-256 `5dd6bab63d8494f1b06c53c23d2dfd5780b9ae09e9d59a4239e083be82b2b3b4`)
  and `Sethu-1.1.3-android.apk` (933,231 bytes, SHA-256
  `240242f4516a6096b27efd8bf06a40c76853ec01526de378847748ffdba190d0`); both
  carry fingerprint `285c2479df518d5d6a07` (macOS 1.1.3 build 5, Android
  versionName 1.1.3 versionCode 5).

## [1.1.1] - 2026-12-22

### Fixed

- **TLS handshake timeout (HIGH):** `TLSChannel.handshake` now enforces a wall-clock deadline (`TransportError.tlsHandshakeTimedOut`) instead of retrying `errSSLWouldBlock` forever when a peer stalls or its socket receive timeout fires; connect/accept pass their configured timeout and payload sender accepted sockets get a bounded handshake timeout. Prevents stuck "Connecting…" UI, leaked tasks/threads, and reconnect starvation.
- **Offline unpair on macOS (MEDIUM):** `DeviceManager.unpair` now works without an active pairing session (removes stored trust, clears plugin settings, cancels reconnect/connect tasks, marks device unpaired and emits `.unpaired`); `AppModel.unpair` surfaces errors instead of silently swallowing them.
- **Filename sanitizer bounds (MEDIUM, Swift + Android):** `ShareFilenameSanitizer`/`ShareSupport.sanitizeFilename` now cap by UTF-8 bytes (200-byte default) and never let an oversized extension bypass the cap or split grapheme clusters/surrogate pairs, preventing >255-byte received filenames that fail to save.
- **Android MPRIS timeline units (MEDIUM):** `MprisSupport.stateBody` now sends `pos`/`length` in milliseconds (protocol requirement) via `MprisProtocol.putPlaybackTiming` instead of multiplying by 1000; `Seek` remains microseconds and `SetPosition` milliseconds.
- **Large-file share OOM (MEDIUM):** macOS payload sending streams files from disk in bounded 64 KiB chunks (`TransportLink.sendFilePayloadPacket`, `DeviceManager`/`PluginContext` plumbing, `SharePlugin`) instead of loading up to 2 GiB into `Data`; progress, cancellation and exact declared-size verification retained.
- **Mixed share.request fields (LOW):** empty `text`/`url` fields or unsupported URL schemes no longer block a valid filename payload in the same packet.
- **Reset All Data appearance (LOW):** reset now reapplies System appearance to `NSApp`/windows immediately.
- **Release versioning (HIGH):** added `scripts/bump-version.sh` to bump macOS `MARKETING_VERSION`/`CURRENT_PROJECT_VERSION` and Android `sethuVersionName`/`sethuVersionCode` together; `package-release.sh`/`build-android.sh` now require matching source versions, pass/verify build number + versionCode (aapt2 check), and write order-independent combined `SHA256SUMS.txt`; release workflow rejects tags that do not match project/source versions.
- **In-app update checker hardening (MEDIUM):** macOS GitHub release parser now rejects non-version tags (matches Android) and trims tags; `AppModel.checkForUpdates` reports a comparison failure instead of offering a bogus update for a malformed latest version; added regression tests and live verification after releasing v1.1.1.

### Tests

- macOS: **158/158** tests pass (added stalled-handshake timeout, offline-unpair, streamed-file payload, mixed share-field and malformed update-version tests).
- Android: **48/48** JVM unit tests pass (added MPRIS timing units test and filename UTF-8 byte-cap tests); release APK builds with versionName 1.1.1 / versionCode 3 and verifies v2 signature.
- Release v1.1.1 published with `Sethu-1.1.1-unsigned.dmg` (2,476,045 bytes, SHA-256 `93d35c60eb121f431085a8a502751396ca3584d79093ede240d8055fd471d10e`) and `Sethu-1.1.1-android.apk` (932,375 bytes, SHA-256 `ee81744803270ff26a248a4a4ee0e6ebea5c47d0ac404709acc049060d4f9418`); v1.1.0 left untouched. Local Release app installed/launched at `/Applications/Sethu.app` (1.1.1 build 3).

## [1.1.0] - 2026-12-22

### Added

- **Theme fixes (2026-12-22):** System (“Follows macOS”) now resets both NSApp and window appearance reliably (removed SwiftUI preferredColorScheme override); Glass theme maps the default blue accent to white so selected theme cards, controls, borders and links remain visible on the frosted backdrop. Local Release app rebuilt/installed at `/Applications/Sethu.app`.
- **Theme gallery + Glass design:** Settings → Appearance now offers 8 selectable theme cards: System, Light, Dark, Glass (frosted ultraThinMaterial panels, white glass borders, blurred gradient light blobs), Midnight, Ocean, Sunset, Forest; plus 8 accent colors including Teal/Red. Custom GroupBox style, themed backdrop and NSApp appearance/tint apply immediately; local Release app rebuilt and installed to `/Applications/Sethu.app` (153/153 tests).
- **Appearance settings:** Settings → Appearance now offers Theme (System/Light/Dark) and Accent color (Blue/Purple/Pink/Orange/Green/Graphite), persisted via preferences schema v2 migration with immediate NSApp appearance + root tint application; PersistenceTests updated (153/153 macOS tests). Refreshed v1.0.0 DMG `443e505c...` (2,416,224 bytes).
- **Android/Mac phase 4:** Android in-app GitHub release update checker (version compare, APK/release links, status/error UI, UpdateCheckerTest 4), optional All-files-access full shared-storage SFTP root (MANAGE_EXTERNAL_STORAGE + legacy storage perms + UI button), and MPRIS album-art payload sending (`MprisAlbumArtSupport`, PNG/JPEG guard 2 MiB, payload TLS stream) with Mac MPRISPlugin receiving payloads (5 MiB limit, merge preserves art) and MediaPanel rendering album art; added MPRISAlbumArtTests (Swift 153/153), MprisAlbumArtSupportTest (4), UpdateCheckerTest (4), SftpSupportTest +2 (Android 47/47). Release workflow dispatched: Android job PASS; macOS job queued at test time while local package-release verified. Refreshed v1.0.0 assets: DMG `c3c35a42...` (2,399,994 bytes), APK `a2ecf4b4...` (932,323 bytes).
- **Android connectivity report:** advertises sethu.vitals.connectivity/request, sends cellular signal strengths (TelephonyManager SignalStrength level, data network type, carrier, slot) on paired connect/request/every 60s; pure ConnectivityReportSupport + 2 unit tests -> Android 37/37 tests; APK `a1566b25...` ( bytes) uploaded to v1.0.0.
- **Android parity phase 3:** real SFTP server using Apache MINA SSHD (`sshd-core` +
  `sshd-sftp` 2.21.0, slf4j-nop; random per-session user/password, password-only
auth, SFTP subsystem only, rooted app Downloads via VirtualFileSystemFactory,
  persistent app-private RSA-2048 host key, 30-minute cleanup/session stop,
  Android PathUtils user-home resolver fix) plus `sethu.vault.sftp` response
  matching Swift; MPRIS protocol parser + shuffle/loop/albumArtUrl reporting and
  custom-action handling. Added SftpSupportTest (4), SftpServerIntegrationTest
  (real MINA server auth/write/read/list/traversal/host-key), MprisProtocolTest
  (4) -> Android tests 35/35; emulator smoke passed; APK `879ca4fd...` (922,399
  bytes) uploaded to v1.0.0. Album-art payload remains unsupported; shuffle/loop
  depend on media app extras/custom actions.
- **Android parity phase 2:** file payload sharing both directions (TLS payload
  channel, sanitized/collision-safe Downloads save, 2 GiB guard, TLS client/server
  cert CN + pinned SPKI validation), SMS/MMS attachment request + payload send,
  MMS metadata in conversations, Presenter pointer pad + stop, Drawing tablet
  digitizer session/stylus events, SFTP request now returns explicit
  not-available error (server needs external dependency). Added PayloadChannelTest
  (2 real TLS payload tests) + PayloadParityTest (7) -> Android tests 26/26;
  refreshed APK `b07a1de5...` uploaded to v1.0.0.
- **Android plugin parity + UX release refresh:** Android now handles System Volume
  (`systemvolume` sinkList/volume/mute), Contacts vCard sync (UID/timestamps +
  vCards with READ_CONTACTS), SMS conversations/history/send (READ_SMS/SEND_SMS
  + SMS permission button), MPRIS player list/state/transport controls via
  MediaSessionManager, Run Commands built-ins (Ring/Vibrate), Remote Input
  mousepad touchpad/keyboard UI and keyboardstate, and Share text/URL handling;
  offline tests added (`PluginParityTest`, Android total 17/17). Caller ID uses
  legacy PhoneStateListener + PhoneLookup contact names; Device Admin lock works;
  onboarding sheet/live permission refresh, selected-row white-on-blue, aligned
  right-hand toggles, single test-notification button, capability notices and
  structured packet diagnostics included. Refreshed v1.0.0 artifacts: DMG
  `2b7d4306...` (2,416,722 bytes), APK `a21e563f...` (135,008 bytes).
- **Onboarding & plugin UX/audit pass:** first-launch onboarding sheet
  (`showOnboardingGuide` persisted via `sethu.onboardingCompleted`) with
  Continue button; live Accessibility/notification permission refresh (1 s task
  + app-activation notification) so granted Accessibility turns green
  immediately; selected device row on blue selection uses white status/icon
  instead of green; plugin toggles redesigned as right-aligned sequential rows
  with unsupported toggles disabled and reason shown; duplicate Send Test
  Notification removed from Notifications panel (kept in Quick Actions);
  Quick Actions gated by peer capability with clear error feedback; unsupported
  plugin panels show a capability/permission notice instead of dead controls;
  SMS thread selection requests conversation history; Contacts search field;
  DeviceManager logs remote identity capabilities, incoming/outgoing packet
  types, disabled/unhandled packets and missing-link send failures; AppModel
  plugin actions report disconnected/disabled/unsupported failures.
- **Caller ID + Android remote lock:** Android uses legacy
  `PhoneStateListener` when it can supply the incoming number (verified API 37
  emulator with READ_PHONE_STATE+READ_CALL_LOG), resolves contact names via
  READ_CONTACTS PhoneLookup for incoming/missed calls and sends `contactName`;
  missed-call numbers remain CallLog-backed. Android Device Admin receiver
  (`SethuDeviceAdminReceiver`, force-lock policy) + `sethu.sentinel.lock.request`/
  `sethu.sentinel.lock` handling (lockNow, lock state reporting) and Enable lock
  device UI button; capabilities advertise lock.request/lock. Verified emulator
  device admin lock from `setLocked` request and incoming number events.
- **Incoming/missed call sync (Android telephony plugin + Mac call UI):**
  Android now advertises `sethu.people.telephony` (outgoing) and
  `sethu.people.telephony.request_mute` (incoming) and uses `TelephonyCallback`
  (API 31+) / `PhoneStateListener` (API 26–30) with a `CallStateTracker` state
  machine to send `ringing`, `missedCall`, and `talking` events with `isCancel`
  cleanup packets. Missed-call numbers are resolved from CallLog when Call log
  permission is granted; Mac receipt of ringing/talking pauses/resumes media via
  the existing PauseMusicPlugin, TelephonyPlugin presents call notifications,
  the device header shows the current call state (cleared on cancel), and
  **Mute Ringer** sends `telephony.request_mute`, which mutes the Android ring
  stream/ringer mode for the ringing call and restores the previous volume/mode
  afterward. Android manifest/UI add Phone state + Call log + Modify audio
  permissions and an **Enable call sync** button. Added 5 `CallStateTrackerTest`
  cases (Android total 13/13); emulator + TLS test-peer verification covered
  incoming/missed/answered/ended sequences, missed-call caller number, ringer
  mute, and volume restore; `Sethu Android peer integration` passes 25/25;
  README/AGENTS/test matrix updated. Refreshed release artifacts uploaded to the
  GitHub `v1.0.0` release.
- **In-app update checker (Settings → Updates):** shows the current Sethu
  version/build and checks the public GitHub `releases/latest` endpoint for a
  newer release. Displays checking progress, up-to-date, update-available
  (version + Download Update / Release Notes actions), and friendly network/API
  error states. Version comparison is numeric (`1.10.0 > 1.9.0`), and DMG asset
  selection prefers a signed DMG over an unsigned fallback. Added 10 unit tests
  (`UpdateCheckerTests`) covering version parsing/ordering, release JSON/asset
  parsing, HTTP/network error mapping, URLProtocol fetch headers, and AppModel
  state transitions.
- **Android companion app (`Android/`, package `com.maker224.sethu`):** native
  Java implementation of Sethu protocol v8 with UDP discovery + manual
  add-by-IP, TCP listener 1716–1764, BSD/Java TLS mutual authentication using a
  persistent on-device RSA-2048 certificate (`CN=deviceId`), pairing
  verification code/accept/reject/timeout/unpair, certificate pinning and
  automatic reconnect, foreground service for background connectivity, and
  Ping, Battery, Clipboard, Notifications (Android `NotificationListenerService`
  forwarding/cancel plus Mac notification display/reply/actions), and Find My
  Phone ring/stop plugins. Single-screen programmatic UI with pairing codes,
  device cards, manual host, clipboard/test/ring actions, notification-access
  button and activity log. Gradle 8.11.1 wrapper + AGP 8.9.2, release build
  script `scripts/build-android.sh`, 8 JVM unit tests, reproducible live test
  `Sethu Android peer integration`, Swift transport peer
  `Sethu Android peer harness`, and CI/release workflow jobs that build and attach
  the APK. See README and `docs/release-notes.md`.

### Changed

- Branding: replaced remaining user-visible “Sethu” text in the macOS app
  (Permissions & Onboarding and empty-device prompts) and Android UI with
  **Sethu**. Sethu protocol identifiers (`sethu.*`), KDC* internal
  type names, and compatibility documentation remain unchanged.
- Permissions & Onboarding: removed the Accessibility **Re-check** button and
  the Notifications **Request Permission** button; Notifications now shows a
  green ready signal with the permission status caption and keeps **Open
  Notification Settings**.

### Fixed

- HIGH: UDP discovery broadcast now includes `deviceName`/`deviceType` (and
  empty capabilities), accepted by official Sethu 26.08.2 (verified live).
- MEDIUM: initial plugin state is resent after first pairing via
  `PacketPlugin.devicePaired`; official peer battery updates automatically.
- LOW: `runcommand.output` packets are only sent when the peer advertises the
  capability; local output events and command execution unchanged.
- MEDIUM: TCP listener no longer sets `SO_REUSEADDR`, preventing IPv4/IPv6
  duplicate port 1716 binding and reliably falling back to 1717.
- HIGH: `JSONValue` uses safe finite/exclusive numeric bounds; malformed large
  integers (Int64.max / 2^63) from LAN/peer packets no longer trap or crash.
- HIGH: `PairRequest.isFresh` uses overflow-reporting timestamp arithmetic;
  `Int64.min` pair packets from unpaired peers no longer trap.
- HIGH: SMS attachment receive enforces a maximum size (100 MB default) and
  payload `reserveCapacity` is capped at 16 MB; huge payloadSize cannot OOM/crash.
- HIGH: `SystemCommandExecutor` no longer blocks in `Process.waitUntilExit()`;
  uses a termination-handler continuation and passes repeated/concurrent stress.
- HIGH: `TLSChannel` concurrent `SSLRead`/`SSLWrite` could corrupt SecureTransport
  and SIGABRT during reconnect/plugin traffic; all SSLContext access now uses a
  single `ioLock`, post-handshake TLS is non-blocking with `poll` waits outside
  the lock, and `readRaw` retry is iterative.

### Verified

- UX/audit pass: macOS 149/149 tests pass; Android 13/13 tests and 25/25 live
  regression pass; emulator verified incoming caller number `5551234`, contact
  name lookup path, Device Admin lock request (`Unauthorized` lock screen shown
  after setLocked) and lock/mute/call UI states; Release app rebuilt/installed.
- Android: 47/47 JVM unit tests pass (`ProtocolUnitTest` 8 + `CallStateTrackerTest` 5); `./Sethu Android peer integration` passes
  25/25 checks on a fresh install of the call-sync `dist/Sethu-1.0.0-android.apk`
  against the official Sethu 26.08.2 daemon (discovery, TLS connect,
  pairing code match + pin, pinned reconnect after restart, battery both ways,
  ping both ways, notifications/test/listener, Find My Phone ring/stop, remote
  unpair). Additional test peer + Swift KDC transport checks covered inbound
  TCP/TLS from the Mac side, incoming pairing, clipboard both ways, and
  Mac→Android notification display/cancel. Call-sync emulator test verified
  incoming/missed/answered/hangup telephony events, missed-call caller number,
  ringer mute and volume restore.
- 153/153 macOS unit tests pass (including 10 update-checker tests, 4 MPRIS album-art tests, break/adversarial tests and concurrent TLS and command-executor stress tests); Android adds 47/47 JVM unit tests.
- Live integration against official Sethu 26.08.2 desktop daemon passed 3
  consecutive runs (Phase 0 1/1, Phase 1 5/5, Phase 2 27 passed / 0 failed /
  2 skipped, no unsupported run-command output warnings).
- Refreshed release artifacts (2026-12-22, onboarding UI tweak + Sethu branding
  + in-app update checker + call sync): `dist/Sethu-1.0.0-unsigned.dmg`,
  2,355,095 bytes, SHA-256
  `9c0c5d7b1f785322953591ee074e1a1ee3b4ce1e77da882c1ba46cb0f7ce3e3e`;
  `dist/Sethu-1.0.0-android.apk`, 116,432 bytes, SHA-256
  `2ab0eb5af55bed904ed50f3f66139f654de01f4904273608af25d842588d5a6d`.
  Combined `SHA256SUMS.txt` verified, DMG codesign/mount/version/icon/launch
  smoke passed, APK Signature Scheme v2 verified, both uploaded to the GitHub
  `v1.0.0` release and downloaded checksums verified.

## [1.0.0] - 2026-12-21

### Added

- Native SwiftUI/AppKit macOS app implementing Sethu protocol v8
  (packet codec, identity, RSA-2048 certificates, TLS StartTLS transport with
  certificate pinning/TOFU, UDP + mDNS discovery, manual add-by-IP, pairing
  verification code/state machine, auto-reconnect and wake handling).
- Plugin framework and plugins: Ping, Battery, Clipboard, Connectivity Report,
  Share & Receive (files/text/URLs with progress/cancel/safe filenames), Notification
  sync/reply/actions, Find My Phone / Find This Device, Lock Device (opt-in),
  Run Commands (local allowlist + streamed output), MPRIS remote, Pause Music
  during calls, System Volume, Mousepad/Remote Keyboard, Presenter, Digitizer,
  Telephony, SMS, Contacts, SFTP, Screensaver Inhibit.
- Native UI: sidebar device list, device detail header/quick actions/plugin
  toggles, all plugin panels, pairing sheet, transfers view, settings, permissions
  onboarding, help, and `MenuBarExtra`.
- Persistence: versioned `preferences.json` with migration and corrupt-file
  recovery, Keychain-first certificate storage with 0600 file fallback, pinned
  paired-device store, plugin settings, contacts cache, command allowlist,
  incoming folder, appearance, device name/type, launch at login (`SMAppService`).
- Release tooling: 1024 px macOS app icon set, Release DMG with
  drag-to-Applications layout and checksums (`scripts/package-release.sh`),
  GitHub release workflow (optional Developer ID signing/notarization or clearly
  labeled unsigned DMG), README and release notes.
- Testing: 121 unit tests, reproducible live harness/script against official Sethu
  Connect 26.08.2 desktop daemon (`Sethu peer integration`), manual matrix
  in `docs/test-matrix.md`.

### Known issues

- HIGH: UDP discovery broadcast identity omits `deviceName`; official Sethu
  26.08.2 rejects it as invalid and does not initiate a connection. Swift can
  still discover/connect from its own side. Fix pending before public release.
- MEDIUM: initial battery state is sent before pairing and not resent after first
  pairing until battery state changes or a manual refresh.
- LOW: `RunCommandPlugin` sends `sethu.studio.runcommand.output` to peers that did
  not advertise the capability (official desktop daemon logs a discarded-packet
  warning; command execution still succeeds).
- MEDIUM: TCP listener can bind IPv4 1716 alongside the official daemon's IPv6
  wildcard listener when both run on the same Mac, intermittently preventing the
  outgoing connection/pairing; logged as `FBBB1FV6`.
- Headless official-daemon clipboard/share-text host assertions and Android-only
  plugin live interop remain to be exercised manually on a device/emulator; see
  `docs/test-matrix.md`.

### Notes

- 1.0.0 local release artifacts are ad-hoc signed and clearly labeled
  `-unsigned` because no Developer ID Application certificate is installed on
  the build machine. See `docs/release-notes.md` for installation instructions.
