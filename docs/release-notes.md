# Sethu 1.1.25 — Connection Loop Fixes on macOS + Android Disconnect Diagnostics

**Release date:** 2026-12-30
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion; Windows 10/11 x64 for the Windows preview
**Version:** macOS 1.1.25 (build 27) · Android 1.1.25 (versionCode 27) · Windows 1.1.25 (build 27)

This release fixes two real macOS connection bugs that caused the Mac side to hold duplicate engines and dial dead ports, and adds Android-side connection diagnostics so the remaining phone-initiated disconnect can be pinned down immediately.

## macOS fixes

- **Duplicate engine on launch/window restore:** `AppModel.start()` could be re-entered while the first call was still setting up (window `.task` + `applicationDidFinishLaunching`). That created **two DeviceManager + DiscoveryService stacks in one process**, each with its own UDP socket on 1716 and TCP listener (1716/1717), both connecting to the same phone and replacing each other's links. `AppModel` is now a shared process-wide instance and `start()` is re-entrancy guarded, so exactly one UDP socket and one TCP listener exist.
- **Reconnect port corruption:** accepting an inbound phone connection stored the phone's **ephemeral source port** (for example 43614) as the phone's TCP port, overwriting the real listener port learned from discovery (1716). Every later reconnect or manual-IP dial then targeted a dead port. Inbound links now keep the discovered/default listening port; only outgoing connects update it from the peer's actual listen port.
- Added connection lifecycle logs: link adopted (direction/port), duplicate rejected, preferred replaced, active link closed with reason, outgoing connect failures, and peer-reported Android access/diagnostics.

## Android connection diagnostics (1.1.25)

- Every `sethu.service.state` announcement now includes:
  - `appVersion` — installed Android version
  - `lastEvent` — last connection close reason on the phone (`readLoop EOF`, `readLoop <error>`, or `send <packet>: <error>`) persisted across restarts
  - `lastCrash` — last uncaught exception stack summary (from a process-wide crash handler), persisted across restarts
- The Mac logs this in `Peer access status` on each connect, so the exact reason the phone drops a link is visible without adb.
- Transport regression test added: paired link read survives an idle period after an initial burst and concurrent bidirectional writes.

## Downloadables

- `Sethu-1.1.25-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID notarized. 3,784,267 bytes. SHA-256 `eaebbb7c082fe6d8d888c0ace325ae2de08d55575c122606693ec55c43dc5794`
- `Sethu-1.1.25-android.apk` — Android companion, release-signed. 1,077,899 bytes. SHA-256 `5ffa35c6dcd08a1088e427e1a3d9d05515cc20c5e4cb9dc3df623d7ef11a62e4`
- `Sethu-1.1.25-win-x64-preview.exe` — Windows preview app (self-contained x64), built by GitHub Actions CI. 45,308,888 bytes. SHA-256 `dc42ea45c7c81c4df3c99310f3730a85f1358b73034dd526cb407f4edb4b5708`
- `Sethu-Setup-1.1.25-win-x64.exe` — Windows Inno Setup installer, built by GitHub Actions CI. 40,529,935 bytes. SHA-256 `30a494c73c34472641224dc3c9cfcd773f6f6bb0d00c689636188240023289b4`
- `SHA256SUMS.txt` — combined checksums for all four files; `SHA256SUMS-windows-preview.txt` for Windows files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Tests

- macOS: **243/243** XCTest tests pass (including new idle-after-burst + concurrent TLS read/write regression test); Release build succeeds.
- Android: **103/103** JVM unit tests pass; release APK builds and verifies as `versionName 1.1.25`, `versionCode 27`; `:app:lintRelease` 0 errors.
- Windows: **39/39** Core tests plus preview build and installer silent install/uninstall smoke passed in GitHub Actions run `52663235140` (windows job succeeded; macOS runner queued, workflow cancelled before publish; release published manually from verified local DMG/APK plus CI Windows artifacts).
- Source fingerprint `c76a66c6e5579d59ce2a`.

## Install

1. macOS: **Settings (menu-bar gear or ⌘,) → Check for Updates → Update Now** (or install `Sethu-1.1.25-unsigned.dmg`). Local copy installed at `/Applications/Sethu.app`.
2. Android: install `Sethu-1.1.25-android.apk` (copied to `~/Downloads/` and `~/Desktop/`; also served at `http://192.168.0.104:8000/Sethu-1.1.25-android.apk` while the local server is running). Normal in-place update from 1.1.21+.
3. Windows: run `Sethu-Setup-1.1.25-win-x64.exe` (or `Sethu-1.1.25-win-x64-preview.exe`).

After installing Android 1.1.25, open Sethu on the phone and leave it open for ~10 seconds. The Mac log will then show `Peer access status ... appVersion=1.1.25,lastEvent=...` (and `lastCrash=...` if the phone app is crashing), which identifies the exact phone-side disconnect cause.

<!-- sethu-release: {"android":{"build":28,"fingerprint":"cb46410221a628b6f0fe","version":"1.1.26"},"macos":{"build":28,"fingerprint":"cb46410221a628b6f0fe","version":"1.1.26"}} -->
