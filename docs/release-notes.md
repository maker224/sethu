# Sethu 1.1.18 — Release Notes

**Release date:** 2026-12-24
**Refreshed:** 2026-12-28 (same version 1.1.18 / build 20; all downloads rebuilt from main commit `548a10e`)
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion; Windows 10/11 x64 for the Windows preview
**Version:** macOS 1.1.18 (build 20) · Android 1.1.18 (versionCode 20) · Windows 1.1.18 (build 20)

This release fixes the Android in-app updater so it no longer downloads the
update again on every click or offers a re-download of the version already
installed.

**2026-12-28 refresh:** all platform artifacts were rebuilt from the same main
commit (`548a10e`) with source fingerprint `0c1b7c1dd8d3bf8100d1` and include:

- **Sethu Handoff** — private, local-first unified inbox across paired macOS
  and Android devices over LAN, manual IP, or Tailscale (`100.64.0.0/10`):
  `sethu.handoff.item` / `.ack` / `.sync` capabilities, unified `HandoffItem`
  schema (file/screenshot/link/text, OCR text, SHA-256+CRC32 attachment
  metadata), persistent offline FIFO queue, reconnect flush, explicit
  ack-before-delivered, duplicate-id re-ack dedupe, and disconnect requeue.
  macOS menu-bar **Handoff Shelf** dropzone (files/folders/images/URLs) plus
  Cmd+V paste, inbox timeline with thumbnails/actions, opt-in FSEvents
  screenshot watcher, on-device Vision OCR with **Copy Text (OCR)**, and
  **Send to Flowlist** (URL template → Flowlist CLI → JSONL hook → clipboard).
  Android **Send to Sethu Handoff** Share Sheet target for text/URLs/images/
  files (offline-safe) and Drop-tab **Handoff Inbox** with previews, Copy,
  Copy OCR Text, Open, and Share.
- **Security & reliability hardening:** ack sender binding, authenticated
  source-device ID, attachment size/payload validation, corrupt queue backup,
  20-item Share Sheet cap, 500-item stored history cap, accurate Sent/Queued
  confirmations after ack, and Share Target lifecycle keeps URI grants alive
  until streams are copied.
- **Performance:** single-pass SHA-256+CRC32, concurrent Vision OCR, bounded
  cached thumbnails on macOS/Android, unchanged-list rebuild skips in Android,
  off-main Flowlist CLI and Android text-send work, compact queue JSON.
- **Earlier refresh fixes retained:** update checkers on all platforms fetch
  GitHub `releases?per_page=100`, skip drafts/prereleases, select the highest
  stable numeric version (never offering `0.1.2` when `0.1.3` exists or a
  downgrade), and Android/Windows/updater fixes from 1.1.18.
- Refreshed macOS/Android builds keep version/build `1.1.18` / `20` with new
  fingerprint `0c1b7c1dd8d3bf8100d1`, so installed 1.1.18 macOS/Android builds
  detect the refreshed downloadable as an in-app update.

## Downloadables

- `Sethu-1.1.18-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID
  notarized. 3,563,502 bytes. SHA-256
  `cc7bdeb354e035370a4f9be4ada00a3d62c622d3e91e48834be7f314c005c07f`
- `Sethu-1.1.18-android.apk` — Android companion, debug-signed for sideloading
  (APK Signature Scheme v2, same signing key as previous releases). 1,056,279 bytes.
  SHA-256
  `e273e4f69a50a5bbc2807167a2aa7b73f61e05d075eeb5bc7b38f86618614f10`
- `Sethu-1.1.18-win-x64-preview.exe` — Windows preview app (self-contained
  single-file x64). 45,308,888 bytes. SHA-256
  `ef32f1a32842bb5f38b9935ccd6d582b14b37a38d59479106a7b1d6d624750bf`
- `Sethu-Setup-1.1.18-win-x64.exe` — Windows Inno Setup installer.
  40,529,362 bytes. SHA-256
  `1ff63f67dea8e3d68e3a2240e8bbd51e1f5d0c71dafd0cb520544ca149fb3e30`
- `SHA256SUMS.txt` — combined checksums for all four files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Highlights since 1.1.17

### Sethu Handoff (2026-12-28)

- macOS Handoff Shelf and Inbox, Vision OCR, FSEvents localized screenshot
  detection, Copy Text (OCR), Send to Flowlist, Android Share target and
  Handoff Inbox, offline FIFO queue with acknowledgement, dedupe, checksums,
  and Tailscale/manual-IP transport support.
- Hardening and performance work listed in the 2026-12-28 refresh summary.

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
- 10 themes on both platforms, frosted headers, macOS stale-session cleanup,
  Android bottom-nav redesign and Contacts permission flow.

## Tests

- macOS: **236/236** XCTest tests pass (20 Handoff tests including schema,
  capability gating, offline FIFO/dedupe/ack, file payload/checksum, ack/source
  binding, corrupt queue backup, thumbnails, Vision OCR, localized FSEvents
  screenshots, and off-main Flowlist exporter); Release build succeeds.
- Android: **87/87** JVM unit tests pass (6 Handoff tests including
  ACTION_SEND text/URL/single-multiple, caps, checksums, corrupt queue backup);
  `scripts/build-android.sh 1.1.18` builds, signs, and verifies APK.
- Windows: **39/39** Core xUnit tests pass; CI silently installs and uninstalls
  the installer. Windows artifacts were rebuilt from commit `548a10e` in CI.
- Artifacts verified: DMG Info.plist 1.1.18 build 20, fingerprint
  `0c1b7c1dd8d3bf8100d1`, codesign OK, checksums OK; APK versionName 1.1.18,
  versionCode 20, BuildConfig fingerprint `0c1b7c1dd8d3bf8100d1`, checksum OK;
  Windows preview/installer checksums OK; combined `SHA256SUMS.txt` verifies.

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

<!-- sethu-release: {"android":{"build":20,"fingerprint":"0c1b7c1dd8d3bf8100d1","version":"1.1.18"},"macos":{"build":20,"fingerprint":"0c1b7c1dd8d3bf8100d1","version":"1.1.18"}} -->
