# Sethu 1.1.10 — Release Notes

**Release date:** 2026-12-24
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion
**Version:** macOS 1.1.10 (build 12) · Android 1.1.10 (versionCode 12)

This release applies the same frosted-glass header scrim readability treatment
to the Android app that v1.1.9 added on macOS.

## Downloadables

- `Sethu-1.1.10-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID
  notarized. 2,585,761 bytes. SHA-256
  `47b2bfffbd7c04f9f0b4efab4a8a1966edb0092f19a93ce509b79ae68c303883`
- `Sethu-1.1.10-android.apk` — Android companion, debug-signed for sideloading
  (APK Signature Scheme v2, same signing key as previous releases). 947,415 bytes.
  SHA-256
  `51c590d568d864ecdb84564bbaf26a9c6f4d78c91e149bb72d93d0e00c909f2b`
- `SHA256SUMS.txt` — combined checksums for both files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Highlights since 1.1.9

### Android frosted header scrim

- The Android top header now has the same layered frosted-glass scrim treatment
  as macOS:
  - ~40% theme-aware translucent glass tint over a softened/blurred gradient
    glow backdrop
  - subtle top highlight gradient
  - hairline bottom divider
  - soft elevation shadow and light border
  - fully opaque, readable Sethu title, Connection status, History and Refresh
    buttons
- Fixed header controls stay fixed above the scrolling content area; the scrim
  keeps the header visually distinct and prevents content from mixing with the
  header text.

### Included from 1.1.9 / 1.1.8

- macOS transparent full-size titlebar/toolbar with frosted `ultraThinMaterial`
  scrim + divider, keeping fixed Sethu title/Refresh readable while content
  scrolls beneath.
- 10 themes on both platforms: System, Light, Dark, Glass, Midnight, Ocean,
  Sunset, Forest, Aurora, Rose.
- Android redesign: bottom navigation Devices / Transfer / Settings / Help,
  dedicated Transfer page, smooth gradient pill buttons/cards, 10-theme
  two-column Settings grid, Contacts permission popup/notification flow.
- In-app Update Now on both platforms.

## Tests

- macOS: **173/173** unit tests pass.
- Android: **53/53** JVM unit tests pass; release APK builds/signs/verifies.
- Emulator Medium_Phone v1.1.10 APK: verified transparent frosted header with
  highlight + hairline divider, 10-theme two-column grid and clean layout.
- Artifacts verified: DMG mounted Info.plist 1.1.10 build 12, fingerprint
  `e25078670b57079f2900`, codesign OK, checksums OK; APK versionName 1.1.10,
  versionCode 12, BuildConfig fingerprint `e25078670b57079f2900`, checksum OK.

## Install macOS

1. Open `Sethu-1.1.10-unsigned.dmg`, drag **Sethu** to **Applications**.
2. Unsigned build: right-click Sethu → Open → Open, or run
   `xattr -dr com.apple.quarantine "/Applications/Sethu.app"`.
3. Grant Local Network, Notifications and Accessibility as needed.

## Install Android

1. Allow installs from your browser/files app and open `Sethu-1.1.10-android.apk`.
2. Open Sethu, allow notifications; enable permissions you want to use.
3. Pick any of the 10 themes in **Settings → Appearance**.

## Upgrading from an older version

- macOS: **Settings → Check for Updates** reports Sethu 1.1.10; click **Update
  Now** to download, verify, swap and relaunch in-app.
- Android: **Check for Updates** reports v1.1.10; tap **Update Now** to download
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

<!-- sethu-release: {"android":{"build":12,"fingerprint":"e25078670b57079f2900","version":"1.1.10"},"macos":{"build":12,"fingerprint":"e25078670b57079f2900","version":"1.1.10"}} -->
