# Sethu 1.1.18 — Release Notes

**Release date:** 2026-12-24
**Refreshed:** 2026-12-29 (same version 1.1.18 / build 20; all downloads rebuilt from main commit `73c2db0`)
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion; Windows 10/11 x64 for the Windows preview
**Version:** macOS 1.1.18 (build 20) · Android 1.1.18 (versionCode 20) · Windows 1.1.18 (build 20)

This release fixes the Android in-app updater so it no longer downloads the
update again on every click or offers a re-download of the version already
installed.

**2026-12-28 refresh:** all platform artifacts were rebuilt from the same main
commit (`73c2db0`) with source fingerprint `55ac2e2bc9ba599a52d8` and include:

- **New developer themes (macOS, Android, Windows) + Liquid Glass flagship
  (macOS, Android):** all previous themes were replaced with six official dark
  palettes — **Catppuccin** (Mocha), **Nord**, **Gruvbox** (Dark Medium),
  **Everforest** (Dark Medium), **Tokyo Night** (Night), and **Rose Pine** —
  with 9 accent colors (**White** default), live app-wide re-theme,
  swatch/button pickers, and automatic legacy preference migration (old theme
  names map to the closest new theme without resetting other settings).
  **Liquid Glass** ("Frosted prism & deep translucency") is now the seventh
  flagship theme on macOS and Android (Windows preview retains the six
  palettes): macOS enables behind-window `NSVisualEffectView` `.hudWindow`
  vibrancy under a 72% `#0A0F1A` tint plus subtle midnight radial/cyan/indigo
  glow, `.ultraThinMaterial` + 7% white glass cards, sidebar, Menu Bar Popover
  and OTP HUD with directional 1px `#FFFFFF` 26%→5% specular rims, fixed cyan
  `#38BDF8` accent + `#6366F1` indigo highlight, `#F8FAFC`/`#CBD5E1`/`#94A3B8`
  text tokens, and a prism-gradient picker card (`#0B101B`→`#1E3A5F`→`#38BDF8`
  35%) with gloss sheen, 1px 28% white border, luminous cyan dot and
  cyan-white selected glow/checkmark. Android draws a deep radial midnight
  canvas (`#080D18`→`#0F172A`) with ambient cyan/indigo glows + `RenderEffect`
  blur on Android 12+, 8% white glass surfaces (`#14FFFFFF`) with 1dp
  top-left→bottom-right specular gradient rims across the header, cards,
  bottom bar, Bridge, Drop Vault and Remote surfaces, and a matching custom
  Liquid Glass swatch/subtitle card with luminous selected state.
- **Android ↔ Mac connection stability fix (2026-12-29):** fixed the simultaneous LAN auto-connect race where both devices opened TLS links at the same time and each closed the socket the other kept, producing a connect/disconnect loop (`tlsReadFailed(-50)` / no active link). Only the lexicographically smaller device ID auto-initiates LAN connections now (manual endpoints can dial either way); both macOS and Android also prefer the same deterministic link direction if duplicate links do arrive. macOS `TransportLink` serializes whole-packet writes so concurrent plugin sends cannot interleave TLS records. Both devices should install this update (in-app Check for Updates / downloadables below).
- **Cross-network sync via Sethu Relay (macOS + Android):** paired devices can now sync when they are on different Wi-Fi networks, different ISPs, or cellular. Add a self-hosted relay endpoint (`host:port`) under **Settings → Remote Sync** on both devices; devices connect outbound to the relay and splice through it using a deterministic initiator/acceptor role and an opaque pair key derived from both device IDs + pinned SPKI keys. Traffic stays mutually authenticated and end-to-end TLS-encrypted between the paired devices (certificate pinning unchanged); the relay only forwards bytes, never plaintext. Include `scripts/sethu-relay.py` (Python 3 stdlib, `python3 scripts/sethu-relay.py --port 9443`) and automatic reconnection/backoff; pair once on the same Wi-Fi, then sync remotely.
- **Sethu Handoff** — private, local-first unified inbox across paired macOS
  and Android devices over LAN, manual IP, or Tailscale (`100.64.0.0/10`):
  `sethu.handoff.item` / `.ack` / `.sync` capabilities, unified `HandoffItem`
  schema (file/screenshot/link/text, OCR text, SHA-256+CRC32 attachment
  metadata), persistent offline FIFO queue, reconnect flush, explicit
  ack-before-delivered, duplicate-id re-ack dedupe, and disconnect requeue.
  macOS menu-bar **Handoff Shelf** dropzone (files/folders/images/URLs) plus
  Cmd+V paste, inbox timeline with thumbnails/actions, opt-in FSEvents
  screenshot watcher (localized names supported), on-device Vision OCR with
  **Copy Text (OCR)**, and **Send to Flowlist** (URL template → Flowlist CLI →
  JSONL hook → clipboard). Android **Send to Sethu Handoff** Share Sheet target
  for text/URLs/images/files (offline-safe) and Drop-tab **Handoff Inbox** with
  previews, Copy, Copy OCR Text, Open, and Share.
- **Security & reliability hardening:** ack sender binding, authenticated
  source-device ID, attachment size/payload validation, corrupt queue backup,
  20-item Share Sheet cap, 500-item stored history cap, Share Target lifecycle
  keeps URI grants alive until streams are copied, accurate Sent/Queued
  confirmations after ack, and downloaded filename/display-name fixes.
- **Header refresh placement:** macOS Refresh now lives in the window title bar toolbar as a native toolbar button on the trailing (right) edge, vertically aligned with the sidebar toggle and traffic lights, using a plain `Label("Refresh", systemImage: "arrow.clockwise")` with native system capsule chrome (no custom circle/background); the floating content overlay was removed. Android header keeps Refresh rightmost.
- **Performance:** single-pass SHA-256+CRC32, concurrent Vision OCR, bounded
  cached thumbnails on macOS/Android, unchanged-list rebuild skips in Android,
  off-main Flowlist CLI and Android text-send work, compact queue JSON.
- **Earlier refresh fixes retained:** update checkers on all platforms fetch
  GitHub `releases?per_page=100`, skip drafts/prereleases, select the highest
  stable numeric version (never offering `0.1.2` when `0.1.3` exists or a
  downgrade), plus Android/Windows updater fixes from 1.1.18.
- Refreshed macOS/Android builds keep version/build `1.1.18` / `20` with new
  fingerprint `55ac2e2bc9ba599a52d8`, so installed 1.1.18 macOS/Android builds
  detect the refreshed downloadable as an in-app update.

## Downloadables

- `Sethu-1.1.18-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID
  notarized. 3,688,730 bytes. SHA-256
  `dbff12116b2768dd092b18154bf7f6bb5966443fd3340fe72a1a10229750b252`
- `Sethu-1.1.18-android.apk` — Android companion, debug-signed for sideloading
  (APK Signature Scheme v2, same signing key as previous releases). 1,065,099 bytes.
  SHA-256
  `906d88235362dc5d357419cf7cc01f3f0187ed56e5b113c2ba1067492664d955`
- `Sethu-1.1.18-win-x64-preview.exe` — Windows preview app (self-contained
  single-file x64). 45,308,889 bytes. SHA-256
  `d34a2920b537651e1fa5436f633ffe2b6cb301b826704769d0817b20d4e35c61`
- `Sethu-Setup-1.1.18-win-x64.exe` — Windows Inno Setup installer.
  40,530,004 bytes. SHA-256
  `2132958153753032e8b3954ade3c521cff95c266a003a30d9a774b1490fa2317`
- `SHA256SUMS.txt` — combined checksums for all four files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Highlights since 1.1.17

### Developer themes (2026-12-28)

- Six official developer palettes replace the old theme set on macOS, Android,
  and Windows: **Catppuccin** (Mocha), **Nord**, **Gruvbox** (Dark Medium),
  **Everforest** (Dark Medium), **Tokyo Night** (Night), and **Rose Pine**.
- Legacy saved theme keys migrate safely to the closest new theme; 8 accent
  colors and all existing features remain intact.

### Sethu Handoff (2026-12-28)

- macOS Handoff Shelf and Inbox, Vision OCR, FSEvents localized screenshot
  detection, Copy Text (OCR), Send to Flowlist, Android Share target and
  Handoff Inbox, offline FIFO queue with acknowledgement, dedupe, checksums,
  and Tailscale/manual-IP transport support.

### Update checker fix (2026-12-27 refresh)

- **Newest stable release always wins:** macOS, Android and Windows fetch the
  release list, ignore drafts and prereleases, and select the highest numeric
  version. `0.1.3` is chosen over `0.1.2` regardless of list order; an installed
  `0.1.3` or newer is never offered `0.1.2`.
- **Windows version display:** Settings and sidebar read the installed
  version from the running app assembly (`1.1.18`) instead of a hardcoded
  string.

### Android in-app updater fixes

- Cached downloaded APK with version/URL/SHA-256 metadata; valid cache shows
  **Install Update** without re-downloading; up-to-date clears stale cache;
  empty local fingerprint defers to version/build comparison.

### Included from earlier releases

- Android → Mac file sending uses Sethu’s inverted payload capability (Mac =
  TLS server / Android = TLS client) to avoid macOS
  `tlsReadFailed(-50)`; Android reports real success/failure reasons.
- Sequential Mac → Android files verified saved and visible; destination
  fallback, connect retries, 60s read timeout, stale failed-row cleanup and
  exact failure reasons retained.
- Android Transfer page received-files Open button and persisted transfer
  history; macOS persisted transfer history with Open/Reveal.
- Frosted headers, macOS stale-session cleanup, Android bottom-nav redesign
  and Contacts permission flow.

## Tests

- macOS: **237/237** XCTest tests pass (including 20 Handoff tests, seven-theme
  enumeration/subtitles, Liquid Glass round-trip/migration, Relay endpoint
  parsing/pair-key/role/preamble + preferences round-trip, plus all existing
  suites); Release build succeeds.
- Android: **93/93** JVM unit tests pass (including 6 Handoff tests, 4
  `ThemeSupportTest` catalog/migration/contrast/Liquid-Glass-token tests and 2
  `RelaySupportTest` endpoint/pair-key/role/preamble tests); release APK builds,
  signs, and verifies as `versionName 1.1.18`, `versionCode 20`.
- Windows: **39/39** Core xUnit tests pass; Windows app Debug build succeeds;
  CI silently installs/uninstalls the installer. Windows artifacts were rebuilt
  from commit `73c2db0` in CI run `52454133870`.
- Artifacts verified: DMG Info.plist 1.1.18 build 20, fingerprint
  `55ac2e2bc9ba599a52d8`, codesign OK, checksums OK; APK versionName 1.1.18,
  versionCode 20, BuildConfig/dex fingerprint `55ac2e2bc9ba599a52d8`, checksum
  OK; Windows preview/installer checksums OK; combined `SHA256SUMS.txt`
  verifies.

## Install on each platform

1. macOS: **Settings → Check for Updates → Update Now** (or install
   `Sethu-1.1.18-unsigned.dmg`).
2. Android: **Settings → Check for Updates → Update Now** (or install
   `Sethu-1.1.18-android.apk`).
3. Windows: run `Sethu-Setup-1.1.18-win-x64.exe` (or
   `Sethu-1.1.18-win-x64-preview.exe`).
4. Once downloaded, subsequent clicks show **Install Update** and open the
   installer without downloading again.

## Known limitations

- If an Android failure reason reads `No space left on device`, free storage
  on the phone and resend.
- Android system installer still displays its own install confirmation; Sethu
  cannot install the APK silently.
- Opening a received file on Android depends on an installed viewer app for
  that file type.
- Android app themes apply to Sethu's own interface; system dialogs follow the
  Android system theme.
- Android Contacts sync asks for READ_CONTACTS and uses the system permission
  dialog.
- MPRIS shuffle/loop control depends on media-app custom actions/extras;
  album-art payload is sent Android → Mac when the app exposes local artwork.
- SFTP defaults to app-scoped Downloads; optional All-files access switches the
  root to shared internal storage.
- Developer ID signing/notarization not present in this artifact (no secrets on
  build machine); release workflow supports it when secrets are configured.
- Call sync covers cellular calls; VoIP app calls arrive via notification sync.
- Share file payloads/SMS attachments exist on Android; some third-party MMS
  providers may vary. No support for share-input-devices, virtual monitor, or
  ModemManager telephony.

<!-- sethu-release: {"android":{"build":20,"fingerprint":"55ac2e2bc9ba599a52d8","version":"1.1.18"},"macos":{"build":20,"fingerprint":"55ac2e2bc9ba599a52d8","version":"1.1.18"}} -->
