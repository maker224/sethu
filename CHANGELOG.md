# Changelog

All notable changes to Sethu are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-12-31

First public launch of Sethu for **macOS, Windows, and Android** — a local-first
continuity suite built on Sethu's independent `sethu.v1` protocol.

### Added

#### Core platform & protocol
- **Sethu Native Protocol (`sethu.v1`)**: Sethu-owned identity, capability
  negotiation, discovery metadata (`_sethu._tcp` primary / `_sethu._udp`
  compatibility) and `sethu.*` packet envelope.
- **Mutually authenticated TLS 1.2 with certificate pinning**, 6-digit
  verification-code pairing, strict self-pairing rejection and pairing-gated
  packet processing on macOS, Windows and Android.
- **Zero-cloud / zero-telemetry architecture**: direct device-to-device LAN
  transport, optional Tailscale or user-hosted relay that forwards only
  encrypted TLS bytes.
- **Isolated `LegacyCompatAdapter`** for legacy `kdeconnect.*` lock packets;
  user-facing interfaces use Sethu naming only.
- **Forget Device** purge of paired-device data (feed, thumbnails, replies,
  clipboard history, Handoff queue and transfer/resume records) across platforms.
- File-backed identity secret fallback and non-interactive keychain guard on
  macOS so Login Keychain prompts are not triggered during background reconnects.

#### Core continuity suite (Slices 1–6)
- **Smart Pasteboard & OTP HUD**: live clipboard sync, 20-item Pasteboard
  Timeline (`sethu.pasteboard.history`, `0600` local storage), OTP detection,
  60-second HUD/clipboard auto-clear, and OTPs never persisted to history.
- **Adaptive Studio Remote**: auto-morphing and manual override across
  Trackpad / Media / Presenter / Action Deck, ~300ms active-app context
  debouncing, live command `stdout`/`stderr` streaming with Cancel and Re-run.
- **Live Drop & Vault**: file/text/link sharing, secure transfer history and
  checksums, progress graphs, macOS Drop Shelf with inline Quick Look previews,
  `sethu.vault.sync` delta reconciliation with path-traversal and symlink
  rejection, and SFTP sharing.
- **Spatial Bridge & Context Rules**: `sethu.bridge.metrics` telemetry,
  opt-in DND mirroring, Call Auto-Mute that restores unmuted/already-muted audio
  correctly, Step Away lock and LAN-drop grace-period auto-lock.
- **Grouped Focus Feed**: app/conversation grouping, search and filters,
  inline `sethu.notification.media` previews, optimistic quick replies,
  dismiss sync and per-app silence.
- **System Surfaces**: macOS Menu Bar popover with OTP pinning, drag-and-drop
  and background persistence; Android Quick Settings tile plus compact 2×2 and
  expanded 4×2 home-screen widgets.

#### Phase 1 — Daily continuity
- **Guest Drop QR portal**: ephemeral token-gated local HTTP portal on macOS,
  Windows and Android with frosted-glass web UI, drag/drop upload, host shared
  files, QR code sheet/window, 15-minute idle auto-shutdown, configurable max
  file size, strict path traversal/symlink rejection and file-received receipt.
- **One-Tap Localhost Tunnel (`sethu.dev.tunnel`)**: desktop host section for
  sharing a localhost port through an authenticated ephemeral LAN proxy (HTTP
  and WebSocket pass-through), with Android Bridge LIVE card and one-tap
  **Open on Phone**, plus clean Stop/disconnect teardown.
- **Live Browser Tab Handoff (`sethu.browser.handoff`)**: `http(s)`-only URL
  validation, active-tab/clipboard send actions and a dismissible floating
  **Continue** pill on macOS, Windows and Android.

#### Phase 2 — Trust, privacy & documents
- **Instant Document Scanner (`sethu.scanner.*`)**: desktop scan trigger and
  live status; Android ML Kit Document Scanner multi-page capture with
  crop/deskew, on-device OCR, searchable PDF/PNG generation and encrypted
  transfer to desktop Downloads with Open / Copy Text / Reveal actions.
- **Locked Private Vault (`sethu.vault.private`)**: AES-256-GCM at-rest
  encryption with encrypted index, 0600/0700 permissions, platform key
  protection (macOS Keychain + Touch ID/password, Windows DPAPI + Windows Hello,
  AndroidKeyStore + BiometricPrompt), no disk thumbnails, exclusion from Guest
  Drop/SFTP, 2-minute idle auto-lock, background/Step Away lock and phone
  approval fallback.
- **Phone Biometric Approval (`sethu.auth.approve`)**: 30-second TTL requests,
  Android `BiometricPrompt` approval, RSA-SHA256 signature over
  `requestId + nonce` using the pinned device identity, pinned-key verification,
  expiry enforcement and nonce replay rejection.

#### Phase 3 — Continuity Studio
- **Continuity Camera & Wireless Mic controls (`sethu.media.camera`)**:
  stream-config negotiation, Torch / Lens / Pause / Mute remote controls,
  Camera2 preview frames from Android to in-app macOS/Windows previews, and
  instant one-click Stop controls.
- **Universal Cursor & Keyboard (`sethu.input.seamless`)**: screen-edge
  handoff state machine with dwell/direction threshold, floating Android
  Accessibility cursor overlay with gesture/text injection, and failsafe
  release via `Esc` × 3 or `Ctrl+Alt+Esc`.
- **Proximity Auto-Wake & Wireless Audio Bridge**: rolling 8-second RSSI
  hysteresis engine that ignores single-sample spikes, Step Away/display wake
  hooks, and Audio Bridge state/control with volume slider, latency readout and
  instant **Stop Audio**.

#### Release engineering & distribution
- **Single-source versioning** in `version.json` with sync/check tooling and
  updated `bump-version.sh`; consumed by macOS project/Info.plist inputs,
  Windows csproj/assembly manifest/installer and Android Gradle directly.
- **macOS universal release builds** (`arm64` + `x86_64`) packaged as branded
  `.dmg` plus updater `.zip`, with Developer ID hardened-runtime signing,
  notarization and ticket stapling automation.
- **Windows packaging**: single-file preview `.exe`, per-user MSI (wixl) and
  Inno Setup `.exe` installer with Start Menu shortcut, optional
  launch-at-login, and uninstall that preserves or optionally purges local
  config; Authenticode signing hooks.
- **Android release builds**: R8-minified, resource-shrunk, release-signed
  universal `.apk` and `.aab` with ProGuard keep rules for Sethu models, ML Kit
  and BiometricPrompt.
- **Manifest-driven auto-updater**: `release-manifest.json` with SHA-256
  checksums for every artifact; macOS and Windows updaters fetch the manifest,
  compare semver and strictly verify checksum/integrity before installing
  (aborting on mismatch or interrupted download).
- **GitHub Actions release workflow** (`.github/workflows/release.yml`) for
  `v*.*.*` tags: version verification, parallel full test suites, parallel
  platform builds, checksum/manifest generation and draft GitHub Release.

### Changed
- Replaced legacy protocol branding in the UI with Sethu naming and
  `sethu.v1` protocol labels.
- Standardized Android UI on a uniform 2×2 48dp tile grid, 48dp buttons, live
  permission Switch rows, 72dp bottom navigation bar with persisted labels
  toggle, and cross-platform Light theme on macOS/Windows/Android.
- Expanded README, privacy policy, Google Play listing kit, release notes and
  release pipeline documentation.

### Security
- Encrypted Private Vault (AES-256-GCM), strict path traversal/symlink
  rejection for Guest Drop, Vault sync and Private Vault, and `0600`/`0700`
  permissions for local history/secret files.
- OTP clipboard auto-clear after 60 seconds that never clears a newer clipboard
  value, and OTPs excluded from pasteboard history.
- Release updater integrity checks fail closed on malformed or mismatched
  SHA-256 digests and never install an unverified archive.

### Verification
- macOS: **303/303** XCTest pass; universal Release build succeeded.
- Windows: Core **66/66** xUnit tests pass; App Release build 0 warnings/0 errors.
- Android: **129/129** debug JVM tests and **129/129** release JVM tests pass;
  `lintDebug` 0 errors.
- Local release dry runs produced universal macOS DMG/ZIP, Windows preview
  EXE + MSI, and Android R8 APK + AAB with `release-manifest.json` checksums
  independently verified.

[1.0.0]: https://github.com/maker224/sethu/releases/tag/v1.0.0
