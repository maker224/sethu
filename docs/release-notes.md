# Sethu 1.1.18 — Release Notes

**Release date:** 2026-12-24
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion
**Version:** macOS 1.1.18 (build 20) · Android 1.1.18 (versionCode 20)

This release fixes the Android in-app updater so it no longer downloads the
update again on every click or offers a re-download of the version already
installed.

## Downloadables

- `Sethu-1.1.18-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID
  notarized. 2,608,044 bytes. SHA-256
  `0b2e385005938e4d3b4f272c879e270207d771d651b269e2632b15e1592851ca`
- `Sethu-1.1.18-android.apk` — Android companion, debug-signed for sideloading
  (APK Signature Scheme v2, same signing key as previous releases). 954,371 bytes.
  SHA-256
  `bf80058324eec8f95aa76da9ebc4ca58bbac8694f0f6e5e3e3b50605a7d0c157`
- `SHA256SUMS.txt` — combined checksums for both files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Highlights since 1.1.17

### Android in-app updater fixes

- **No repeated downloads:** the downloaded APK is now cached with its version,
  URL and SHA-256 metadata. If the cached APK is still valid for the pending
  release, **Update Now** becomes **Install Update** and opens the Android
  system installer directly — no network request or new file download.
- **No stale cache after updating:** when **Check for Updates** reports you are
  up to date, any previously downloaded update APK/cache metadata is cleaned up
  automatically.
- **Local/debug builds no longer see phantom updates:** an app build without an
  embedded source fingerprint (for example a local Android Studio run) now
  relies on the version/build number instead of treating an empty fingerprint
  as different from the release fingerprint. The same version and versionCode
  reports `You're up to date` instead of repeatedly offering the release APK.
- Returning from the “install unknown apps” permission screen re-enters the
  same cache-aware update path.
- Validation of a cached APK recomputes and verifies its SHA-256 before
  launching the installer.

### Included from earlier releases

- Android → Mac file sending uses Sethu’s inverted payload capability (Mac =
  TLS server / Android = TLS client) to avoid macOS
  `tlsReadFailed(-50)`; Android reports real success/failure reasons.
- Sequential Mac → Android files verified saved and visible; destination
  fallback, connect retries, 60s read timeout, stale failed-row cleanup and
  exact failure reasons retained.
- Android Transfer page received-files Open button, persisted transfer history;
  macOS persisted transfer history with Open/Reveal.
- 10 themes on both platforms, frosted headers, macOS stale-session cleanup,
  Android bottom-nav redesign and Contacts permission flow.

## Tests

- macOS: **177/177** unit tests pass.
- Android: **53/53** JVM unit tests pass (updated empty-fingerprint update
  rule); release APK builds/signs/verifies.
- Emulator updater verification:
  - Debug 1.1.17 build with empty fingerprint → **Check for Updates** shows
    `You're up to date (v1.1.17).`
  - Debug 1.1.16 build → Update available v1.1.17 → **Update Now** downloads
    once (cache `Sethu-update.apk` 953,755 bytes + version/url/SHA-256 metadata)
    and opens the package installer.
  - Relaunch → **Check for Updates** shows
    `Update v1.1.17 is already downloaded — ready to install.` and the button
    becomes **Install Update**; tapping it opens the system installer with the
    cached APK’s mtime unchanged (no re-download).
- Artifacts verified: DMG Info.plist 1.1.18 build 20, fingerprint
  `ea3c7de38a16ad0fbec0`, codesign OK, checksums OK; APK versionName 1.1.18,
  versionCode 20, BuildConfig fingerprint `ea3c7de38a16ad0fbec0`, checksum OK.

## Install both sides

1. macOS: **Settings → Check for Updates → Update Now** (or install
   `Sethu-1.1.18-unsigned.dmg`).
2. Android: **Settings → Check for Updates → Update Now** (or install
   `Sethu-1.1.18-android.apk`).
3. Once downloaded, subsequent clicks show **Install Update** and open the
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

<!-- sethu-release: {"android":{"build":20,"fingerprint":"ea3c7de38a16ad0fbec0","version":"1.1.18"},"macos":{"build":20,"fingerprint":"ea3c7de38a16ad0fbec0","version":"1.1.18"}} -->
