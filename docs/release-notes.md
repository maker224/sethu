# Sethu 1.1.6 — Release Notes

**Release date:** 2026-12-23
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion
**Version:** macOS 1.1.6 (build 8) · Android 1.1.6 (versionCode 8)

This release fixes all 11 open bugs reported in the Flowlist Sethu/Bugs round
(Add device by IP, Glass theme button contrast, stale plugin errors, outgoing
Reveal, Android device-name sync, Help pairing-code copy, Ping shortcuts,
connectivity label noise, SFTP panel refresh, offline Connect/Pair actions and
Android manual-host management) while keeping in-app updates from 1.1.4+.

## Downloadables

- `Sethu-1.1.6-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID
  notarized. 2,565,636 bytes. SHA-256
  `ecc72923ffaccd0de84480ba72bafa788d63fd4b1696c72da25623cc5fa6cadc`
- `Sethu-1.1.6-android.apk` — Android companion, debug-signed for sideloading
  (APK Signature Scheme v2, same signing key as previous releases). 938,295 bytes.
  SHA-256
  `a8429906b9566f5c599acb81ca2fdc7beff6395112793de36f8294c5ef35cfad`
- `SHA256SUMS.txt` — combined checksums for both files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Bug fixes since 1.1.5

### HIGH

- **Add device by IP no longer creates an invalid synthetic device:** manual
  endpoints are stored/displayed separately with a Remove control; Sethu sends
  the unicast discovery trigger and only adds a device when the real peer's
  identity arrives (real protocol device ID). No `manual:host:port` rows and no
  `invalidDeviceId` errors; duplicate endpoints are avoided and remove cleans up
  legacy rows.

### MEDIUM

- **Glass theme button contrast:** Glass controls use a readable dark
  translucent fill with light labels, and picker/control labels render with the
  light control look so standard bordered buttons, Save/Choose/Check for
  Updates/Unpair All/Reset All Data/Open Notification Settings stay readable on
  frosted panels. Selected theme cards/accents keep the white highlight.
- **Stale plugin error banner:** plugin errors are now scoped to the device that
  produced them, cleared on connection/pairing/disconnection/selection changes,
  and SMS panels only auto-request conversations when the device is connected,
  paired and SMS-capable (and retry when pairing/connection completes).

### LOW

- **Outgoing transfer Reveal works:** outgoing `ShareTransfer` records its local
  `sourceURL`; Reveal selects the original source file in Finder.
- **Android device name field syncs sanitized value:** Save name writes the
  normalized/saved name back to the field immediately and refreshes when the
  name changes externally; a longer toast reports the sanitized result.
- **Help copy corrected:** says 8-character pairing code.
- **Ping shortcut unified:** Device → **Ping Selected Device** uses ⇧⌘P and pings
  the selected connected device only; duplicate detail shortcut removed; Help
  matches the behavior. Menu-bar Pair is disabled while a device is disconnected.
- **Connectivity label cleanup:** `ConnectivitySummaryFormatter` hides
  UNKNOWN/IWLAN/zero-strength noise, avoids duplicated “UNKNOWN UNKNOWN 0/4” and
  formats entries like `Vodafone LTE 3/4` (or hides the row when no usable
  cellular signal exists).
- **SFTP panel always refreshes:** connection info is published in
  `sftpConnectionUpdated` events and stored in `DevicePluginState`, and the panel
  renders directly from plugin state so restarted sessions update credentials,
  ports and paths immediately.
- **Offline Connect/Pair actions gated:** Connect/Connect Now only appear when a
  peer address/port is known (otherwise clear Wi-Fi waiting guidance is shown);
  `DeviceManager.connect` throws `missingEndpoint` with a friendly message
  instead of silently doing nothing; disconnected unpaired devices no longer
  expose Pair in context/menu-bar menus.
- **Android manual hosts manageable:** Add host validates IP/hostname and
  optional port (IPv4, hostname, bracketed/unbracketed IPv6), returns a
  user-facing error and keeps the input with an inline red message + Toast on
  invalid input, adds successfully, and renders each persisted host with a
  Remove button.

## In-app updates (from 1.1.4+)

- **Update Now** downloads the published DMG/APK inside Sethu, verifies GitHub
  asset SHA-256 digest and release metadata, and on macOS stages/validates/swaps
  Sethu.app and relaunches automatically; on Android it opens the system package
  installer through the read-only `ApkFileProvider`.
- Update checks compare version → build/versionCode → embedded source
  fingerprint and parse the `sethu-release` metadata marker (skipping example
  markers in prose). Current v1.1.5 app can click **Update Now** to install
  v1.1.6 in-app.

## Tests

- macOS: **173/173** unit tests pass (new tests for manual endpoints without
  synthetic devices, outgoing Reveal, connectivity summary, SFTP session info
  update, offline connect guidance, plugin error scoping, selected-device ping
  targeting and version display).
- Android: **53/53** JVM unit tests pass (new manual-host validation tests).
- Release artifacts verified: DMG mounted Info.plist 1.1.6 build 8, fingerprint
  `dccd66d6c75d78d4d9ad`, codesign verify OK, checksum OK; APK versionName 1.1.6,
  versionCode 8, BuildConfig fingerprint `dccd66d6c75d78d4d9ad`, checksum OK.

## Install macOS

1. Open `Sethu-1.1.6-unsigned.dmg`, drag **Sethu** to **Applications**.
2. Unsigned build: right-click Sethu → Open → Open, or run
   `xattr -dr com.apple.quarantine "/Applications/Sethu.app"`.
3. Grant Local Network, Notifications and Accessibility as needed.

Signed/notarized builds require the repository Developer ID secrets
(`MACOS_CERTIFICATE_P12_BASE64`, etc.); when configured the release workflow
signs and notarizes automatically.

## Install Android

1. Allow installs from your browser/files app and open `Sethu-1.1.6-android.apk`.
2. Open Sethu, allow notifications; enable Notification access for notification
   sync, Enable call sync & caller ID, Enable SMS sync, Lock device (Device
   admin), and optionally Enable full storage access for SFTP.
3. Keep both devices on the same Wi-Fi; add the Mac by IP if discovery is blocked.

## Upgrading from an older version

- macOS: **Settings → Check for Updates** reports Sethu 1.1.6 is available on
  older versions; click **Update Now** to download, verify, swap and relaunch
  in-app. Builds older than 1.1.4 use the previous Download Update button once.
- Android: **Check for Updates** reports v1.1.6 on older versions; tap **Update
  Now** to download and open the system installer in-app.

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

<!-- sethu-release: {"android":{"build":8,"fingerprint":"dccd66d6c75d78d4d9ad","version":"1.1.6"},"macos":{"build":8,"fingerprint":"dccd66d6c75d78d4d9ad","version":"1.1.6"}} -->
