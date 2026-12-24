# Sethu 1.1.9 — Release Notes

**Release date:** 2026-12-24
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion
**Version:** macOS 1.1.9 (build 11) · Android 1.1.9 (versionCode 11)

This release fixes the macOS transparent header readability issue while keeping
the immersive edge-to-edge look, and carries forward the 10 themes and Android
redesign from 1.1.8.

## Downloadables

- `Sethu-1.1.9-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID
  notarized. 2,585,745 bytes. SHA-256
  `0a40481b74d24add9cc81fef0bdea0b3d529eb89fee4af69d6c7d2293569da95`
- `Sethu-1.1.9-android.apk` — Android companion, debug-signed for sideloading
  (APK Signature Scheme v2, same signing key as previous releases). 947,427 bytes.
  SHA-256
  `6f2fa46cd6b01376cdef1a574800f08a405af9cc0c37f5d50fa0834c96ea9cf6`
- `SHA256SUMS.txt` — combined checksums for both files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Highlights since 1.1.8

### macOS header readability fix

- The fixed window title (`Sethu`) and toolbar no longer collide visually with
  scrolled content. Added `MacWindowHeaderBackdrop`: an `ultraThinMaterial`
  frosted glass scrim with a subtle theme-aware tint and hairline divider behind
  the transparent titlebar/toolbar. Content still extends edge-to-edge and
  blurs beneath the header, but the title and Refresh control stay clearly
  readable while scrolling Settings, devices or any detail page.

### Included from 1.1.8

- **10 themes on macOS + Android:** System, Light, Dark, Glass, Midnight, Ocean,
  Sunset, Forest, Aurora, Rose.
  - macOS Settings → Appearance shows all 10 theme cards.
  - Android Settings → Appearance shows all 10 in a compact two-column swatch
    grid with live app-wide theme switching.
- **Transparent immersive headers:** macOS transparent full-size
  titlebar/toolbar with hidden title and themed background; Android ~40% glass
  header with stronger blur, subtle border and soft shadow.
- **Android redesign:** frosted header with History/Refresh, bottom navigation
  Devices / Transfer / Settings / Help, dedicated Transfer-from-phone-to-Mac page,
  smooth gradient pill buttons, elevated rounded cards.
- **Android contacts permission UX:** foreground popup or high-priority
  notification with tap-to-allow and automatic resync after grant.
- **macOS robustness:** no Keychain prompts (0600 file secrets, prompt guard,
  non-locking temp TLS keychain), aligned connected-device sections, smooth glass
  buttons.
- **In-app Update Now** on both platforms.

## Tests

- macOS: **173/173** unit tests pass; temp Release app scrolled Settings and
  verified the frosted header scrim keeps `Sethu` and the Refresh control
  readable with no mixed text underneath.
- Android: **53/53** JVM unit tests pass; release APK builds/signs and version
  metadata verifies.
- Artifacts verified: DMG mounted Info.plist 1.1.9 build 11, fingerprint
  `41c1ec7392f8a373bc18`, codesign OK, checksums OK; APK versionName 1.1.9,
  versionCode 11, BuildConfig fingerprint `41c1ec7392f8a373bc18`, checksum OK.

## Install macOS

1. Open `Sethu-1.1.9-unsigned.dmg`, drag **Sethu** to **Applications**.
2. Unsigned build: right-click Sethu → Open → Open, or run
   `xattr -dr com.apple.quarantine "/Applications/Sethu.app"`.
3. Grant Local Network, Notifications and Accessibility as needed.

## Install Android

1. Allow installs from your browser/files app and open `Sethu-1.1.9-android.apk`.
2. Open Sethu, allow notifications; enable permissions you want to use.
3. Pick any of the 10 themes in **Settings → Appearance**.

## Upgrading from an older version

- macOS: **Settings → Check for Updates** reports Sethu 1.1.9; click **Update
  Now** to download, verify, swap and relaunch in-app.
- Android: **Check for Updates** reports v1.1.9; tap **Update Now** to download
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

<!-- sethu-release: {"android":{"build":11,"fingerprint":"41c1ec7392f8a373bc18","version":"1.1.9"},"macos":{"build":11,"fingerprint":"41c1ec7392f8a373bc18","version":"1.1.9"}} -->
