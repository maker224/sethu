# Sethu 1.1.11 — Release Notes

**Release date:** 2026-12-24
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion
**Version:** macOS 1.1.11 (build 13) · Android 1.1.11 (versionCode 13)

This release makes the Android frosted header compact and adaptive so the scrim
changes are clearly visible without a tall header taking over the screen.

## Downloadables

- `Sethu-1.1.11-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID
  notarized. 2,585,773 bytes. SHA-256
  `b54a30b2d6b64da60545fe38ec875138387dd9514cefb38abe59e8847e62ebd2`
- `Sethu-1.1.11-android.apk` — Android companion, debug-signed for sideloading
  (APK Signature Scheme v2, same signing key as previous releases). 947,439 bytes.
  SHA-256
  `5deb4c321b59e219d5452bbaa73c83eac41b83032061bbf17f74501389fec6d5`
- `SHA256SUMS.txt` — combined checksums for both files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Highlights since 1.1.10

### Android compact frosted header

- Header height is now **dynamic**: `statusBarHeight + 66dp` (~90dp total)
  instead of the previous fixed 136dp, reclaiming ~46dp of vertical space on
  every page.
- Reduced title to 24sp, Connection status to 12sp, tighter padding, smaller
  bottom corner radius 22dp, compact History/Refresh pill buttons.
- Retained and made clearly visible the frosted-glass scrim:
  - ~40% theme-aware translucent glass tint
  - blurred gradient glow backdrop
  - subtle top highlight gradient
  - hairline bottom divider
  - light border + elevation shadow
  - opaque readable Sethu / Connection / History / Refresh controls
- Content remains on a separate scrolling area below the header, so there is no
  mixed text while scrolling.

### Included from 1.1.10 / 1.1.9 / 1.1.8

- Android header scrim parity with macOS.
- macOS transparent titlebar/toolbar with ultraThinMaterial frosted scrim +
  divider for readable scrolling.
- 10 themes on both platforms (System, Light, Dark, Glass, Midnight, Ocean,
  Sunset, Forest, Aurora, Rose).
- Android redesign: bottom navigation Devices / Transfer / Settings / Help,
  dedicated Transfer page, smooth gradient pill buttons/cards, 10-theme
  two-column Settings grid, Contacts permission popup/notification flow.
- In-app Update Now on both platforms.

## Tests

- macOS: **173/173** unit tests pass.
- Android: **53/53** JVM unit tests pass; release APK builds/signs/verifies.
- Emulator Medium_Phone v1.1.11 APK: verified compact dynamic frosted header
  (title/status/buttons bounds tighter), visible highlight/divider, 10-theme
  Settings grid and clean layout.
- Artifacts verified: DMG mounted Info.plist 1.1.11 build 13, fingerprint
  `46db0fe45a101b821d4e`, codesign OK, checksums OK; APK versionName 1.1.11,
  versionCode 13, BuildConfig fingerprint `46db0fe45a101b821d4e`, checksum OK.

## Install macOS

1. Open `Sethu-1.1.11-unsigned.dmg`, drag **Sethu** to **Applications**.
2. Unsigned build: right-click Sethu → Open → Open, or run
   `xattr -dr com.apple.quarantine "/Applications/Sethu.app"`.
3. Grant Local Network, Notifications and Accessibility as needed.

## Install Android

1. Allow installs from your browser/files app and open `Sethu-1.1.11-android.apk`.
2. Open Sethu, allow notifications; enable permissions you want to use.
3. Pick any of the 10 themes in **Settings → Appearance**.

## Upgrading from an older version

- macOS: **Settings → Check for Updates** reports Sethu 1.1.11; click **Update
  Now** to download, verify, swap and relaunch in-app.
- Android: **Check for Updates** reports v1.1.11; tap **Update Now** to download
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

<!-- sethu-release: {"android":{"build":13,"fingerprint":"46db0fe45a101b821d4e","version":"1.1.11"},"macos":{"build":13,"fingerprint":"46db0fe45a101b821d4e","version":"1.1.11"}} -->
