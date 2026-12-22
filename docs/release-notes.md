# Sethu 1.1.1 — Release Notes

**Release date:** 2026-12-22
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion
**Version:** macOS 1.1.1 (build 3) · Android 1.1.1 (versionCode 3)

Sethu is a native macOS KDE Connect-compatible app plus a native Android companion
implementing KDE Connect protocol v8. This release packages the adversarial
bug-fix round and fixes version/build handling so every downloadable update has a
new version, build number and Android versionCode, letting the in-app update
checkers detect releases correctly.

## Downloadables

- `Sethu-1.1.1-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID
  notarized. 2,476,045 bytes. SHA-256
  `93d35c60eb121f431085a8a502751396ca3584d79093ede240d8055fd471d10e`
- `Sethu-1.1.1-android.apk` — Android companion, debug-signed for sideloading
  (APK Signature Scheme v2, same signing key as previous releases). 932,375 bytes.
  SHA-256
  `ee81744803270ff26a248a4a4ee0e6ebea5c47d0ac404709acc049060d4f9418`
- `SHA256SUMS.txt` — combined checksums for both files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Highlights since 1.1.0

### Bug fixes

- **TLS handshake timeout (HIGH):** stalled/silent peers can no longer hang the
  macOS app on “Connecting…” or leak handshake tasks/threads; the handshake,
  including the payload side channel, now times out cleanly.
- **Offline unpair on macOS (MEDIUM):** paired devices can be unpaired while
  disconnected; stored trust, plugin settings and pending reconnects are cleared.
- **Filename sanitation (MEDIUM, Swift + Android):** sanitized names are bounded
  by 200 UTF-8 bytes with oversized extensions capped and multibyte names safely
  truncated, preventing filesystem errors on receive.
- **Android MPRIS timeline (MEDIUM):** `pos`/`length` now use protocol
  milliseconds instead of being multiplied by 1000; `Seek` remains microseconds.
- **Large-file sharing memory use (MEDIUM, macOS):** outgoing files are streamed
  from disk in 64 KiB chunks instead of loading up to 2 GiB into RAM.
- **Mixed share packets (LOW):** empty `text`/`url` fields no longer drop a valid
  file payload in the same packet.
- **Reset All Data appearance (LOW):** resetting data now reapplies the System
  theme immediately.

### Versioning and in-app updates

- Added `scripts/bump-version.sh` to update macOS
  `MARKETING_VERSION`/`CURRENT_PROJECT_VERSION` and Android
  `versionName`/`versionCode` together.
- Release scripts now validate that requested versions match the repository and
  verify the built DMG/APK contain the expected version/build/versionCode; the
  release workflow rejects tags that do not match the project version.
- macOS GitHub release parsing now rejects non-version tags instead of offering a
  bogus update; in-app update checks report update available for 1.1.1 on 1.1.0
  and up to date on 1.1.1 (Android parity maintained).
- Combined `SHA256SUMS.txt` generation is order-independent and includes both
  DMG and APK artifacts.

## Tests

- macOS: **158/158** tests pass (added malformed update-version regression test;
  includes stalled-handshake, offline-unpair, streamed payload and share tests).
- Android: **48/48** JVM unit tests pass; release APK verified versionName 1.1.1,
  versionCode 3, APK Signature Scheme v2.

## Install macOS

1. Open `Sethu-1.1.1-unsigned.dmg`, drag **Sethu** to **Applications**.
2. Unsigned build: right-click Sethu → Open → Open, or run
   `xattr -dr com.apple.quarantine "/Applications/Sethu.app"`.
3. Grant Local Network, Notifications and Accessibility as needed.

Signed/notarized builds require the repository Developer ID secrets
(`MACOS_CERTIFICATE_P12_BASE64`, etc.); when configured the release workflow
signs and notarizes automatically.

## Install Android

1. Allow installs from your browser/files app and open `Sethu-1.1.1-android.apk`.
2. Open Sethu, allow notifications; enable Notification access for notification
   sync, Enable call sync & caller ID, Enable SMS sync, Lock device (Device
   admin), and optionally Enable full storage access for SFTP.
3. Keep both devices on the same Wi-Fi; add the Mac by IP if discovery is blocked.

## Upgrading from an older version

- macOS: **Settings → Check for Updates** reports Sethu 1.1.1 is available on
  1.1.0 and up to date on 1.1.1; download the DMG and drag Sethu to Applications.
- Android: **Check for Updates** reports v1.1.1 on 1.1.0 and offers the APK;
  installing it upgrades in place (same debug signing key, higher versionCode 3).

## Known limitations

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
