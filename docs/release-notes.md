# Sethu 1.1.28 — Notification Sync Reliability Fix

**Release date:** 2026-12-30
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion; Windows 10/11 x64 for the Windows preview
**Version:** macOS 1.1.28 (build 30) · Android 1.1.28 (versionCode 30) · Windows 1.1.28 (build 30)

This release fixes mirrored phone notifications being dropped or delivered silently, and a stale Focus Feed queued-summary banner.

## What was wrong

1. **Duplicate delivery on reconnect/resync.** When the Mac connected or requested active notifications, Android's `handleNotificationRequest` sent the same notification twice: once from its in-memory `outgoingNotifications` map and again from `getActiveNotifications()`. macOS received both packets and called `UNUserNotificationCenter.add` twice with the same identifier. The system cancelled the in-flight request (`Error Swift.CancellationError() in add pipeline`) or updated the delivered record with `present: false`, so no banner or sound appeared.
2. **Duplicate notification updates.** Android can call `onNotificationPosted` more than once for the same visible notification (notification updates/group refreshes), and each extraction generates a new `requestReplyId`. macOS treated the duplicate as a fresh presentation even though the visible content was identical to an already-active notification.
3. **Stale Focus summary.** If notifications queued while Focus/DND/Step Away were later cancelled or removed, the Feed still showed the "N alerts arrived quietly while Focus / DND was active" banner because `focusSummaryPending` was not cleared when the last queued ID disappeared.

## Fixes

- **macOS (`NotificationPlugin`):** tracks a visible-content presentation fingerprint per device + notification ID. A duplicate with the same visible content (even with a new `requestReplyId`) still updates the active record for replies and the Feed, but skips `presenter.present` so the in-flight macOS banner is not cancelled. Genuine content updates (for example a new message in the same WhatsApp conversation) still present. Cancel, dismiss, Focus/Step Away suppression and deactivate clear the fingerprint so redelivery later can present again.
- **Android (`SethuCore.handleNotificationRequest`):** sends each `statusBarKey` once per request across the in-memory outgoing records and the active-system-notification fallback, removing the duplicate packet source on reconnect/resync.
- **macOS (`AppModel`):** clears `focusSummaryPending` as soon as the last queued notification ID is removed, so the stale Focus summary banner disappears with the last queued item.
- **Tests:** added `NotificationTests.testDuplicateNotificationContentDoesNotPresentTwice` (duplicate resync with new reply ID presents once, updates active reply ID; new content presents again; cancel + redelivery presents again). macOS **247/247** tests pass; Android **104/104** JVM tests pass; Android lint **0 errors**.

## Included from 1.1.27

- Connection flipping root cause fix: macOS SecureTransport read callback now collects the exact TLS header/record bytes instead of returning a short `recv` as success (`tlsReadFailed(-50)` on fragmented Wi-Fi records). Verified live against phone 1.1.26.

## Downloadables

- `Sethu-1.1.28-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID notarized. 3,789,728 bytes. SHA-256 `85209702f1bcf2fc8f1d2a4b8b425539d1fa2a2895b8e9719c3083e535184cc3`
- `Sethu-1.1.28-android.apk` — Android companion, release-signed. 1,079,959 bytes. SHA-256 `91859284944511d3471d07bede0556f714a08cc175f210b23d17ba200f9adbbd`
- `Sethu-1.1.28-win-x64-preview.exe` — Windows preview app (self-contained x64), built by GitHub Actions CI. 45,308,889 bytes. SHA-256 `fa611d46b574b6cb0b678ab9ab768256e9881882bb9b8a79fdc2aec08405fd9d`
- `Sethu-Setup-1.1.28-win-x64.exe` — Windows Inno Setup installer, built by GitHub Actions CI. 40,529,694 bytes. SHA-256 `fc1efae680ea0f68756dbc0f70387605e882384e5f4ff71b39a0b985fe277922`
- `SHA256SUMS.txt` — combined checksums for all four files; `SHA256SUMS-windows-preview.txt` for Windows files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Tests

- macOS: **247/247** XCTest tests pass (including the new duplicate notification presentation test and 1.1.27 fragmentation tests); Release build succeeds.
- Android: **104/104** JVM unit tests pass; release APK builds and verifies as `versionName 1.1.28`, `versionCode 30`; `:app:lintRelease` 0 errors.
- Windows: **39/39** Core tests plus preview build and installer silent install/uninstall smoke passed in tag-triggered GitHub Actions run `52680393856` (windows job success).
- Source fingerprint `9ebf8ac9eb9eec54cf2f`.

## Install

1. **macOS (required for this fix):** install `Sethu-1.1.28-unsigned.dmg` or update in-app. Local `/Applications/Sethu.app` is installed as 1.1.28 (build 30).
2. **Android:** update for the resync dedupe via **Settings → Check for Updates → Update Now** or `Sethu-1.1.28-android.apk` (normal in-place update). Copies are in `~/Downloads/` and `~/Desktop/` and served at `http://192.168.0.104:8000/Sethu-1.1.28-android.apk`. The macOS fix works with phone 1.1.26/1.1.27 too, but 1.1.28 removes duplicate packets at the source.
3. **Windows:** `Sethu-Setup-1.1.28-win-x64.exe` or `Sethu-1.1.28-win-x64-preview.exe`.

<!-- sethu-release: {"android":{"build":30,"fingerprint":"9ebf8ac9eb9eec54cf2f","version":"1.1.28"},"macos":{"build":30,"fingerprint":"9ebf8ac9eb9eec54cf2f","version":"1.1.28"}} -->
