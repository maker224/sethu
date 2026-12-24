# Sethu 1.1.15 — Release Notes

**Release date:** 2026-12-24
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion
**Version:** macOS 1.1.15 (build 17) · Android 1.1.15 (versionCode 17)

This release hardens incoming file transfers on Android so receiving files from
a Mac is more reliable and any failure now shows its exact reason.

## Downloadables

- `Sethu-1.1.15-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID
  notarized. 2,607,574 bytes. SHA-256
  `8aae106d990aea8edbf64adc0d36e694ddc423e450ae83ec11dd3f68c2e113e2`
- `Sethu-1.1.15-android.apk` — Android companion, debug-signed for sideloading
  (APK Signature Scheme v2, same signing key as previous releases). 953,143 bytes.
  SHA-256
  `c66d10e12cf6ca1fbba2cd386b93387d11065861ec2636998ebe5c0c9c7e5be9`
- `SHA256SUMS.txt` — combined checksums for both files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Highlights since 1.1.14

### Android incoming receive fixes

- **Destination fallback chain:** incoming files are written to Sethu Downloads
  (external app storage) first; if that directory cannot be created or opened,
  the receiver automatically falls back to internal app Downloads and then app
  cache, so device-specific storage quirks no longer fail the transfer.
- **Connection retry + longer read window:** payload connect is retried up to 3
  times with a 3s connect timeout, and the payload read timeout is increased
  from 30s to 60s for slower phones/Wi-Fi.
- **Failure reasons are now visible:** failed transfers store the exact error
  (for example `No space left on device`, timeout, TLS/certificate or socket
  error) and **RECENT TRANSFER ACTIVITY** shows `— failed: <reason>` instead of
  only `— failed`.
- Successful files are saved and recorded separately from history bookkeeping,
  so a history write problem can no longer delete an already-received file.
- `SethuFileProvider` now resolves converted files by their exact path across
  all receive directories (external, internal, cache fallback) so **Open** still
  works whichever directory was used.

### Included from earlier releases

- Android Transfer page lists received files with filename, size, timestamp,
  sender and **Open**; persists transfer history (latest 100).
- macOS persists finished transfers in `share-transfers.json` (0600), shows
  timestamps and **Open** + **Reveal** for sent and received files, and keeps
  history across launches.
- 10 themes on both platforms: System, Light, Dark, Glass, Midnight, Ocean,
  Sunset, Forest, Aurora, Rose.
- macOS transparent titlebar/toolbar with frosted `ultraThinMaterial` scrim +
  divider; Android floating compact frosted-glass header card.
- macOS stale previous-device-session deduplication; Android redesign with
  bottom navigation, Contacts permission flow, and in-app Update Now on both
  platforms.

## Tests

- macOS: **177/177** unit tests pass.
- Android: **53/53** JVM unit tests pass; release APK builds/signs/verifies.
- Emulator Medium_Phone end-to-end receive test against the same Swift KDC
  sender path used by the Mac app: a **370,244-byte** file transferred over TLS
  payload, saved to Sethu Downloads, and recorded as `completed` in
  `sethu_transfers` prefs.
- Earlier v1.1.14 UI check on emulator: received files listed with **Open** and
  tapping **Open** launches the Android viewer resolver.
- Artifacts verified: DMG Info.plist 1.1.15 build 17, fingerprint
  `c25171bb581a3895356b`, codesign OK, checksums OK; APK versionName 1.1.15,
  versionCode 17, BuildConfig fingerprint `c25171bb581a3895356b`, checksum OK.

## Install macOS

1. Open `Sethu-1.1.15-unsigned.dmg`, drag **Sethu** to **Applications**.
2. Unsigned build: right-click Sethu → Open → Open, or run
   `xattr -dr com.apple.quarantine "/Applications/Sethu.app"`.
3. Grant Local Network, Notifications and Accessibility as needed.

## Install Android

1. Allow installs from your browser/files app and open `Sethu-1.1.15-android.apk`.
2. Open Sethu, allow notifications; enable permissions you want to use.
3. Pick any of the 10 themes in **Settings → Appearance**.

## Upgrading from an older version

- macOS: **Settings → Check for Updates** reports Sethu 1.1.15; click **Update
  Now** to download, verify, swap and relaunch in-app.
- Android: **Check for Updates** reports v1.1.15; tap **Update Now** to download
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

<!-- sethu-release: {"android":{"build":17,"fingerprint":"c25171bb581a3895356b","version":"1.1.15"},"macos":{"build":17,"fingerprint":"c25171bb581a3895356b","version":"1.1.15"}} -->
