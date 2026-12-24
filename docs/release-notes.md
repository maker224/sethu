# Sethu 1.1.13 — Release Notes

**Release date:** 2026-12-24
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion
**Version:** macOS 1.1.13 (build 15) · Android 1.1.13 (versionCode 15)

This release fixes stale previously-connected sessions appearing as separate
devices in the macOS app.

## Downloadables

- `Sethu-1.1.13-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID
  notarized. 2,594,200 bytes. SHA-256
  `0ad529b1ac9713c6dbfcf309c07597928903f4aa3825ceb91965cce8061e054d`
- `Sethu-1.1.13-android.apk` — Android companion, debug-signed for sideloading
  (APK Signature Scheme v2, same signing key as previous releases). 947,487 bytes.
  SHA-256
  `efb8b53df5afea57cef01944abce3ef1918a5742694ad9c0081ffe5c23ac2418`
- `SHA256SUMS.txt` — combined checksums for both files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Highlights since 1.1.12

### macOS stale-session deduplication

- **Unpaired discovered devices disappear when they leave the network** instead
  of lingering forever as “Offline” rows.
- **Superseded unpaired duplicate rows are removed** when the same phone
  name/type is rediscovered or connects with a new identity (for example after
  an Android app data reset or reinstall).
- **Old unpaired discovery shadows of a live paired device are ignored** and
  removed from discovery.
- **Completing a new pairing removes older paired sessions** with the same
  phone name/device type (from the device list and `paired-devices.json`, and
  closes their stale links).
- **Startup deduplicates stored paired sessions** by name/device type, keeping
  only the most recently paired identity so old previous sessions cannot
  reappear after relaunch.
- Added regression tests for stale unpaired replacement and startup paired
  session deduplication.

### Included from earlier releases

- macOS transparent full-size titlebar/toolbar with frosted `ultraThinMaterial`
  header scrim + hairline divider for readable scrolling.
- Android floating compact frosted-glass header card (10dp margins, 24dp
  corners, ~80dp tall) with compact title/status/buttons.
- 10 themes on both platforms: System, Light, Dark, Glass, Midnight, Ocean,
  Sunset, Forest, Aurora, Rose.
- Android redesign: bottom navigation Devices / Transfer / Settings / Help,
  dedicated Transfer page, smooth gradient pill buttons/cards, 10-theme grid,
  Contacts permission popup/notification flow.
- In-app Update Now on both platforms.

## Tests

- macOS: **175/175** unit tests pass (added stale-session replacement and
  startup paired dedupe tests).
- Android: **53/53** JVM unit tests pass; release APK builds/signs/verifies.
- Artifacts verified: DMG mounted Info.plist 1.1.13 build 15, fingerprint
  `4b849ce8080f0bef87bb`, codesign OK, checksums OK; APK versionName 1.1.13,
  versionCode 15, BuildConfig fingerprint `4b849ce8080f0bef87bb`, checksum OK.

## Install macOS

1. Open `Sethu-1.1.13-unsigned.dmg`, drag **Sethu** to **Applications**.
2. Unsigned build: right-click Sethu → Open → Open, or run
   `xattr -dr com.apple.quarantine "/Applications/Sethu.app"`.
3. Grant Local Network, Notifications and Accessibility as needed.

## Install Android

1. Allow installs from your browser/files app and open `Sethu-1.1.13-android.apk`.
2. Open Sethu, allow notifications; enable permissions you want to use.
3. Pick any of the 10 themes in **Settings → Appearance**.

## Upgrading from an older version

- macOS: **Settings → Check for Updates** reports Sethu 1.1.13; click **Update
  Now** to download, verify, swap and relaunch in-app.
- Android: **Check for Updates** reports v1.1.13; tap **Update Now** to download
  and open the system installer in-app.

## Known limitations

- Android app themes apply to Sethu's own interface; system dialogs (permission
  prompts, package installer) follow the Android system theme.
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

<!-- sethu-release: {"android":{"build":15,"fingerprint":"4b849ce8080f0bef87bb","version":"1.1.13"},"macos":{"build":15,"fingerprint":"4b849ce8080f0bef87bb","version":"1.1.13"}} -->
