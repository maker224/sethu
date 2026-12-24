# Sethu 1.1.12 — Release Notes

**Release date:** 2026-12-24
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion
**Version:** macOS 1.1.12 (build 14) · Android 1.1.12 (versionCode 14)

This release redesigns the Android header into a clearly visible floating,
compact frosted-glass card so the header change is immediately obvious and
never crowds the screen.

## Downloadables

- `Sethu-1.1.12-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID
  notarized. 2,585,794 bytes. SHA-256
  `65accdd976f31f153d3a23d10ab37e59f55bd4f280b715513b16817d9edfde36`
- `Sethu-1.1.12-android.apk` — Android companion, debug-signed for sideloading
  (APK Signature Scheme v2, same signing key as previous releases). 947,483 bytes.
  SHA-256
  `dca9d2ffc1898128a99af745c0ccfa79f47901e4c293bf9eead3453744124c7f`
- `SHA256SUMS.txt` — combined checksums for both files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Highlights since 1.1.11

### Android floating compact frosted header

- Header is now a **floating rounded glass card** with 10dp side margins, 2dp
  top / 4dp bottom margins, 24dp rounded corners, light border and elevation
  shadow — visibly different from the old full-width bar.
- Height: `statusBarHeight + 56dp` (~80dp total vs 136dp originally), 21sp Sethu
  title, 11sp Connection status, smaller 11sp History/Refresh pills with tighter
  padding.
- Frosted scrim retained: ~40% theme-aware glass tint, blurred gradient glow
  backdrop, top highlight gradient and hairline bottom divider; title and
  controls stay fully opaque and readable, separated from scrolling content.

### Included from 1.1.11 / 1.1.10 / 1.1.9 / 1.1.8

- macOS transparent full-size titlebar/toolbar with ultraThinMaterial frosted
  header scrim + hairline divider for readable scrolling.
- 10 themes on both platforms: System, Light, Dark, Glass, Midnight, Ocean,
  Sunset, Forest, Aurora, Rose.
- Android redesign: bottom navigation Devices / Transfer / Settings / Help,
  dedicated Transfer page, smooth gradient pill buttons/cards, 10-theme
  two-column Settings grid, Contacts permission popup/notification flow.
- In-app Update Now on both platforms.

## Tests

- macOS: **173/173** unit tests pass.
- Android: **53/53** JVM unit tests pass; release APK builds/signs/verifies.
- Emulator Medium_Phone v1.1.12 APK: verified floating rounded translucent glass
  header card with margin, compact title/status/buttons, visible highlight/
  divider, and 10-theme grid without layout issues.
- Artifacts verified: DMG mounted Info.plist 1.1.12 build 14, fingerprint
  `2a7365fb40c888ed3ab5`, codesign OK, checksums OK; APK versionName 1.1.12,
  versionCode 14, BuildConfig fingerprint `2a7365fb40c888ed3ab5`, checksum OK.

## Install macOS

1. Open `Sethu-1.1.12-unsigned.dmg`, drag **Sethu** to **Applications**.
2. Unsigned build: right-click Sethu → Open → Open, or run
   `xattr -dr com.apple.quarantine "/Applications/Sethu.app"`.
3. Grant Local Network, Notifications and Accessibility as needed.

## Install Android

1. Allow installs from your browser/files app and open `Sethu-1.1.12-android.apk`.
2. Open Sethu, allow notifications; enable permissions you want to use.
3. Pick any of the 10 themes in **Settings → Appearance**.

## Upgrading from an older version

- macOS: **Settings → Check for Updates** reports Sethu 1.1.12; click **Update
  Now** to download, verify, swap and relaunch in-app.
- Android: **Check for Updates** reports v1.1.12; tap **Update Now** to download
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

<!-- sethu-release: {"android":{"build":14,"fingerprint":"2a7365fb40c888ed3ab5","version":"1.1.12"},"macos":{"build":14,"fingerprint":"2a7365fb40c888ed3ab5","version":"1.1.12"}} -->
