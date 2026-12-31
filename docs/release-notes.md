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

- `Sethu-1.2.6-unsigned.dmg` — macOS app, ad-hoc signed. 3,882,922 bytes. SHA-256 `26c58f5e88014d14af7dd5083b81207bc125cffea2188c713b0efc38dc900ced`
- `Sethu-1.2.6-android.apk` — Android companion, release-signed. 1,086,515 bytes. SHA-256 `98b5528fef20477c3d900e56b55f41534fab145b682a8d482e69a8b25a16880f`
- `Sethu-1.2.6-win-x64-preview.exe` — Windows preview app. __WIN_PREVIEW_SIZE__ bytes. SHA-256 `__WIN_PREVIEW_SHA__`
- `Sethu-Setup-1.2.6-win-x64.exe` — Windows Inno Setup installer. __WIN_SETUP_SIZE__ bytes. SHA-256 `__WIN_SETUP_SHA__`
- `SHA256SUMS.txt` — combined checksums for all four files; `SHA256SUMS-windows-preview.txt` for Windows files.

Source fingerprint: `a7a165d52d38079ffb98`.

Verification marker: `a7a165d52d38079ffb98`

<!-- sethu-release: {"android":{"build":36,"fingerprint":"a7a165d52d38079ffb98","version":"1.2.6"},"macos":{"build":36,"fingerprint":"a7a165d52d38079ffb98","version":"1.2.6"}} -->
