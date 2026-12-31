# Sethu

**Sethu** is a private, local-first continuity suite for **macOS, Windows and Android**.
It connects your own devices directly on your local network — or through an optional
Tailscale network or self-hosted Sethu relay — using Sethu's independent
[`sethu.v1`](docs/sethu-protocol.md) protocol over mutually authenticated
TLS 1.2 with pinned certificates. No cloud account, no telemetry, no ads, no
third-party data sharing.

**Release:** v1.0.0 (build 40 · Android versionCode 40) — see [`CHANGELOG.md`](CHANGELOG.md)
and [`docs/RELEASE_NOTES.md`](docs/RELEASE_NOTES.md).  
**Website:** [maker224.github.io/sethu](https://maker224.github.io/sethu/) · **Downloads:** [Latest GitHub Release](https://github.com/maker224/sethu/releases/latest)  
**Privacy:** [`PRIVACY_POLICY.md`](PRIVACY_POLICY.md) · [hosted policy](https://maker224.github.io/sethu/privacy/) · **Docs:** [Quick start & self-hosting](https://maker224.github.io/sethu/docs/)  
**Store kit:** [`docs/PLAY_STORE_LISTING.md`](docs/PLAY_STORE_LISTING.md) · **Release pipeline:** [`docs/release-pipeline.md`](docs/release-pipeline.md)

---

## Architecture overview

Sethu is a protocol-first continuity platform. Each platform ships a small native
runtime that speaks the same encrypted wire protocol:

```
┌──────────────────────────┐        LAN / Tailscale / user-hosted relay        ┌──────────────────────────┐
│  macOS app               │  ◄─────────── mutual TLS 1.2 (pinned) ───────────► │  Android app              │
│  SwiftUI + AppKit        │             sethu.v1 JSON/payload packets         │  Java + Android SDK       │
│  Network.framework TLS   │                                                   │  SSLSocket + AndroidKeyStore
│  Keychain / Touch ID     │                                                   │  Camera2 / ML Kit / Accessibility
└──────────────────────────┘                                                   └──────────────────────────┘
             ▲                                                                              ▲
             │                          Windows app (C#/.NET 8, Avalonia)                    │
             └──────────────────────────── TLS 1.2 · DPAPI · Windows Hello ─────────────────┘
```

- **Identity & pairing:** each device has a local ID and RSA-2048 TLS identity
  (CN = device ID). Discovery uses UDP broadcast + mDNS (`_sethu._tcp`, with
  `_sethu._udp` compatibility), manual IP add, and TCP 1716–1764 fallback.
  Pairing uses a timestamped 6-digit verification code derived from both
  certificates; paired certificates are pinned and mismatched certificates are
  rejected. Self-pairing is rejected on every platform.
- **Capability negotiation:** modules advertise additive capabilities (for
  example `sethu.browser.handoff`, `sethu.dev.tunnel.announce`,
  `sethu.scanner.request`, `sethu.vault.private.sync`, `sethu.auth.request`,
  `sethu.media.camera.start`, `sethu.input.pointer`). If a peer does not
  advertise a capability, the corresponding entry is hidden/disabled rather
  than failing.
- **Transport:** `sethu.*` JSON line packets plus an encrypted TLS payload side
  channel for files and media. Optional self-hosted relay splices only TLS
  bytes end-to-end.
- **Platform modules:**
  - **macOS** (`Sources/App`, `Sources/KDC*`): SwiftUI/AppKit UI, plugins for
    clipboard/OTP, Focus Feed, Drop/Vault, Adaptive Remote, Spatial Bridge,
    Context Rules, Guest Drop, Localhost Tunnel, Scanner, Private Vault,
    Phone Approval and Continuity Studio; Keychain + Touch ID; menu bar
    controller.
  - **Windows** (`Windows/src/Sethu.Windows.Core`, `Sethu.Windows.App`):
    .NET 8 Core transport/protocol plus Avalonia Fluent UI with Spatial Bridge,
    Drop & Vault, Studio Remote, Focus Feed, Continuity Studio, MSI/Setup
    packaging, DPAPI and Authenticode hooks.
  - **Android** (`Android/app/src/main/java/com/maker224/sethu`): Java app
    with Spatial Bridge, Drop & Vault, Adaptive Studio Remote, Focus Feed,
    Smart Pasteboard/OTP HUD, Quick Settings tile and widgets, ML Kit document
    scanner/OCR, Camera2 preview sender, Accessibility cursor overlay,
    BiometricPrompt approval, Private Vault, and R8-minified APK/AAB release
    build.
- **Release pipeline:** `version.json` is the single source of truth; signed
  artifacts are built for macOS (universal DMG + ZIP), Windows (Setup EXE/MSI +
  preview EXE) and Android (R8 APK + AAB), then published with
  `release-manifest.json`/`SHA256SUMS.txt`. macOS and Windows updaters fetch the
  manifest and strictly verify SHA-256 before installing.

---

## Feature matrix

Legend: **Yes** = implemented and tested; **Host/Remote/Trigger/Approve** =
role-specific support; **Preview/Partial/Controls** = available with the noted
limits; **—** = not exposed on that platform.

| Capability | macOS | Windows | Android |
|---|---|---|---|
| Spatial Bridge, `sethu.bridge.metrics`, pairing & pinned TLS | Yes | Yes | Yes |
| Smart Pasteboard + 20-item timeline + `sethu.otp` HUD (60s auto-clear) | Yes | Yes | Yes |
| Adaptive Studio Remote (Trackpad / Media / Presenter / Action Deck) | Host | Partial host | Remote |
| Live Drop & Vault, file sharing, checksums, previews | Yes | Yes | Yes |
| SFTP Vault sharing | Yes | — | Server |
| Grouped Focus Feed (previews, replies, dismiss, per-app silence) | Yes | Yes | Yes |
| Context Rules (DND mirror, Call Auto-Mute, Step Away, LAN-drop grace) | Yes | Partial | Yes |
| System surfaces | Menu Bar popover | Tray menu | Quick Settings tile + 2×2/4×2 widgets |
| Guest Drop QR local portal | Yes | Yes | Yes |
| Localhost Tunnel (`sethu.dev.tunnel`) | Host | Host | Client (Open on Phone) |
| Browser Tab Handoff (`sethu.browser.handoff`) | Yes | Yes | Yes |
| Instant Document Scanner + OCR PDF (`sethu.scanner.*`) | Trigger/Receive | Trigger/Receive | Capture + OCR |
| Private Vault (`sethu.vault.private`, AES-256-GCM) | Yes | Yes | Yes |
| Phone Biometric Approval (`sethu.auth.approve`) | Request | Request | Approve |
| Continuity Camera (`sethu.media.camera`) | Preview receiver | Preview receiver | Camera2 preview sender |
| Universal Cursor & Keyboard (`sethu.input.seamless`) | Global monitor | Window-scoped forwarding | Accessibility overlay |
| Proximity Auto-Wake (`sethu.proximity.*`) | Hysteresis/controls | Hysteresis/controls | Controls/state sync |
| Wireless Audio Bridge (`sethu.audio.bridge`) | Controls/volume/Stop | Controls/volume/Stop | Controls/volume/Stop |

Notes:
- Full H.264/HEVC + Opus hardware media transport, CoreMediaIO/Windows virtual
  camera drivers, BLE advertising/scanning for proximity, and Opus audio capture
  pipelines are follow-up work; the current Phase 3 slice provides working
  control/preview paths, tested hysteresis/handoff logic, and instant Stop
  controls with clear in-app indicators.
- Private Vault is encrypted locally on every platform. `sethu.vault.private.sync`
  currently validates manifests/checksums and rejects traversal/symlinks;
  cross-device encrypted blob replication is follow-up work.

---

## Quick start (release builds)

Grab the latest artifacts from [GitHub Releases](https://github.com/maker224/sethu/releases/latest):

- **macOS 14+:** `Sethu-1.0.0-universal.dmg` (drag `Sethu.app` to Applications);
  `Sethu-1.0.0-universal.zip` is the auto-updater archive.
- **Windows 10/11 x64:** `Sethu-Setup-1.0.0-win-x64.exe` (Inno Setup; Start Menu
  shortcut, optional launch-at-login and optional config purge) or
  `Sethu-Setup-1.0.0-win-x64.msi` (per-user MSI where built); portable
  `Sethu-1.0.0-win-x64-preview.exe` is also available.
- **Android 8.0+ (API 26+):** `Sethu-1.0.0-android.apk` for direct/sideload or
  `Sethu-1.0.0-android.aab` for Google Play Console.

Verify downloads against `release-manifest.json` / `SHA256SUMS.txt` using the
commands in [`docs/RELEASE_NOTES.md`](docs/RELEASE_NOTES.md).  
Google Play listing copy, Data Safety answers, permission declarations and a
reviewer demo checklist are in [`docs/PLAY_STORE_LISTING.md`](docs/PLAY_STORE_LISTING.md).

---

## Building from source

Requirements: macOS 14+ with Xcode 16+ and XcodeGen for the Mac app; .NET 8 SDK
for Windows; JDK 17+ and Android SDK platform/build-tools 35 for Android.

```bash
# Versioning (version.json is the single source of truth)
python3 scripts/sync_version.py --check
./scripts/bump-version.sh 1.0.1

# macOS tests / release universal DMG + ZIP
./scripts/test.sh
./scripts/package-release.sh 1.0.0

# Windows tests + preview EXE + MSI (wixl) / Setup EXE (ISCC on Windows)
./Windows/scripts/build-windows.sh 1.0.0

# Android R8-minified release APK + AAB
./scripts/build-android.sh 1.0.0

# Local release manifest + checksums (CI uses --strict)
python3 scripts/generate_release_manifest.py --dist dist --tag v1.0.0
```

Current verified local baseline: **macOS 303/303 XCTest**, **Windows Core 66/66
xUnit** (App release build clean), **Android 129/129 debug + 129/129 release
JVM tests + lint 0 errors**. See [`docs/test-matrix.md`](docs/test-matrix.md)
for the historical verification log and [`docs/release-pipeline.md`](docs/release-pipeline.md)
for signing secrets and CI steps.

---

## Repository layout

- `Sources/App/` — macOS SwiftUI/AppKit UI, `AppModel`, menu bar popover,
  updater, Continuity Studio views.
- `Sources/KDCProtocol/`, `KDCAppSupport/`, `KDCCrypto/`, `KDCDiscovery/`,
  `KDCTransport/`, `KDCPairing/`, `KDCDeviceManager/`, `KDCPlugins/` — protocol,
  crypto/TLS, discovery, pairing, plugin modules, Private Vault/scanner/auth
  support.
- `Windows/src/Sethu.Windows.Core/` — .NET protocol, transport, update checker
  and continuity support; `Windows/src/Sethu.Windows.App/` — Avalonia UI.
- `Windows/installer/` — WiX-style `sethu.wxs` (MSI via wixl) and Inno Setup
  `sethu.iss`; `Windows/scripts/build-windows.sh`.
- `Android/app/src/main/java/com/maker224/sethu/` — Android app; `proguard-rules.pro`;
  JVM tests in `Android/app/src/test/`.
- `Tests/SethuTests/` — macOS XCTest suite.
- `Resources/` — `Info.plist`, entitlements, icon assets.
- `version.json`, `scripts/sync_version.py`, `scripts/release_metadata.py`,
  `scripts/generate_release_manifest.py`, `scripts/package-release.sh`,
  `scripts/build-android.sh` — release tooling.
- `website/` — Vite + React + TypeScript landing page, download hub, docs and hosted
  privacy policy, deployed by `.github/workflows/pages.yml` to GitHub Pages (also
  Cloudflare Pages compatible).
- `PRIVACY_POLICY.md`, `docs/privacy-policy.html`, `docs/PLAY_STORE_LISTING.md`,
  `docs/RELEASE_NOTES.md`, `docs/release-pipeline.md`, `docs/diagnostics.md`,
  `docs/sethu-protocol.md`, `docs/sethu-continuity-architecture.md`.
- `.github/ISSUE_TEMPLATE/` — structured bug report / feature request forms and support links.

---

## Privacy & security summary

- **Zero cloud / zero telemetry:** no developer servers, no analytics or ads;
  direct device-to-device traffic is mutually authenticated TLS 1.2 with pinned
  certificates. See [`PRIVACY_POLICY.md`](PRIVACY_POLICY.md) for the full policy,
  permission justifications and retention details.
- **Local controls:** `0600` history/secret files, OTP 60-second auto-clear
  (never persisted to history), AES-256-GCM Private Vault with platform
  keystore/biometrics and auto-lock, bounded LRU caches, and **Forget Device**
  purge of paired-device data.
- **Local-only diagnostics:** Settings → Help & About → **Export Diagnostics** creates a
  redacted local `sethu-diagnostics-<timestamp>.zip` and reveals it in Finder/Explorer or
  opens Android's share sheet — nothing is uploaded automatically. Two consecutive startup
  crashes within 30 seconds boot a Safe Mode banner with one-click **Reset Optional Modules**.
  Details: [`docs/diagnostics.md`](docs/diagnostics.md).
- **Responsible disclosure / questions:** open an issue at
  [github.com/maker224/sethu/issues](https://github.com/maker224/sethu/issues).
