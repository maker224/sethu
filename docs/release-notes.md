# Sethu 1.1.21 — Security, Stability & Smooth UI Release

**Release date:** 2026-12-29
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion; Windows 10/11 x64 for the Windows preview
**Version:** macOS 1.1.21 (build 23) · Android 1.1.21 (versionCode 23) · Windows 1.1.21 (build 23)

This release increments the visible version to **1.1.21 / build 23 / versionCode 23** and delivers the full audit remediation plus UI smoothness work.

## Highlights

- **Security & privacy hardening**
  - OTP codes are transient only: never persisted to clipboard history or broadcast as clipboard-history events; legacy stored OTP entries are scrubbed.
  - Forget Device / unpair now purges clipboard history, Handoff queue/inbox attachments, transfer history/resume records, feed/thumbnails/replies, in-memory plugin state and plugin settings on macOS and Android.
  - Pairing blocks self-pairing, timestamp-echo auto-confirmation bypass, send-before-state races, deadline bypasses and rejected-peer re-prompts.
  - Incoming `open: true` and URL auto-open requests are no longer honored; auto-open is local opt-in and restricted to preview-safe file types.
  - Android private key is now Keystore-wrapped (migrated from legacy plaintext prefs), pairing codes are redacted from logs, pin comparison is constant-time, and unpaired sockets have bounded idle time.
  - Android updates fail closed on missing/malformed SHA-256 digests and restrict redirects to allowlisted HTTPS GitHub hosts.

- **Reliability**
  - Share progress no longer re-hashes the whole file or writes JSON on every 64 KiB chunk.
  - Attachments stream to disk instead of buffering up to 2 GiB in RAM; Handoff duplicate payloads skip checksum/OCR/disk writes.
  - Handoff retry backoff/max attempts, ack-wait race fixes, stricter ack authorization, metadata caps, and Android link-replacement requeue fix.
  - Automation rules are local-only; multi-device LAN-drop timers no longer overwrite each other; call-mute runtime state fixed.
  - Android API 26–28 crash fixes (`GradientDrawable` padding, clipboard clear, telephony signal level), notification post/remove serialization, SMS stream leak fix and fixed-delay periodic tasks.
  - macOS Release build is warning-clean; Android full lint has **0 errors**.

- **UI smoothness**
  - Android active transfer cards are reused/updated in place instead of being recreated on every refresh tick.
  - Android feed refresh uses a cheap revision signature instead of hashing full notification text/replies on the UI thread; shorter refresh coalescing.
  - Long notification bodies expand/collapse; action buttons scroll horizontally with capped labels.
  - Cached gradients/shaders and sparkline paths reduce per-frame allocations; widget text is larger and localized.
  - Relay vs Direct LAN/Tailscale labels and Sethu-peer compatibility copy are accurate.

- **Important Android signing migration**
  - Release APKs are now signed with a dedicated Sethu release key instead of the public Android debug keystore.
  - Existing debug-signed 1.1.20 installs cannot be upgraded in place with the release-signed 1.1.21 APK; uninstall the old app once, then install 1.1.21. Future 1.1.21+ updates can upgrade normally.

## Downloadables

- `Sethu-1.1.21-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID notarized. 3,750,688 bytes. SHA-256 `f902846e6f078ae4178c36b21c794a42a275dabaa4cbf91e56d17816ccb462da`
- `Sethu-1.1.21-android.apk` — Android companion, release-signed. 1,073,203 bytes. SHA-256 `43ffad16d9ee9b4bf43a195d632134075760b72854901768c61c41c7d18374a0`
- `Sethu-1.1.21-win-x64-preview.exe` — Windows preview app (self-contained x64). 45,308,888 bytes. SHA-256 `1af9a898cc0ecaa9f39ae0ec5ad71575a60ea479da96fc7b7ed9605650e751c7`
- `Sethu-Setup-1.1.21-win-x64.exe` — Windows Inno Setup installer. 40,529,524 bytes. SHA-256 `b42e4ec04150db7cffb35a38bdfd23c87fc34e5e242f7dfda923dff6ada00597`
- `SHA256SUMS.txt` — combined checksums for all four files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Tests

- macOS: **240/240** XCTest tests pass; Release build succeeds with zero code warnings.
- Android: **99/99** JVM unit tests pass; release APK builds and verifies as `versionName 1.1.21`, `versionCode 23`; `:app:lintRelease` reports 0 errors (remaining warnings are localization/style/draw-allocation debt).
- Windows: **39/39** Core tests pass via GitHub Actions Release run 52554791374 (windows job SUCCESS); preview/installer built and silent install/uninstall smoke passed.
- Source fingerprint `66b44da7a68e494b43e9`.

## Install

1. macOS: **Settings → Check for Updates → Update Now** (or install `Sethu-1.1.21-unsigned.dmg`).
2. Android: **Settings → Check for Updates → Update Now** (or install `Sethu-1.1.21-android.apk`; debug-signed 1.1.20 users must uninstall/reinstall once).
3. Windows: run `Sethu-Setup-1.1.21-win-x64.exe` (or `Sethu-1.1.21-win-x64-preview.exe`).

<!-- sethu-release: {"android":{"build":23,"fingerprint":"66b44da7a68e494b43e9","version":"1.1.21"},"macos":{"build":23,"fingerprint":"66b44da7a68e494b43e9","version":"1.1.21"}} -->
