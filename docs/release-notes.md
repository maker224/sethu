# Sethu 1.1.16 — Release Notes

**Release date:** 2026-12-24
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion
**Version:** macOS 1.1.16 (build 18) · Android 1.1.16 (versionCode 18)

This release clears stale failed transfer rows left over from older Android
builds, so a successful resend no longer leaves an old “failed” entry behind,
and keeps the incoming-receive hardening from 1.1.15.

## Downloadables

- `Sethu-1.1.16-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID
  notarized. 2,607,562 bytes. SHA-256
  `ff152dc1b936276b043fe010b1546208e74d3091874d8cab72e931da06998e4e`
- `Sethu-1.1.16-android.apk` — Android companion, debug-signed for sideloading
  (APK Signature Scheme v2, same signing key as previous releases). 953,251 bytes.
  SHA-256
  `959b7a45be485363c512b8c9b872ed4f870a755330d779c631759291c56a5f12`
- `SHA256SUMS.txt` — combined checksums for both files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Highlights since 1.1.15

### Android transfer history cleanup

- **Legacy failed rows are removed on load** when they have no stored failure
  reason (the v1.1.14 format), so upgrading no longer shows a stale
  unexplained “failed” status in RECENT TRANSFER ACTIVITY.
- **A successful receive supersedes earlier failures** for the same filename,
  removing old failed incoming rows automatically after a resend succeeds.
- Failed rows created by 1.1.15+ still show the exact reason
  (`— failed: <reason>`) so any remaining problem is diagnosable.
- Retains 1.1.15 receive improvements: destination fallback chain (external
  Downloads → internal Downloads → cache), payload connect retries, longer
  60s payload read timeout, and decoupled history recording.

### Included from earlier releases

- Android Transfer page lists received files with filename, size, timestamp,
  sender and **Open**; transfer history persists across restarts.
- macOS persists finished transfers in `share-transfers.json` (0600), shows
  timestamps and **Open** + **Reveal** for sent and received files.
- 10 themes on both platforms: System, Light, Dark, Glass, Midnight, Ocean,
  Sunset, Forest, Aurora, Rose.
- macOS frosted transparent titlebar scrim; Android floating compact frosted
  header card; macOS stale-session deduplication; Android redesign with bottom
  navigation, Contacts permission flow, and in-app Update Now on both platforms.

## Tests

- macOS: **177/177** unit tests pass.
- Android: **53/53** JVM unit tests pass; release APK builds/signs/verifies.
- Earlier end-to-end emulator check (same receive path retained): a
  370,244-byte file transferred from a Swift KDC sender to the Android app was
  saved and recorded `completed`.
- Artifacts verified: DMG Info.plist 1.1.16 build 18, fingerprint
  `d8b0951c752f9765a1ca`, codesign OK, checksums OK; APK versionName 1.1.16,
  versionCode 18, BuildConfig fingerprint `d8b0951c752f9765a1ca`, checksum OK.

## Install macOS

1. Open `Sethu-1.1.16-unsigned.dmg`, drag **Sethu** to **Applications**.
2. Unsigned build: right-click Sethu → Open → Open, or run
   `xattr -dr com.apple.quarantine "/Applications/Sethu.app"`.
3. Grant Local Network, Notifications and Accessibility as needed.

## Install Android

1. Allow installs from your browser/files app and open `Sethu-1.1.16-android.apk`
   (or use **Check for Updates → Update Now** in the app).
2. Open Sethu, then resend the file from the Mac.
3. The old unexplained failed row is gone; if a new receive fails, its exact
   reason appears after `failed:`.

## Upgrading from an older version

- macOS: **Settings → Check for Updates** reports Sethu 1.1.16; click **Update
  Now** to download, verify, swap and relaunch in-app.
- Android: **Check for Updates** reports v1.1.16; tap **Update Now** to download
  and open the system installer in-app.

## Known limitations

- If the Android failure message reads `No space left on device`, free storage
  on the phone and resend the file from the Mac.
- Opening a received file on Android depends on an installed viewer app for that
  file type; unknown types show the system chooser.
- Android app themes apply to Sethu's own interface; system dialogs follow the
  Android system theme.
- Android Contacts sync asks for READ_CONTACTS and uses the system permission
  dialog; Android cannot grant contacts access silently.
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

<!-- sethu-release: {"android":{"build":18,"fingerprint":"d8b0951c752f9765a1ca","version":"1.1.16"},"macos":{"build":18,"fingerprint":"d8b0951c752f9765a1ca","version":"1.1.16"}} -->
