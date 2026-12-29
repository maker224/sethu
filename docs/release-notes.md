# Sethu 1.1.22 — Android LAN Connection Fallback

**Release date:** 2026-12-29
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion; Windows 10/11 x64 for the Windows preview
**Version:** macOS 1.1.22 (build 24) · Android 1.1.22 (versionCode 24) · Windows 1.1.22 (build 24)

This release increments the visible version to **1.1.22 / build 24 / versionCode 24** and fixes the "mobile cannot connect to Mac" failure when the Mac can discover the phone but inbound TCP to the phone is blocked.

## Connection fix in 1.1.22

- **Symptom:** macOS showed the Android device as discovered but repeated `connect 192.168.0.100:1716` attempts stayed in `SYN_SENT` (no SYN-ACK); Android never dialed because its device ID was lexicographically larger and it only auto-connected already-paired devices. On networks/phones that block inbound TCP to the phone (VPN, guest Wi-Fi/AP isolation, vendor firewall, doze) this left pairing/connection impossible.
- **Fix:** Added Android `ConnectSupport` fallback policy. The preferred paired initiator still dials immediately; the non-preferred paired side falls back to dialing after **6 seconds** with no connection; discovered unpaired Macs are now eligible for a delayed **4 second** outbound dial from Android so a fresh install/reinstall can pair even when Mac→phone inbound TCP is blocked. Existing deterministic preferred-link replacement resolves both sockets safely if both sides connect.
- **Fresh install/reinstall pairing:** after updating Android, keep Sethu open on both devices on the same Wi-Fi; Android will discover the Mac and dial it within ~4 seconds. Then tap **Pair** on Android (or Mac) and compare the 8-character code.

## Includes all 1.1.21 fixes

- OTP clipboard-history exclusion, full Forget Device purge (including in-memory plugin state/settings), pairing hardening, safe auto-open defaults, Android Keystore-wrapped identity key, updater digest fail-closed/allowlisted redirects.
- Share progress O(n²) fix, disk-streamed attachments, Handoff retry/ack hardening, local-only automation rules, multi-device LAN-drop timers, call-mute runtime fixes.
- Android API 26–28 crash fixes, notification race serialization, feed overflow/jank fixes (expandable long body, scrollable actions, revision signature), widget protection/localization/11sp text, periodic fixed-delay scheduling, SMS stream leak fix, full lint 0 errors.
- UI smoothness: transfer cards reused in place, cached gradients/shaders/sparkline paths, accurate Relay vs Direct LAN/Tailscale labels; macOS Release build warning-clean.

## Android signing note

- 1.1.21 and newer are signed with the dedicated Sethu release key. Users still on the old debug-signed 1.1.20 APK must uninstall once before installing 1.1.22 (normal in-place updates work for 1.1.21 → 1.1.22).

## Downloadables

- `Sethu-1.1.22-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID notarized.
- `Sethu-1.1.22-android.apk` — Android companion, release-signed.
- `Sethu-1.1.22-win-x64-preview.exe` — Windows preview app (self-contained x64), built by GitHub Actions CI.
- `Sethu-Setup-1.1.22-win-x64.exe` — Windows Inno Setup installer, built by GitHub Actions CI.
- `SHA256SUMS.txt` — combined checksums for all four files; `SHA256SUMS-windows-preview.txt` for Windows files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Tests

- macOS: **240/240** XCTest tests pass; Release build succeeds with zero code warnings.
- Android: **102/102** JVM unit tests pass (including 3 new `ConnectSupportTest` tests); release APK builds and verifies as `versionName 1.1.22`, `versionCode 24`; `:app:lintRelease` 0 errors.
- Windows: **39/39** Core tests pass via CI; preview/installer built with silent install/uninstall smoke test.
- Source fingerprint `1753d28a814d9d95615f`.

## Install

1. macOS: **Settings → Check for Updates → Update Now** (or install `Sethu-1.1.22-unsigned.dmg`).
2. Android: **Settings → Check for Updates → Update Now** (or install `Sethu-1.1.22-android.apk`; debug-signed 1.1.20 users must uninstall once first).
3. Windows: run `Sethu-Setup-1.1.22-win-x64.exe` (or `Sethu-1.1.22-win-x64-preview.exe`).

For pairing after updating: keep Sethu open on both devices on the same Wi-Fi and wait up to ~10 seconds for Android's delayed outbound connection, then pair and compare the code. If the network blocks all client-to-client traffic (both directions), use a manual IP/Tailscale or configure the optional Relay.

<!-- sethu-release: {"android":{"build":24,"fingerprint":"1753d28a814d9d95615f","version":"1.1.22"},"macos":{"build":24,"fingerprint":"1753d28a814d9d95615f","version":"1.1.22"}} -->
