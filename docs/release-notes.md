# Sethu 1.1.23 — Manual IP, Feed & Sync Recovery

**Release date:** 2026-12-29
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion; Windows 10/11 x64 for the Windows preview
**Version:** macOS 1.1.23 (build 25) · Android 1.1.23 (versionCode 25) · Windows 1.1.23 (build 25)

This release increments the visible version to **1.1.23 / build 25 / versionCode 25** and fixes the remaining connection, notification-feed, Settings and sync failures reported after 1.1.22.

## Manual IP connections actually connect (macOS + Android)

- **Root causes:** manual endpoints existed only in memory on macOS (lost on relaunch), were never used to dial an already-paired device, and discovery depended on receiving periodic UDP broadcasts (Android often filters them in the background; macOS broadcast every 30 s). The first phone identity packet also did not trigger a direct reply, so a manually entered IP could sit at "waiting for device identity" indefinitely.
- **macOS:** manual endpoints are now persisted (`manual-endpoints.json`, 0600), re-probed every 3 seconds, and seeded on launch to immediately dial disconnected paired devices. "Add device by IP" directly dials paired devices at that IP/port. macOS also replies with a unicast identity packet to any received identity (rate-limited once per address per second) so discovery works even when broadcasts are filtered.
- **Android:** manual hosts now send discovery to UDP 1716 (not the TCP port) and also answer any received identity with a rate-limited unicast identity reply flagged `discoveryReply`. Android also holds a Wi-Fi multicast lock and high-performance Wi-Fi lock while running, and Settings now offers a one-tap **disable battery optimization** action so background discovery/connections stay alive on OEM battery managers.
- **Result:** entering the other device's IP works from either side even when LAN broadcasts are blocked; paired devices reconnect on launch without waiting for a broadcast.

## Focus Feed shows phone notifications again

- **Root cause:** reinstalling/updating Android revokes Notification Access; without it Android forwards nothing, and the phone gave no visible reminder while macOS showed an unexplained empty feed. Also, notifications posted before Sethu restarted were never re-sent when the Mac requested current notifications.
- **Android:** the app now detects Notification Access directly, prompts to re-enable it after pairing (high-priority notification linking to Notification Access), requests listener re-bind, and announces access status to the Mac (`sethu.service.state` `access` map). When the listener connects or the Mac requests notifications, Android enumerates and resends all currently active notifications (with media thumbnails).
- **macOS:** Focus Feed and the device Notifications panel now show an explicit banner when the phone reports Notification Access is off, plus per-permission status (Notifications / SMS / Contacts / Calls).
- **Fix on phone:** install 1.1.23, open Sethu → Settings → **Enable Sethu Feed · notification access**, then allow Sethu. Existing notifications sync immediately; new ones appear automatically.

## Clipboard sync in the background

- Android 10+ denies background clipboard writes, so Mac→Android clipboard updates were silently dropped when Sethu was not in the foreground. Pending remote clipboard text is now queued, shown as a "Clipboard from Mac — tap to sync" notification, and applied when Sethu opens (without overwriting a newer local copy). Because Android also restricts background clipboard reads, phone→Mac clipboard sync still requires Sethu to be open on the phone — this is an Android platform limit, not a Sethu bug.

## Sync reliability

- macOS now serializes incoming packet handling per plugin/device so bursts of notification posts/cancels/resyncs, clipboard updates and SMS rows are applied in wire order instead of racing.
- Android no longer sends local-only automation rule enablement to the Mac (removes the repeated "ignored remote rule-change request" noise on every connect); only live DND state is shared.
- Discovery broadcasts on macOS now run every 5 seconds (previously 30 seconds), cutting reconnect delays from tens of seconds to ~1–2 seconds.

## macOS Settings

- Settings is visible again: the main sidebar now has a **Settings** row (alongside Help) that opens the dedicated Settings window with **General** and **Permissions** tabs (also ⌘,). All previous settings options remain available.

## Downloadables

- `Sethu-1.1.23-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID notarized. 3,767,377 bytes. SHA-256 `dc4479f37826abf1527e2d356e4a025fa562788f59368bd93a1be674a7a02b08`
- `Sethu-1.1.23-android.apk` — Android companion, release-signed. 1,076,883 bytes. SHA-256 `3f1df879e0d754887ee6eff6f88f4741899051605d741b9ea8649f88ffdcffaa`
- `Sethu-1.1.23-win-x64-preview.exe` — Windows preview app (self-contained x64), built by GitHub Actions CI. 45,308,890 bytes. SHA-256 `37fa35afcbccc3bd14ecb7dc035d97b48cd631a489f8bce4204e2c0965144716`
- `Sethu-Setup-1.1.23-win-x64.exe` — Windows Inno Setup installer, built by GitHub Actions CI. 40,530,104 bytes. SHA-256 `f7316d88a1e05ae8eb2cbef32f39ced6a259126bbcdf0d6a4bc9d089f619e543`
- `SHA256SUMS.txt` — combined checksums for all four files; `SHA256SUMS-windows-preview.txt` for Windows files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Tests

- macOS: **242/242** XCTest tests pass (2 new tests: discovery-reply wire flag, manual endpoint persistence; service announcement access round-trip and plugin access event); Release build succeeds.
- Android: **103/103** JVM unit tests pass (new `SethuServicesSupportTest` access-announcement test); release APK builds and verifies as `versionName 1.1.23`, `versionCode 25`; `:app:lintRelease` 0 errors.
- Windows: **39/39** Core tests, preview build and installer silent install/uninstall smoke passed in GitHub Actions run `52574973085` (android + windows jobs succeeded; macOS runner job cancelled, release published manually from verified local DMG/APK plus CI Windows artifacts).
- Source fingerprint `fe31f5634cf4f120fcdc`.

## Install

1. macOS: **Settings → Check for Updates → Update Now** (or install `Sethu-1.1.23-unsigned.dmg`). The local copy is at `~/sethu-work/dist/` and installed at `/Applications/Sethu.app`.
2. Android: install `Sethu-1.1.23-android.apk` (copied to `~/Downloads/` and `~/Desktop/` on the Mac; also served at `http://192.168.0.104:8000/Sethu-1.1.23-android.apk` while the local server is running). This is a normal in-place update from 1.1.21/1.1.22. After updating, open Sethu → Settings → enable Notification Access and disable battery optimization for reliable background sync.
3. Windows: run `Sethu-Setup-1.1.23-win-x64.exe` (or `Sethu-1.1.23-win-x64-preview.exe`).

For connection issues: use **Add device by IP** on either device; with 1.1.23 on both sides a single manual IP is enough even when Wi-Fi client isolation blocks broadcasts. If the router blocks all unicast client-to-client traffic in both directions, use a hotspot/Tailscale or the optional self-hosted Relay for messages/control.

<!-- sethu-release: {"android":{"build":26,"fingerprint":"95f60e230b86dfeac980","version":"1.1.24"},"macos":{"build":26,"fingerprint":"95f60e230b86dfeac980","version":"1.1.24"}} -->
