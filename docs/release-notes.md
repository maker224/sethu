# Sethu 1.3.3 — Android UI Polish: Uniform Buttons, Permission Toggles & Bottom Bar Controls

**Release date:** 2026-12-31
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion; Windows 10/11 x64 for the Windows app
**Version:** macOS 1.3.3 (build 40) · Android 1.3.3 (versionCode 40) · Windows 1.3.3 (build 40)

## Android UI polish

### 1. Uniform button shapes, sizes & relay row

- **System Surfaces** now uses a uniform **2×2 grid** of `48 dp` tall, equal-width rounded tiles (`14 dp` corners) with short labels: **Push Clipboard**, **Step Away / Lock**, **Ring Mac**, **Open File Drop**. Selected tile uses the accent gradient; unselected uses a bordered soft surface.
- **Global button consistency:** default primary/secondary/danger buttons now share `48 dp` minimum height, `14 dp` corner radius and balanced horizontal padding. Drop’s actions are reorganized into a full-width **Send text / link** button plus an equal 2-button row for **Choose file…** and **Send clipboard**.
- **Relay row:** URL input takes `weight(1)` at `48 dp` height with an `8 dp` gap; **Save relay** is wrap-content with `minWidth 104 dp`, so the URL field is no longer truncated.

### 2. Permission buttons → live Switch rows

`SETHU SERVICE PERMISSIONS` now has eight native-feeling **Switch rows** separated by subtle hairline dividers:

| Toggle | Subtitle |
|---|---|
| Notification Access | Mirror phone notifications to Mac |
| Background Sync | Disable battery optimization |
| Call Sync & Caller ID | Mirror incoming calls and status |
| SMS Sync | Read and send text messages |
| Contacts Sync | Show contact names on Mac |
| Lock Screen (Accessibility) | Allow Mac to lock this phone (Android 9+) |
| Device Admin Lock | Fallback screen lock permission |
| Full Storage (SFTP) | Share full storage with Sethu Vault |

Switches reflect live OS permission state on every `refresh()` / `ON_RESUME`. Tapping launches the matching runtime permission request or system Settings intent (notification listener, battery optimization, app details, accessibility, device admin, full storage); returning from Settings refreshes all states.

### 3. Trimmed copy & de-duplicated cards

- **System Surfaces** subtitle is now exactly `Single-tap Quick Settings tile action.`
- **Remote Sync** keeps one concise description: `Sync messages & controls across networks via an encrypted Sethu Relay. File transfers require LAN or Tailscale.` Self-hosting `scripts/sethu-relay.py` instructions moved to **Help & About → Remote Sync Relay**.
- **Drop cards:** Handoff Inbox, Smart Pasteboard and Received from Mac descriptions are one short sentence each. Received from Mac shows the clean label **Saved to Sethu Downloads** instead of the raw internal path.

### 4. Bottom navigation bar

- Bar height increased to **72 dp** with **8 dp** vertical inner padding; active tab capsule sits inside with breathing room.
- Bottom margin applies live navigation-bar window insets so the bar clears gesture/3-button navigation.
- New persisted setting **Settings → Navigation → Show Bottom Bar Labels** (`show_bottom_bar_labels`, default `true`). ON shows icons + labels; OFF hides labels and vertically centers icons inside the active pill.

## Verification

- Android JVM tests: **111/111** pass (new `SystemSurfacesSupportTest.quickSettingsGridLabelsAreUniformAndShort`); `lintDebug`/`lintRelease` **0 errors**.
- Debug + release APK compile; `versionName 1.3.3`, `versionCode 40`.
- macOS **267/267** XCTest and Windows Core **40/40** retained; release workflow/build updated below.
- No Android emulator/ADB is available on this host, so standard/compact width and live permission round-trip checks are verified by layout math, lint, JVM tests and APK build rather than on-device screenshots.

## Downloadables

- `Sethu-1.3.3-unsigned.dmg` — macOS app, ad-hoc signed. 3,929,396 bytes. SHA-256 `503aac7eca67f752742bb3d28b683d396fd8cc22ce2bc0e6f96159e20fe8f8b2`
- `Sethu-1.3.3-android.apk` — Android companion, release-signed. 1,095,043 bytes. SHA-256 `80546eda9a1bf0f353b6f63ee3978eaac1ffc20aeef7ba7ad8eea355ba869438`
- `Sethu-1.3.3-win-x64-preview.exe` — Windows preview app. 45,325,659 bytes. SHA-256 `8b20e17313bec4a4ac04a1308a194b7d46afcbaa8247ef46989f8da7deb2ca3f`
- `Sethu-Setup-1.3.3-win-x64.exe` — Windows Inno Setup installer. 40,545,844 bytes. SHA-256 `a6f30751fdaff498c22dbfc8048edff06daaaf82b4edb02bba3465b60cc09c36`
- `SHA256SUMS.txt` — combined checksums for all four files; `SHA256SUMS-windows-preview.txt` for Windows files.

Published by release workflow run `52926910415` (macOS, Android, Windows and publish jobs all succeeded).

Source fingerprint: `5b2e30f56cc352760069`.

Verification marker: `5b2e30f56cc352760069`

<!-- sethu-release: {"android":{"build":40,"fingerprint":"5b2e30f56cc352760069","version":"1.3.3"},"macos":{"build":40,"fingerprint":"5b2e30f56cc352760069","version":"1.3.3"}} -->
