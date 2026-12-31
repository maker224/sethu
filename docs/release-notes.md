# Sethu 1.2.3 — Titlebar-Safe macOS Layout, Stable Sidebar & Reliable Lock Device

**Release date:** 2026-12-31
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion; Windows 10/11 x64 for the Windows app
**Version:** macOS 1.2.3 (build 33) · Android 1.2.3 (versionCode 33) · Windows 1.2.3 (build 33)

This release fixes the recurring titlebar/sidebar overlap and Lock Device failures triggered by macOS quick actions.

## What changed

### macOS — titlebar-safe sidebar and detail content

- Removed the `MacWindowHeaderBackdrop` overlay that applied `.ignoresSafeArea(edges: .top)` above the split view. Only static window/theme background layers extend behind the titlebar now; no `ScrollView`/`List` uses `.ignoresSafeArea`.
- Reserved the standard 52 pt native titlebar/toolbar band at the top of both the sidebar and detail columns, then applied `.clipped()` to the sidebar `List` and every detail `ScrollView` (Device Detail, Transfers, Focus Feed, Pasteboard Timeline, Help).
- Scrolled rows and detail cards now stop cleanly below the red/yellow/green traffic lights, sidebar toggle and top-right Refresh button — verified with scrolled screenshots.

### macOS — quick actions never disturb sidebar selection or scroll position

- Added lightweight `SidebarDeviceItem` projection (identity, state, battery only): lock-state updates in `pluginState` no longer invalidate/reflow sidebar rows.
- Added `SidebarSelectionPolicy`: an existing valid selection is never changed by device snapshots, and the first device is auto-selected only once (never re-forced after user interaction or nil selection).
- Sidebar action feedback occupies a fixed-height status slot, so changing status text cannot resize the list or reset its scroll offset. Clicking Lock Device keeps CPH1933 selected and the current scroll position unchanged.

### macOS sender — exact lock packet, logging and surfaced send failures

- `LockDevicePlugin.lockPeer` now sends legacy `kdeconnect.lock.request` with exactly `{"setLocked": true}` first over the active TLS session, falling back to `sethu.sentinel.lock.request` and `sethu.automation.event` (`rule: lock`) only when the peer lacks legacy or the send fails.
- Every send attempt/failure is logged via `os.Logger`; send errors are thrown with channel detail and surfaced inline in Device Detail plus the sidebar status. The sender no longer reports success just because a packet was queued — `Peer locked`/`Locked <device>` now wait for the peer's real `lockResult`/`isLocked` response.
- Incoming `kdeconnect.lock`, `kdeconnect.lock.request`, sentinel and automation lock handling remains capability-checked.

### Android receiver — Accessibility lock action + Device Admin fallback + explicit permission feedback

- `NetworkPacket.parse` now accepts only the explicit legacy fallback types `kdeconnect.lock` and `kdeconnect.lock.request` (all other non-`sethu.*` types remain rejected).
- Added `SethuLockAccessibilityService` (Android 9+, no screen content access) to lock via `AccessibilityService.performGlobalAction(GLOBAL_ACTION_LOCK_SCREEN)`. If Accessibility is not connected, Sethu falls back to `DevicePolicyManager.lockNow()` when Device Admin is granted.
- If neither permission is available, Android does not fail silently: it replies `sethu.sentinel.lock` with `isLocked: false`, `lockResult: false`, `lockError: "permission_required"`, logs the failure, shows an actionable toast, and posts a high-priority notification with **Open Sethu** / **Accessibility** actions. Settings now has dedicated buttons for Lock Screen accessibility (preferred) and Device Admin (fallback).
- On success, Android emits `sethu.sentinel.lock` with `isLocked: true` and `lockResult: true`, so macOS updates `Peer unlocked` → `Peer locked`.
- macOS handles `lockError: "permission_required"` via `.lockPermissionRequired` and shows the inline message `Enable Lock Screen permission on CPH1933`.

## Tests

- macOS: **263/263** XCTest pass, including new lock tests for exact legacy packet/body, fallback on send failure with surfaced channel errors, permission-required response events, exact `Enable Lock Screen permission on <device>` copy, sidebar projection lock-state neutrality, selection preservation/one-time initial selection, and 52 pt titlebar inset contract.
- Android: **110/110** JVM tests pass, including new `LockSupportTest` (accessibility vs admin vs no-permission channel choice, permission message) and `ProtocolUnitTest` legacy lock packet acceptance/rejection; `:app:lintRelease` 0 errors.
- macOS Debug UI verification: scrolled Detail to the bottom (content clipped below toolbar), clicked Lock Device (sidebar selection/scroll stayed fixed), inline/status failure surfaced. No Android device/emulator or ADB is attached on this host, so live install/trigger on CPH1933 was not re-run; Android coverage is JVM tests, lint, release build and manifest/APK verification.

## Downloadables

- `Sethu-1.2.3-unsigned.dmg` — macOS app, ad-hoc signed. 3,939,401 bytes. SHA-256 `de30d3aa30135d970d4881e98399c38f81f8e5bbc96194947bd0556d69092d41`
- `Sethu-1.2.3-android.apk` — Android companion, release-signed. 1,086,519 bytes. SHA-256 `39a498907208ca83a939edff877a3a081b82b289362536e70ce7779e2d6c0ada`
- `Sethu-1.2.3-win-x64-preview.exe` — Windows preview app. 45,325,669 bytes. SHA-256 `4734598c90033f1061b70592c1634af3b1ae2b89ee3826ae0e0e4d821e0cd73e`
- `Sethu-Setup-1.2.3-win-x64.exe` — Windows Inno Setup installer. 40,545,349 bytes. SHA-256 `3ee16878135c8f4bc3a28e00d62a6bacc78339cd4053ac69e35c66244f27571d`
- `SHA256SUMS.txt` — combined checksums for all four files; `SHA256SUMS-windows-preview.txt` for Windows files.

Published by release workflow run `52888229814` (macOS, Android, Windows jobs all succeeded).

Source fingerprint: `a7fbce94f6f3492a2281`.

Verification marker: `a7fbce94f6f3492a2281`

<!-- sethu-release: {"android":{"build":33,"fingerprint":"a7fbce94f6f3492a2281","version":"1.2.3"},"macos":{"build":33,"fingerprint":"a7fbce94f6f3492a2281","version":"1.2.3"}} -->
