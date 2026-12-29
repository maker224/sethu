# Sethu 1.1.20 — Release Notes

**Release date:** 2026-12-29
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion; Windows 10/11 x64 for the Windows preview
**Version:** macOS 1.1.20 (build 22) · Android 1.1.20 (versionCode 22) · Windows 1.1.20 (build 22)

This release increments the visible version to **1.1.20 / build 22 / versionCode 22** and fixes the Android connection/clipboard UI issues.

## Fixes in 1.1.20

- **"Waiting for the device on Wi-Fi" while connected:** Android Bridge/connection status now falls back to live paired-device snapshot state when the legacy bridge snapshot lags, so a connected Mac no longer shows WAITING/Waiting for Mac; waiting copy no longer hardcodes Wi-Fi-only text. macOS refreshes the device snapshot immediately on connect/disconnect events so the Connection panel updates without stale waiting text.
- **Android clipboard preview overflow ("THIS PHONE" card):** clipboard preview is now a single-line row with a leading clipboard icon, `maxLines=1`, and ellipsis truncation. URLs are reduced to host only — `Clipboard: Copied Link • <host>` (query parameters hidden); plain text has newlines/whitespace flattened and truncates cleanly with `…`. New pure-Java `ClipboardPreviewSupport` + `ClipboardPreviewSupportTest`.
- Includes all 1.1.19 fixes: deterministic LAN auto-connect/preferred-link race fix, Liquid Glass theme, Sethu Relay cross-network sync, native trailing Refresh, themes/White accent, Handoff and hardening.

## Downloadables

- `Sethu-1.1.20-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID notarized. 3,688,573 bytes. SHA-256 `6a22d5e2f4dc53fbc7c18c442d2bb819697ac1ca1ab2d117b38138098e973597`
- `Sethu-1.1.20-android.apk` — Android companion, debug-signed for sideloading. 1,065,683 bytes. SHA-256 `3269fd67a6da5b444d58f84fe8efcb7b3d114981229b7b1a637773203a5ae494`
- `Sethu-1.1.20-win-x64-preview.exe` — Windows preview app (self-contained x64). 45,308,893 bytes. SHA-256 `74386b9dd6e640fffa135063ac12f889d45a63dc957a81ec0e046c080b9d40ff`
- `Sethu-Setup-1.1.20-win-x64.exe` — Windows Inno Setup installer. 40,529,481 bytes. SHA-256 `1dd29b15eb5e6cd9ae3e240c31797a84237841be9942597b6723140bdcde1c66`
- `SHA256SUMS.txt` — combined checksums for all four files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Tests

- macOS: **237/237** XCTest tests pass; Release build succeeds.
- Android: **95/95** JVM unit tests pass (including 2 new `ClipboardPreviewSupportTest` tests); release APK builds and verifies as `versionName 1.1.20`, `versionCode 22`.
- Windows: **39/39** Core tests pass; preview/installer built via CI run 52473097383 (windows job SUCCESS).
- Source fingerprint `b4aedd752afa5c1f7104`.

## Install

1. macOS: **Settings → Check for Updates → Update Now** (or install `Sethu-1.1.20-unsigned.dmg`).
2. Android: **Settings → Check for Updates → Update Now** (or install `Sethu-1.1.20-android.apk`).
3. Windows: run `Sethu-Setup-1.1.20-win-x64.exe` (or `Sethu-1.1.20-win-x64-preview.exe`).

<!-- sethu-release: {"android":{"build":22,"fingerprint":"b4aedd752afa5c1f7104","version":"1.1.20"},"macos":{"build":22,"fingerprint":"b4aedd752afa5c1f7104","version":"1.1.20"}} -->
