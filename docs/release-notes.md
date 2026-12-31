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

- `Sethu-1.3.1-unsigned.dmg` — macOS app, ad-hoc signed. 3,927,596 bytes. SHA-256 `a4affb242586d9e33849d5715a54e005592af37bc302cb5b4c4dc8126b6fe07c`
- `Sethu-1.3.1-android.apk` — Android companion, release-signed. 1,092,859 bytes. SHA-256 `b106f32b07d3ef3f4113692d0857248e03fdadd2d8b8d3e5d58495eb7c455246`
- `Sethu-1.3.1-win-x64-preview.exe` — Windows preview app. 45,325,664 bytes. SHA-256 `829c3b72cc825ff9e20ecc29b1ff4f1c5ac998d9ae81620ccfe4955036e05c37`
- `Sethu-Setup-1.3.1-win-x64.exe` — Windows Inno Setup installer. 40,545,400 bytes. SHA-256 `81f886533bb1838e9866de182a6cd21bc87e890c5bfcfe16fd644a475a5bd768`
- `SHA256SUMS.txt` — combined checksums for all four files; `SHA256SUMS-windows-preview.txt` for Windows files.

Published by release workflow run `52919770792` (Windows job flaky NodeTests failure rerun succeeded; all jobs passed).

Source fingerprint: `a05643fa2b614f8ec4c6`.

Verification marker: `a05643fa2b614f8ec4c6`

<!-- sethu-release: {"android":{"build":38,"fingerprint":"a05643fa2b614f8ec4c6","version":"1.3.1"},"macos":{"build":38,"fingerprint":"a05643fa2b614f8ec4c6","version":"1.3.1"}} -->
