# Sethu 1.1.26 — Connection Flipping Root Cause Fixed (Android TLS Records)

**Release date:** 2026-12-30
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion; Windows 10/11 x64 for the Windows preview
**Version:** macOS 1.1.26 (build 28) · Android 1.1.26 (versionCode 28) · Windows 1.1.26 (build 28)

This release fixes the endless Connected / Disconnected flipping between the Mac and Android apps.

## Root cause (confirmed from live diagnostics)

Android's `TlsConnection.writeBytes` handed the entire remaining packet buffer to `SSLEngine.wrap`. Large responses — SMS conversations, system volume lists, and initial state bursts — were therefore emitted as **16,408-byte TLS 1.2 ciphertext records** (`17 03 03 40 18`). Apple's SecureTransport `SSLRead` on macOS rejects these records with `errSecParam` (`tlsReadFailed(-50)`) as soon as the first large response arrives (~50–300 ms after connecting), causing macOS to close the socket. Android then saw `send ... Broken pipe / Connection reset` or `readLoop TLS stream closed`, reconnected about a second later, and the cycle repeated forever. It was not Wi-Fi, pairing, or the Mac's network path.

## Fixes

- **Android — bounded TLS records:** `TlsConnection.writeBytes` now wraps at most **8 KiB of plaintext per TLS record**, keeping every ciphertext record below 16 KiB so Apple SecureTransport accepts it. All main-link and payload-side-channel writes use the same bounded path.
- **macOS — TLS read hardening:**
  - `TLSChannel.readNextPacket` now reads with a **64 KiB** buffer (larger than any TLS 1.2 record).
  - `readRaw` reuses the same buffer across `errSSLWouldBlock` retries.
  - While a read has consumed raw bytes but not yet produced a complete TLS record, the TLS I/O lock is held across poll/retry so a concurrent `SSLWrite` cannot interleave with a partial `SSLRead` (another source of `errSecParam` / `-50`).
- **Tests added:**
  - macOS: idle-after-burst read, concurrent bidirectional read/write, and large multi-record packet transport tests (**244/244**).
  - Android: concurrent multi-thread `writeLine` framing test (**104/104**), lint 0 errors.

## 1.1.25 included

- macOS duplicate connection engine fix (single DeviceManager/DiscoveryService per process).
- Reconnect port fix (inbound links no longer overwrite the peer's listening port with an ephemeral source port).
- Android diagnostics (`appVersion`, `lastEvent`, `lastCrash`) in `sethu.service.state` access and macOS `Peer access status` log line.

## Downloadables

- `Sethu-1.1.26-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID notarized. 3,784,687 bytes. SHA-256 `89606278f4451b8cf3cb78a69c03c04ff255d2321b0f73e003fe24d8b4c3bca6`
- `Sethu-1.1.26-android.apk` — Android companion, release-signed. 1,077,915 bytes. SHA-256 `fb82de532364aab49af15ed68e93f319061087319e151d95143069c3a30a28ad`
- `Sethu-1.1.26-win-x64-preview.exe` — Windows preview app (self-contained x64), built by GitHub Actions CI. 45,308,893 bytes. SHA-256 `0260de7d699b646d001701665f9a5d7d37b2904641e577758c16ae2adc9ebd6a`
- `Sethu-Setup-1.1.26-win-x64.exe` — Windows Inno Setup installer, built by GitHub Actions CI. 40,528,811 bytes. SHA-256 `4a5bbee8903be5c0b715d02ed0de705728d163fd7faf99390ddb7e3812d29cbd`
- `SHA256SUMS.txt` — combined checksums for all four files; `SHA256SUMS-windows-preview.txt` for Windows files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Tests

- macOS: **244/244** XCTest tests pass; Release build succeeds.
- Android: **104/104** JVM unit tests pass; release APK builds and verifies as `versionName 1.1.26`, `versionCode 28`; `:app:lintRelease` 0 errors.
- Windows: **39/39** Core tests plus preview build and installer smoke passed in GitHub Actions run `52665676132` (windows + android jobs succeeded; release published manually after cancelling the queued macOS runner job).
- Source fingerprint `cb46410221a628b6f0fe`.

## Install

1. **Android (required for the fix):** install `Sethu-1.1.26-android.apk` (copied to `~/Downloads/` and `~/Desktop/`; also served at `http://192.168.0.104:8000/Sethu-1.1.26-android.apk` or from the GitHub release page). Normal in-place update from 1.1.24/1.1.25.
2. **macOS:** install `Sethu-1.1.26-unsigned.dmg` or update in-app; local `/Applications/Sethu.app` is already 1.1.26 (build 28).
3. Windows: `Sethu-Setup-1.1.26-win-x64.exe` or `Sethu-1.1.26-win-x64-preview.exe`.

After updating Android to 1.1.26, open Sethu on the phone, leave both apps open: the Mac log should show a single `Connected to …` with no further `Active link closed … tlsReadFailed(-50)` entries.

<!-- sethu-release: {"android":{"build":28,"fingerprint":"cb46410221a628b6f0fe","version":"1.1.26"},"macos":{"build":28,"fingerprint":"cb46410221a628b6f0fe","version":"1.1.26"}} -->
