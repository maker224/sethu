# Sethu 1.2.6 — Keep Shortcuts in Help; Cleaner Sidebar Flow

**Release date:** 2026-12-31
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion; Windows 10/11 x64 for the Windows app
**Version:** macOS 1.2.6 (build 36) · Android 1.2.6 (versionCode 36) · Windows 1.2.6 (build 36)

## What changed

- Removed the `Shortcuts` section from the macOS sidebar so the sidebar contains only `Devices`, `Library` and the compact scrollable `Add device by IP` / `Manual endpoints` flow.
- Kept shortcuts inside **Help → Shortcuts**, expanded with icons and full descriptions: Settings (⌘,), Refresh devices (⇧⌘R), Ping selected device (⇧⌘P), Ring/Lock via Sethu Quick Actions, and Send file/text via Share panel.
- Removed the now-unused sidebar `shortcutRow` helper and its duplicate shortcut labels.
- Native `NavigationSplitView` top safe area and compact in-flow add-device/manual-endpoint layout from 1.2.5 are unchanged.

## Verification

- macOS: **267/267** XCTest pass.
- Android: **110/110** JVM tests pass; release build re-verified.
- Release workflow run / assets updated below after publish.

## Downloadables

- `Sethu-1.2.6-unsigned.dmg` — macOS app, ad-hoc signed. 3,927,580 bytes. SHA-256 `b9668fe118b6ac2a96f29eea9992ef68d3574c1179349b06daadb050a00ed582`
- `Sethu-1.2.6-android.apk` — Android companion, release-signed. 1,086,515 bytes. SHA-256 `cd34e87c2291e09915ce01c3b3b72cbec7c2ce7d182feed6adfb3143a23d1849`
- `Sethu-1.2.6-win-x64-preview.exe` — Windows preview app. 45,325,660 bytes. SHA-256 `d8cd8ba8a63ed6cf16468b832c4fd8c1dc9afc578e300b90ed4b0365cf2fe384`
- `Sethu-Setup-1.2.6-win-x64.exe` — Windows Inno Setup installer. 40,545,918 bytes. SHA-256 `94b145796afaf4250c40c36a7ab318cac6c0efc13fdda6a8ed9b8db3cfefc5b1`
- `SHA256SUMS.txt` — combined checksums for all four files; `SHA256SUMS-windows-preview.txt` for Windows files.

Published by release workflow run `52914040269` (macOS, Android, Windows and publish jobs all succeeded).

Source fingerprint: `a7a165d52d38079ffb98`.

Verification marker: `a7a165d52d38079ffb98`

<!-- sethu-release: {"android":{"build":36,"fingerprint":"a7a165d52d38079ffb98","version":"1.2.6"},"macos":{"build":36,"fingerprint":"a7a165d52d38079ffb98","version":"1.2.6"}} -->
