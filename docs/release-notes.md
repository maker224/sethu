# Sethu 1.1.8 — Release Notes

**Release date:** 2026-12-24
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion
**Version:** macOS 1.1.8 (build 10) · Android 1.1.8 (versionCode 10)

This release expands appearance themes on both platforms (System, Light, Dark,
Glass, Midnight, Ocean, Sunset, Forest, Aurora, Rose), makes the Android header
more transparent and glass-like with a compact two-column theme gallery, and
gives macOS a fully transparent immersive titlebar/toolbar with a 10-theme
gallery under Settings → Appearance.

## Downloadables

- `Sethu-1.1.8-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID
  notarized. 2,577,792 bytes. SHA-256
  `4497c4ee84dba6bbc1cd1696dd2c1fa54606e3290918e6a682b9614cc3723cfa`
- `Sethu-1.1.8-android.apk` — Android companion, debug-signed for sideloading
  (APK Signature Scheme v2, same signing key as previous releases). 947,423 bytes.
  SHA-256
  `71e20edd9493322c944ba006a77628299c6ce9e8fae80eedc2600a47468e9d80`
- `SHA256SUMS.txt` — combined checksums for both files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Highlights since 1.1.7

### Themes (macOS + Android)

- **10 selectable themes on both platforms:**
  - System (follows OS light/dark), Light, Dark, Glass, Midnight, Ocean,
    Sunset, Forest, **Aurora** (northern lights teal/green/violet) and **Rose**
    (soft rose daylight).
- **macOS:** Settings → Appearance shows all 10 theme cards in the adaptive grid
  (System, Light, Dark, Glass, Midnight, Ocean, Sunset, Forest, Aurora, Rose)
  with preview swatches and the existing 8 accent colors.
- **Android:** Settings → Appearance now shows all 10 themes in a compact
  two-column card grid with color swatches and selection checkmarks; choices
  persist in `sethu_ui` and apply app-wide immediately (including the frosted
  header, cards, buttons and navigation).

### Transparent, immersive headers

- **macOS:** transparent titlebar/toolbar with full-size content view, hidden
  title text and themed window background, so the sidebar/detail content runs
  edge-to-edge behind the traffic lights and glass Refresh toolbar button; the
  titlebar no longer appears as an opaque grey strip.
- **Android:** header glass overlay reduced to ~40% opacity (was 60%) with a
  stronger 34px backdrop blur over layered gradient/glow blobs, bright subtle
  border and elevation shadow; title, Connection status, History and Refresh
  remain fully opaque and readable.

### Retained from 1.1.7

- Android redesign: bottom navigation Devices / Transfer / Settings / Help,
  dedicated Transfer from phone to Mac page, smooth gradient ripple pill
  buttons, elevated rounded cards, History dialog, Help page.
- Android Contacts permission popup or notification with automatic resync.
- macOS aligned device-detail cards, smooth Glass buttons, no Keychain prompts
  (0600 file secrets + process prompt guard + non-locking temp TLS keychain).
- In-app Update Now on macOS + Android.

## Tests

- macOS: **173/173** unit tests pass; temp Release app verified transparent
  full-size titlebar/toolbar and 10 theme cards in Settings → Appearance.
- Android: **53/53** JVM unit tests pass; emulator release APK verified
  10-theme two-column grid in Settings, more transparent frosted header,
  Devices/Transfer/Settings/Help pages and Contacts permission button/flow.
- Artifacts verified: DMG mounted Info.plist 1.1.8 build 10, fingerprint
  `22648fdb325dc3cd2422`, codesign OK, checksums OK; APK versionName 1.1.8,
  versionCode 10, BuildConfig fingerprint `22648fdb325dc3cd2422`, checksum OK.

## Install macOS

1. Open `Sethu-1.1.8-unsigned.dmg`, drag **Sethu** to **Applications**.
2. Unsigned build: right-click Sethu → Open → Open, or run
   `xattr -dr com.apple.quarantine "/Applications/Sethu.app"`.
3. Grant Local Network, Notifications and Accessibility as needed.

Signed/notarized builds require the repository Developer ID secrets
(`MACOS_CERTIFICATE_P12_BASE64`, etc.); when configured the release workflow
signs and notarizes automatically.

## Install Android

1. Allow installs from your browser/files app and open `Sethu-1.1.8-android.apk`.
2. Open Sethu, allow notifications; enable Notification access, call sync,
   SMS sync, lock device and any permissions you want to use.
3. Pick any of the 10 themes in **Settings → Appearance**.

## Upgrading from an older version

- macOS: **Settings → Check for Updates** reports Sethu 1.1.8 on older versions;
  click **Update Now** to download, verify, swap and relaunch in-app. Builds
  older than 1.1.4 use the previous Download Update button once.
- Android: **Check for Updates** reports v1.1.8; tap **Update Now** to download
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

<!-- sethu-release: {"android":{"build":10,"fingerprint":"22648fdb325dc3cd2422","version":"1.1.8"},"macos":{"build":10,"fingerprint":"22648fdb325dc3cd2422","version":"1.1.8"}} -->
