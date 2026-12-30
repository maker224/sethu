# Sethu 1.1.24 — Sidebar Shortcuts & Settings Cleanup

**Release date:** 2026-12-30
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion; Windows 10/11 x64 for the Windows preview
**Version:** macOS 1.1.24 (build 26) · Android 1.1.24 (versionCode 26) · Windows 1.1.24 (build 26)

This release increments the visible version to **1.1.24 / build 26 / versionCode 26** with a small macOS sidebar cleanup.

## What changed

- **Settings removed from the sidebar panel:** the Settings row is gone from the left Library list. Settings remains available from the menu-bar gear button and with the **⌘,** keyboard shortcut. All settings (General, Appearance, Remote Sync, Files, Handoff, Updates, Storage, Danger Zone, Permissions) are unchanged.
- **Shortcuts section below Help:** the sidebar now shows a compact **Shortcuts** section directly below Help with the three global shortcuts:
  - **Settings** — `⌘,`
  - **Refresh Devices** — `⇧⌘R`
  - **Ping Selected Device** — `⇧⌘P`
- **Help page:** the Help → Shortcuts box now lists the same Settings, Refresh devices, and Ping selected device shortcuts alongside the Share panel note.
- **Android / Windows:** no functional changes; version bumped for consistent downloadable releases and verified builds.

## Downloadables

- `Sethu-1.1.24-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID notarized. 3,779,944 bytes. SHA-256 `0ee2847a4ab445cfbb0abd4c2cfe9fbfdfc8c181cc4d79602db27f2c6dd13b37`
- `Sethu-1.1.24-android.apk` — Android companion, release-signed. 1,076,895 bytes. SHA-256 `5fea1b9322da224adcf5312bd280fddd3a4256357212ac3bffe44d1aa22da363`
- `Sethu-1.1.24-win-x64-preview.exe` — Windows preview app (self-contained x64), built by GitHub Actions CI. 45,308,890 bytes. SHA-256 `e42a9da1ed650dd9eaf5eb1cf1d0d555ada2a9755e558c6ef1db7780732c939a`
- `Sethu-Setup-1.1.24-win-x64.exe` — Windows Inno Setup installer, built by GitHub Actions CI. 40,529,507 bytes. SHA-256 `7344e9cdd00e55ab17c48b203c5a12eede4918f8d8bf9a72657b779328346e9e`
- `SHA256SUMS.txt` — combined checksums for all four files; `SHA256SUMS-windows-preview.txt` for Windows files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Tests

- macOS: **242/242** XCTest tests pass; Release build succeeds. Live verification of the rebuilt app confirmed the sidebar shows Help followed by the Shortcuts section (no Settings row), with Settings still reachable from the menu-bar gear / ⌘,.
- Android: **103/103** JVM unit tests pass; release APK builds and verifies as `versionName 1.1.24`, `versionCode 26`; `:app:lintRelease` 0 errors.
- Windows: **39/39** Core tests, preview build and installer silent install/uninstall smoke passed in GitHub Actions run `52654066978` (android + windows jobs succeeded; macOS runner queued and the workflow was cancelled before publish; the release was published manually from verified local DMG/APK plus CI Windows artifacts).
- Source fingerprint `95f60e230b86dfeac980`.

## Install

1. macOS: **Settings (menu-bar gear or ⌘,) → Check for Updates → Update Now** (or install `Sethu-1.1.24-unsigned.dmg`). Installed locally at `/Applications/Sethu.app` (1.1.24 build 26).
2. Android: install `Sethu-1.1.24-android.apk` (copied to `~/Downloads/` and `~/Desktop/` on the Mac; also served at `http://192.168.0.104:8000/Sethu-1.1.24-android.apk` while the local server is running). Normal in-place update from 1.1.21+.
3. Windows: run `Sethu-Setup-1.1.24-win-x64.exe` (or `Sethu-1.1.24-win-x64-preview.exe`).

<!-- sethu-release: {"android":{"build":27,"fingerprint":"c76a66c6e5579d59ce2a","version":"1.1.25"},"macos":{"build":27,"fingerprint":"c76a66c6e5579d59ce2a","version":"1.1.25"}} -->
