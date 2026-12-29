# Sethu 1.1.19 — Release Notes

**Release date:** 2026-12-29
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion; Windows 10/11 x64 for the Windows preview
**Version:** macOS 1.1.19 (build 21) · Android 1.1.19 (versionCode 21) · Windows 1.1.19 (build 21)

This release increments the visible app version (1.1.19 / build 21 / versionCode 21) so installed 1.1.18 builds clearly see an update, and packages all recent changes.

## Highlights

- **Connection stability fix (macOS + Android):** fixed the simultaneous LAN auto-connect race where both devices opened TLS links and each closed the socket the other kept, causing a connect/disconnect loop (`tlsReadFailed(-50)` / "no active link"). Only the lexicographically smaller device ID auto-initiates LAN connections now (manual endpoints may dial either way); duplicate links resolve deterministically to the same preferred link; macOS serializes whole-packet TLS writes. Install the update on both devices.
- **Liquid Glass flagship theme (macOS + Android):** true layered translucency — behind-window `NSVisualEffectView` `.hudWindow` vibrancy + 72% `#0A0F1A` tint on macOS; Android radial midnight backdrop + `RenderEffect` blur on Android 12+ with frosted tint fallback; frosted glass cards/sidebar/Menu Bar Popover/OTP HUD with directional 1px specular rims; cyan `#38BDF8` accent + `#6366F1` highlight; prism-gradient picker swatch and luminous selected state. Windows preview keeps the six matte themes.
- **Cross-network sync via Sethu Relay (macOS + Android):** pair once on the same Wi-Fi/Tailscale, then enter a self-hosted relay (`Settings → Remote Sync`, default port 9443; `scripts/sethu-relay.py`) on both devices to connect across different Wi-Fi/cellular networks over end-to-end mutual TLS + pinned certificates. Core sync works via relay; direct payload file/attachment transfers still use the local payload port.
- **Developer themes + White accent:** Catppuccin, Nord, Gruvbox, Everforest, Tokyo Night, Rose Pine (plus Liquid Glass on macOS/Android); 9 accent colors with White default (macOS schema v5 and Windows preferences v2 migrate legacy Blue).
- **Native trailing Refresh:** macOS Refresh is now a native `Label("Refresh", systemImage: "arrow.clockwise")` toolbar button on the trailing edge of the title bar, aligned with sidebar toggle/traffic lights.
- **Sethu Handoff**, security/reliability hardening, grouped Focus Feed, SMS/contacts/media/remote surfaces, and performance improvements carried forward from 1.1.18.

## Downloadables

- `Sethu-1.1.19-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID notarized. 3,688,739 bytes. SHA-256 `3cd62a1a4e29f247aa34fe707b86e910b16d6b827a46b3801995237522c261e8`
- `Sethu-1.1.19-android.apk` — Android companion, debug-signed for sideloading (APK Signature Scheme v2). 1,065,099 bytes. SHA-256 `53ff715fe4b62bfa0f77873e3d6bbe3c95ac93c3ce720c4de6f1d54e3994e1dc`
- `Sethu-1.1.19-win-x64-preview.exe` — Windows preview app (self-contained single-file x64). 45,308,889 bytes. SHA-256 `f546c4a964ee46223533ec00745e1460a7a00b449d63870d76ab45a62d10c0de`
- `Sethu-Setup-1.1.19-win-x64.exe` — Windows Inno Setup installer. 40,529,854 bytes. SHA-256 `fa0ebb352c6c5275993840c6752e15b563ad1f16fb5a3c116f15931bbe4e19f5`
- `SHA256SUMS.txt` — combined checksums for all four files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Tests

- macOS: **237/237** XCTest tests pass; Release build succeeds.
- Android: **93/93** JVM unit tests pass; release APK builds and verifies as `versionName 1.1.19`, `versionCode 21`.
- Windows: **39/39** Core tests pass; preview and installer built from commit `5dfc517` via CI (silent install/uninstall smoke).
- Source fingerprint `9e6069786ffb5bd428cd`.

## Install on each platform

1. macOS: **Settings → Check for Updates → Update Now** (or install `Sethu-1.1.19-unsigned.dmg`).
2. Android: **Settings → Check for Updates → Update Now** (or install `Sethu-1.1.19-android.apk`).
3. Windows: run `Sethu-Setup-1.1.19-win-x64.exe` (or `Sethu-1.1.19-win-x64-preview.exe`).
4. Keep Sethu open on both paired devices; update both sides for the connection-loop fix and relay support.

<!-- sethu-release: {"android":{"build":21,"fingerprint":"9e6069786ffb5bd428cd","version":"1.1.19"},"macos":{"build":21,"fingerprint":"9e6069786ffb5bd428cd","version":"1.1.19"}} -->
