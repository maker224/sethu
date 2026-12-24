# Sethu 1.1.14 — Release Notes

**Release date:** 2026-12-24
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion
**Version:** macOS 1.1.14 (build 16) · Android 1.1.14 (versionCode 16)

This release makes received files and transfer history visible and openable on
both Android and macOS, so you can always see what was transferred and view it.

## Downloadables

- `Sethu-1.1.14-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID
  notarized. 2,607,564 bytes. SHA-256
  `cd1aca0f3ad51d629bb915d4a3340314e05ed1f98b12dbdd2c85609b53598691`
- `Sethu-1.1.14-android.apk` — Android companion, debug-signed for sideloading
  (APK Signature Scheme v2, same signing key as previous releases). 952,203 bytes.
  SHA-256
  `eb317927d50d66a7b542cd1dd7977d811984014f83cf71f744ea0991e005dc5c`
- `SHA256SUMS.txt` — combined checksums for both files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Highlights since 1.1.13

### Android Transfer page — received files list + Open

- The **RECEIVED FROM MAC** card now lists every received file with its
  **filename, size, timestamp and sender**, plus an **Open** button (tapping the
  row works too).
- Files are handed to system viewers through a new read-only `SethuFileProvider`
  content URI, so images, documents, PDFs, text, etc. can be viewed with the
  appropriate installed app.
- Existing files already in Sethu Downloads are scanned and listed too, even if
  they were received before this update.
- **RECENT TRANSFER ACTIVITY** now shows persisted incoming/outgoing transfer
  records (filename, direction, peer, size, timestamp, state) with the old
  activity log as fallback.
- Transfer history is saved in app preferences (latest 100 records) and survives
  app restarts.

### macOS Transfers — persisted history + Open for sent files

- Transfer history is persisted to
  `~/Library/Application Support/Sethu/share-transfers.json` (0600) and restored
  at launch, so previous transfers no longer disappear after restarting Sethu.
- Every transfer row now shows its timestamp and has **Open** and **Reveal**
  buttons for both sent and received files (whenever the local file still
  exists), including for restored history entries.
- The sidebar Transfers badge and the device Share panel use the merged live +
  persisted history.

### Included from earlier releases

- 10 themes on both platforms: System, Light, Dark, Glass, Midnight, Ocean,
  Sunset, Forest, Aurora, Rose.
- macOS transparent titlebar/toolbar with frosted `ultraThinMaterial` scrim +
  divider for readable scrolling.
- Android floating compact frosted-glass header card with 10dp margins, 24dp
  corners, compact title/status/buttons.
- macOS stale previous-device-session deduplication.
- Android redesign: bottom navigation Devices / Transfer / Settings / Help,
  dedicated Transfer page, 10-theme grid, Contacts permission popup/notification
  flow, in-app Update Now on both platforms.

## Tests

- macOS: **177/177** unit tests pass (includes new transfer history persistence
  and transfer-state Codable round-trip tests).
- Android: **53/53** JVM unit tests pass; release APK builds/signs/verifies.
- Android emulator Medium_Phone v1.1.14 APK: pushed a sample received file into
  Sethu Downloads, verified the Transfer page lists `received-from-mac.txt` with
  size/time and **Open**, history line displays, and tapping **Open** launches
  the system viewer resolver.
- Artifacts verified: DMG Info.plist 1.1.14 build 16, fingerprint
  `1e89347e5e7df8d85071`, codesign OK, checksums OK; APK versionName 1.1.14,
  versionCode 16, BuildConfig fingerprint `1e89347e5e7df8d85071`, checksum OK.

## Install macOS

1. Open `Sethu-1.1.14-unsigned.dmg`, drag **Sethu** to **Applications**.
2. Unsigned build: right-click Sethu → Open → Open, or run
   `xattr -dr com.apple.quarantine "/Applications/Sethu.app"`.
3. Grant Local Network, Notifications and Accessibility as needed.

## Install Android

1. Allow installs from your browser/files app and open `Sethu-1.1.14-android.apk`.
2. Open Sethu, allow notifications; enable permissions you want to use.
3. Pick any of the 10 themes in **Settings → Appearance**.

## Upgrading from an older version

- macOS: **Settings → Check for Updates** reports Sethu 1.1.14; click **Update
  Now** to download, verify, swap and relaunch in-app.
- Android: **Check for Updates** reports v1.1.14; tap **Update Now** to download
  and open the system installer in-app.

## Known limitations

- Android app themes apply to Sethu's own interface; system dialogs (permission
  prompts, package installer) follow the Android system theme.
- Android Contacts sync asks for READ_CONTACTS and uses the system permission
  dialog; Android cannot grant contacts access silently.
- Opening a received file on Android depends on an installed viewer app for that
  file type; unknown types show the system chooser.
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

<!-- sethu-release: {"android":{"build":16,"fingerprint":"1e89347e5e7df8d85071","version":"1.1.14"},"macos":{"build":16,"fingerprint":"1e89347e5e7df8d85071","version":"1.1.14"}} -->
