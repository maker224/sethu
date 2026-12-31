# Sethu 1.3.1 — Android Light Theme

**Release date:** 2026-12-31
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion; Windows 10/11 x64 for the Windows app
**Version:** macOS 1.3.1 (build 38) · Android 1.3.1 (versionCode 38) · Windows 1.3.1 (build 38)

## What changed

- Added a full **Light** theme to the Android theme catalogue (`Settings → Appearance`), alongside Catppuccin, Nord, Gruvbox, Everforest, Tokyo Night, Rose Pine and Liquid Glass.
- Light palette: `#F4F6FB` cool daylight background, crisp white cards, `#D8E0EE` borders, `#101828` ink text, `#5B677A` muted text, `#2563EB` blue accent with `#4F46E5` secondary and AA-readable green/red status colors.
- Light-aware chrome: dark status/navigation bar icons are applied automatically, the layered backdrop switches to soft daylight accent glows, secondary button surfaces and theme swatches stay legible, and the picker shows a bordered Light swatch.
- Legacy `light` preference maps to the real Light theme (plus `daylight` alias); tests updated for eight themes and light-palette contrast.

## Verification

- Android JVM tests: **110/110** pass (updated `ThemeSupportTest` for 8 themes, light contrast, legacy `light`/`daylight` mapping); `lintDebug`/`lintRelease` **0 errors**.
- Debug + release APK compile; APK versionName 1.3.1, versionCode 38.
- macOS **267/267** XCTest retained; release workflow/build updated below.

## Downloadables

- `Sethu-1.3.1-unsigned.dmg` — macOS app, ad-hoc signed. 3,882,918 bytes. SHA-256 `491b44ffab4846633858847299f6d61b324ffd10b1ecca3b3264b4c4aa4c9f43`
- `Sethu-1.3.1-android.apk` — Android companion, release-signed. 1,092,859 bytes. SHA-256 `0018993c7ef072b8a6f7a340bc436e0ed76616f2e4f8799feca902841146f460`
- `Sethu-1.3.1-win-x64-preview.exe` — Windows preview app. __WIN_PREVIEW_SIZE__ bytes. SHA-256 `__WIN_PREVIEW_SHA__`
- `Sethu-Setup-1.3.1-win-x64.exe` — Windows Inno Setup installer. __WIN_SETUP_SIZE__ bytes. SHA-256 `__WIN_SETUP_SHA__`
- `SHA256SUMS.txt` — combined checksums for all four files; `SHA256SUMS-windows-preview.txt` for Windows files.

Source fingerprint: `a05643fa2b614f8ec4c6`.

Verification marker: `a05643fa2b614f8ec4c6`

<!-- sethu-release: {"android":{"build":38,"fingerprint":"a05643fa2b614f8ec4c6","version":"1.3.1"},"macos":{"build":38,"fingerprint":"a05643fa2b614f8ec4c6","version":"1.3.1"}} -->
