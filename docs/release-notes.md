# Sethu 1.3.0 — Android UI Redesign From Scratch

**Release date:** 2026-12-31
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion; Windows 10/11 x64 for the Windows app
**Version:** macOS 1.3.0 (build 37) · Android 1.3.0 (versionCode 37) · Windows 1.3.0 (build 37)

## Android UI rebuilt from the ground up

- **New shell & navigation:** replaced the floating frosted header pill and text-only tab bar with a clean top app bar, custom gradient Sethu brand mark, icon action buttons (History / Refresh), and a compact 5-item bottom navigation bar with vector icons, active capsule highlight, labels and animated page transitions.
- **New visual system:** layer-cake ink backdrop derived from the active theme (linear base + soft accent/secondary radial glows), modern 24–30 pt radii, subtle gradient surfaces, cleaner borders, tighter typography (sans-serif / sans-serif-medium, tracked eyebrow labels, 28 pt page titles), gradient primary buttons and soft secondary/destructive buttons.
- **Page headers:** every screen now opens with a hero title/subtitle (Bridge, Drop, Remote, Focus Feed, Settings, Help & About) instead of raw uppercase section dumps.
- **Bridge page redesign:** gradient hero link card with live status chip, beam, prominent link state, metrics/battery and quick-action buttons; Context Rules switches now use accent-tinted Material controls and a cleaner activity block.
- **Drop / Remote / Feed:** Send-to-Mac and Remote header use hero gradient cards; search, filters, cards, inputs and service tiles share the new visual language.
- **Device cards:** modern gradient surfaces, compact service tiles with tinted icon badges and clearer pairing/actions; all existing Sethu services, pairing, transfers, remote modes, feeds, permissions, update flow and protocol behaviour are unchanged.
- **Theme catalogue preserved:** all seven developer themes remain and now drive the redesigned neon/gradient backdrop and surfaces.
- **Toolchain:** rebuilt with the installed Android Studio 2026.2 project + Gradle wrapper (AGP 8.9.2, compile/target SDK 35, min SDK 26).

## Verification

- Android JVM tests: **110/110** pass; `lintDebug`/`lintRelease` **0 errors**.
- Android debug + release APK compiled from the redesigned source; APK versionName 1.3.0, versionCode 37.
- No Android emulator/ADB is available on this host for a live screenshot; verification is compile/lint/JVM tests/APK packaging.

## Downloadables

- `Sethu-1.3.0-unsigned.dmg` — macOS app, ad-hoc signed. 3,927,579 bytes. SHA-256 `128f133b1ccd95563b14e2cbc884399366456ec514136b1c50fb5f3e03224a1a`
- `Sethu-1.3.0-android.apk` — Android companion, release-signed. 1,092,199 bytes. SHA-256 `0b7dd11410589088a094e5c95e6a54bbb547c969c7bd3fc6ceca55c9771ac9b1`
- `Sethu-1.3.0-win-x64-preview.exe` — Windows preview app. 45,325,664 bytes. SHA-256 `4ab4f3eea1ae78e15e574fc97fdef8b0be299f4ff46ee6e9be51675dac89d677`
- `Sethu-Setup-1.3.0-win-x64.exe` — Windows Inno Setup installer. 40,545,399 bytes. SHA-256 `070da6a4c5d61e53bd3beabbb98c6b16a040497614acf3baff83ca4d75e1daac`
- `SHA256SUMS.txt` — combined checksums for all four files; `SHA256SUMS-windows-preview.txt` for Windows files.

Published by release workflow run `52916259431` (macOS, Android, Windows and publish jobs all succeeded).

Source fingerprint: `cea0baf262fdd24270ca`.

Verification marker: `cea0baf262fdd24270ca`

<!-- sethu-release: {"android":{"build":37,"fingerprint":"cea0baf262fdd24270ca","version":"1.3.0"},"macos":{"build":37,"fingerprint":"cea0baf262fdd24270ca","version":"1.3.0"}} -->
