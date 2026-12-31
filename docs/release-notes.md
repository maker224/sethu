# Sethu 1.2.4 — Lock Device Response-Timeout Fallback & Isolated Sidebar Rendering

**Release date:** 2026-12-31
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion; Windows 10/11 x64 for the Windows app
**Version:** macOS 1.2.4 (build 34) · Android 1.2.4 (versionCode 34) · Windows 1.2.4 (build 34)

Follow-up fix after 1.2.3: why Lock Device still sometimes failed and why the sidebar could still react to lock updates.

## Root causes found

- **Lock Device:** 1.2.3 sent `kdeconnect.lock.request` and returned as soon as the TLS write succeeded. Android builds that had not yet updated to the new parser silently ignored that legacy packet, so macOS waited forever or showed "request sent" without ever trying `sethu.sentinel.lock.request` / `sethu.automation.event`. An older Android `lockResult: false` reply also lacked `lockError`, producing only the generic error instead of the required permission message.
- **Sidebar stability:** `ContentView` still observed the full `model.devices` array (device-detail existence check, selection reconciliation, sidebar projection), so any lock/plugin-state snapshot still re-evaluated the entire `NavigationSplitView`, including the sidebar `List`. Status updates also lived in the same view body as the list.

## Fixes in 1.2.4

### macOS Lock Device — response-aware fallback

- `LockDevicePlugin.lockPeer` now waits for an actual peer `lockResult`/`isLocked` response after each channel. If a peer silently ignores `kdeconnect.lock.request` (`{"setLocked": true}`) for 1.5 s, macOS automatically falls back to `sethu.sentinel.lock.request`, then `sethu.automation.event` (`rule: lock`). Send failures, response timeouts and fallback attempts are logged with `os.Logger`.
- This makes Lock Device work with both older Android builds (which understand the sentinel packet) and the new 1.2.3/1.2.4 Android receiver (which understands the legacy packet + Accessibility/Device Admin lock).
- Any incoming `lockResult: false` without a reason, or a timeout across all channels, is surfaced as the exact inline message **`Enable Lock Screen permission on <device>`** (for example `Enable Lock Screen permission on CPH1933`) instead of a generic failure or indefinite "request sent".
- Successful peer responses still update `Peer unlocked` → `Peer locked`; send failures remain surfaced inline and logged.
- Android 1.2.4 keeps the 1.2.3 receiver: `kdeconnect.lock[.request]` parsing, `SethuLockAccessibilityService` (`GLOBAL_ACTION_LOCK_SCREEN`, Android 9+) with `DevicePolicyManager.lockNow()` fallback, permission-required status/error packet, toast + actionable notification, Settings permission buttons, and `isLocked: true, lockResult: true` after locking.

### macOS sidebar — fully isolated from lock/plugin updates

- `AppModel` now maintains a stored `sidebarDevices: [SidebarDeviceItem]` projection updated only when a sidebar-visible field changes (id, name, type, paired, connection state, battery, manual-connect availability). Lock state/result changes never modify it.
- `ContentView` no longer reads `model.devices`; the detail switch moved into `DetailRouterView`, and the add-by-IP/status footer moved into `SidebarFooter`. A lock update now invalidates only the detail/footer subviews, never the `NavigationSplitView` body or sidebar `List`.
- Selection reconciliation listens to `sidebarDevices`, preserves any existing valid selection, and auto-selects only once.
- Titlebar protection from 1.2.3 remains: no scroll container uses `.ignoresSafeArea`; only static window/theme backgrounds do. The sidebar `List` and every detail `ScrollView` are clipped below the 52 pt native toolbar band.

## Verification

- macOS: **267/267** XCTest pass, including new tests for waiting for a peer response instead of returning on send, silent-legacy fallback to sentinel, no-response across all fallbacks surfacing `Enable Lock Screen permission on CPH1933`, and generic legacy `lockResult: false` publishing the permission event.
- Android: **110/110** JVM tests pass; `:app:lintRelease` 0 errors.
- Debug/Release UI screenshots re-checked for titlebar-safe layout; sidebar selection and scroll unchanged by lock quick action.
- **Environment limitation:** the physical CPH1933 was offline/unreachable during this pass (`nc` to 192.168.0.100:1716 timed out; no ADB device and wireless ADB refused), so live Lock Device locking/permission prompt could not be exercised on the phone. Compatibility fallback is covered by unit tests against simulated silent legacy and sentinel-response peers.

## Downloadables

- `Sethu-1.2.4-unsigned.dmg` — macOS app, ad-hoc signed. 3,936,375 bytes. SHA-256 `1cbf913d183572e99bba6353c6a5ae3ed817d51d010b14d20a3b40210bff5e51`
- `Sethu-1.2.4-android.apk` — Android companion, release-signed. 1,086,527 bytes. SHA-256 `aea28eae54286dbbd492b96952f235e6157a80665fd405e7e993e792dc38990f`
- `Sethu-1.2.4-win-x64-preview.exe` — Windows preview app. 45,325,659 bytes. SHA-256 `c55e9d93ae597c045168129f2361fdec4be5568cb9eeecf8242bec20431af3fe`
- `Sethu-Setup-1.2.4-win-x64.exe` — Windows Inno Setup installer. 40,545,508 bytes. SHA-256 `acc575e9802ea63afccd3faa287cf94b3bcfcfbb2ee1ac09082e8ab3682b2f0a`
- `SHA256SUMS.txt` — combined checksums for all four files; `SHA256SUMS-windows-preview.txt` for Windows files.

Published by release workflow run `52907418178` (macOS, Android, Windows and publish jobs all succeeded).

Source fingerprint: `313083df49f912fa6dfd`.

Verification marker: `313083df49f912fa6dfd`

<!-- sethu-release: {"android":{"build":34,"fingerprint":"313083df49f912fa6dfd","version":"1.2.4"},"macos":{"build":34,"fingerprint":"313083df49f912fa6dfd","version":"1.2.4"}} -->
