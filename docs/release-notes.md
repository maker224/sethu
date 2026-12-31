# Sethu 1.2.2 — Full-Width Detail Layout, Reliable Lock, File Delivery Confirmation & Peer-Aware Ring

**Release date:** 2026-12-31
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion; Windows 10/11 x64 for the Windows app
**Version:** macOS 1.2.2 (build 32) · Android 1.2.2 (versionCode 32) · Windows 1.2.2 (build 32)

This release fixes five UI, session-management and cross-device reliability issues across macOS and Android.

## What changed

### macOS — full-width detail layout + sidebar device dedupe

- Removed `maxWidth` caps on main detail surfaces (Spatial Bridge/device detail, Context Rules, Sethu Quick Actions, Transfers, Pasteboard Timeline, Focus Feed, Help) with balanced 20–24 px horizontal padding so pages use the full window width.
- Sidebar `Devices` now dedupes by canonical `deviceId` and normalized identity (case/diacritic-insensitive name + compatible type). A live connected session always wins and suppresses stale offline/disconnected/failed duplicates, so a phone such as `SM-S938B` displays once. If a selected stale row is merged away, selection follows its active canonical row instead of showing "Device not found".

### macOS — Connection card is fallback-only

- The manual `Connection` card (`Connect`, `Unpair`, `Waiting to reconnect…`) no longer appears during normal discovery, connecting or an active connection. `ConnectionCardPolicy` shows it only after a hard failure (failed/timeout/refused/TLS error) or once an offline peer exceeds the reconnect grace period (20 s).
- Pair/Unpair/Refresh Peer State/Connect Now remain available from the device header ellipsis menu; sidebar context menu still provides Pair/Ping/Ring/Unpair.

### macOS — sidebar safe area

- Added a 42 px top inset above the sidebar `List` so the `Devices` heading and the top selected device row never clip or slide under the traffic lights/titlebar/sidebar toggle.

### macOS + Android — Lock Device fixed

- macOS `LockDevicePlugin` now selects the best advertised channel: `sethu.sentinel.lock.request` first, `sethu.automation.event` (`rule: "lock"`) fallback, then legacy `kdeconnect.lock.request`. Incoming legacy/automation lock events are handled; `kdeconnect.lock[.request]` is accepted only for this explicit fallback.
- Android handles sentinel lock requests, legacy `kdeconnect.lock.request`, and automation `lock` events; a state query (`requestLocked: true` without `setLocked`) never locks the phone. Missing Device Admin locks are rejected with explicit feedback: `lockResult: false` replies, an event log entry, and a high-priority permission notification telling the user to enable Sethu Sentinel Device Admin.
- A state request that lacks `setLocked` no longer accidentally locks Android. macOS surfaces `.lockResult` failure with an explicit error message/plugin error instead of a silent no-op.

### macOS + Android — file received confirmation + sender delivery ack

- After a received file is completely written and size-verified on disk, the receiver immediately shows `Received <filename> from <device>`: macOS displays a frosted confirmation HUD with `Open` and `Reveal` actions plus an optional system notification `sethu-file-*`; Android shows a toast, a high-priority `File received` notification with `Open`/`Reveal` actions, and marks the transfer `Received · verified`.
- New capability-negotiated `sethu.vault.share.received` ack carries the transfer id, filename, size and receive timestamp. macOS and Android send it after verification (only when the peer advertises support); senders update their transfer state from `Sent · confirming…` to `Delivered` with `Delivered <filename> to <device>` feedback. Pending acks that race ahead of local completion records are remembered and applied when the transfer finishes.
- Transfer history persists `deliveredAt` (macOS) / `deliveryConfirmed` (Android).

### Android + macOS — peer-aware Ring labels

- Hardcoded `Ring Phone`/`Find Phone` labels are replaced by peer-aware labels: Mac→Phone shows `Ring Phone`, Android→Mac shows `Ring Mac`, Windows/desktop PC peers show `Ring PC`, with `Ring Tablet`/`Ring TV`/`Ring Device` fallbacks.
- Applied across macOS device detail quick actions, Spatial Bridge quick actions, menu bar popover/Quick Actions bar, Drop shelf, sidebar context menu, app menu; and Android Bridge quick actions, Remote quick actions bar, Quick Settings Tile action + labels, widget (small and wide, including tap action), with a new ring widget icon/string.
- Menubar device/header projections now carry `deviceType`; Android bridge/widget/tile snapshots carry `peerType` and `ringLabel`.

## Tests

- macOS: **256/256** XCTest pass, including `DevicePresentationTests` (dedupe connected-over-offline/failed, normalized identity merge, distinct types, fallback-only Connection card timing), `PeerAwareRingAndFileConfirmationTests` (peer-aware labels + file-received confirmation state), `FindLockTests.testLockFallbackUsesAutomationAndLegacyChannels`, and protocol validation tests for the explicit legacy lock fallback.
- Android: **107/107** JVM tests pass, including new `RingAndFileSupportTest` (peer-aware Ring labels, tile/widget action labels, received/delivery confirmation text and transfer states); `:app:lintRelease` 0 errors.
- Release builds: macOS DMG and Android release-signed APK built and verified. Windows 1.2.2 (code unchanged beyond version metadata) built via CI with Core 40/40, preview exe + installer, and silent install/uninstall smoke test.

## Downloadables

- `Sethu-1.2.2-unsigned.dmg` — macOS app, ad-hoc signed. 3,880,266 bytes. SHA-256 `2825afdfb26d281f49a73d79763ab805aaed7b98a868603a593c110ce4ba344d`
- `Sethu-1.2.2-android.apk` — Android companion, release-signed. 1,083,007 bytes. SHA-256 `452fab7bdc36cb924d1ea01917d508fffdc37e271cb559badd863415ef42a7a2`
- `Sethu-1.2.2-win-x64-preview.exe` — Windows preview app. 45,325,661 bytes. SHA-256 `ae94c999b329cf4c7365a97c7f08b52a47d691dc33ce306aa4468ce309fff4ea`
- `Sethu-Setup-1.2.2-win-x64.exe` — Windows Inno Setup installer. 40,546,128 bytes. SHA-256 `2ce73be705fbd632b8d9f76a66d60bab47e60a9a2a5c1a0d47a79e84c06261ea`
- `SHA256SUMS.txt` — combined checksums for all four files; `SHA256SUMS-windows-preview.txt` for Windows files.

Source fingerprint: `1e117a3a15bb7778323d`.

Verification marker: `1e117a3a15bb7778323d`

<!-- sethu-release: {"android":{"build":32,"fingerprint":"1e117a3a15bb7778323d","version":"1.2.2"},"macos":{"build":32,"fingerprint":"1e117a3a15bb7778323d","version":"1.2.2"}} -->
