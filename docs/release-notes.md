# Sethu 1.1.7 — Release Notes

**Release date:** 2026-12-24
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion
**Version:** macOS 1.1.7 (build 9) · Android 1.1.7 (versionCode 9)

This release redesigns the Android app with a frosted-glass header, smooth
buttons, dedicated Devices / Transfer / Settings / Help tabs and selectable app
themes; polishes macOS button shapes and aligns device-detail cards; removes
macOS Keychain prompts during offline reconnects; and adds foreground/notification
Contacts-permission prompts on Android.

## Downloadables

- `Sethu-1.1.7-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID
  notarized. 2,572,836 bytes. SHA-256
  `c093a98c4e169142a95ec1fb73e7a76b0aab50029afc0426fbc91dd4b99d61d2`
- `Sethu-1.1.7-android.apk` — Android companion, debug-signed for sideloading
  (APK Signature Scheme v2, same signing key as previous releases). 946,755 bytes.
  SHA-256
  `713afb4125e7aa35156551a9021255898b011c3c0118205a7dca935045937c72`
- `SHA256SUMS.txt` — combined checksums for both files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Highlights since 1.1.6

### Android redesign

- **Frosted-glass top header:** Sethu title, live Connection status dot/text,
  and fully opaque **History** and **Refresh** pill buttons over a blurred,
  layered blue/indigo/cyan backdrop with 60% glass tint, subtle light border and
  soft elevation shadow.
- **Bottom navigation with dedicated tabs:**
  - **Devices** — local connection card, Connect by IP with validated manual
    hosts, discovered/pairing device cards and actions.
  - **Transfer** — dedicated **Transfer from phone to Mac** page: send text,
    links, clipboard or files to the connected paired Mac, shows the target Mac,
    received-files folder and recent transfer activity.
  - **Settings** — device name/ID, **Appearance** theme picker, permissions &
    sync controls (notifications, call sync, SMS, contacts, lock device,
    full-storage SFTP), and in-app updates.
  - **Help** — getting started, transfer guide, contacts permission notes,
    themes and About.
- **Theme picker:** Light, Dark, Ocean, Sunset and Forest palettes persist in
  app preferences and apply app-wide immediately (cards, inputs, buttons,
  frosted header, nav bar).
- **Smooth buttons and controls:** rounded gradient pill buttons with ripple
  press states, rounded elevated cards/inputs, and pill bottom-nav tabs.

### macOS polish

- **Smoother buttons:** rounded 10pt native button border shape across standard
  controls and an upgraded Glass theme button style with dark translucent
  gradient fill, subtle light outline, soft shadow and press scale animation.
- **Aligned device-detail sections:** header, Connection, Quick Actions, plugin
  toggles, plugin panels, error banner and offline notice now share full-width
  leading alignment inside the connected-device view.
- **No more Keychain prompts:** device certificate/private key now use 0600
  files in Application Support only; a process-wide Keychain prompt guard is
  installed at launch; the temporary TLS identity keychain is explicitly
  unlocked and configured never to lock on sleep or time interval, and is
  prepared non-interactively before every TLS handshake (including offline
  reconnects).

### Android contacts permission

- **Foreground prompt:** when the Mac requests contacts and READ_CONTACTS is
  missing while Sethu is in the foreground, Sethu opens the Android contacts
  permission dialog immediately.
- **Notification prompt:** if Sethu is in the background, a high-priority
  "Allow contacts sync" notification is posted; tapping it opens Sethu and
  triggers the permission dialog. The prompt is rate-limited to avoid spam.
- **Auto-resync:** after permission is granted, Sethu proactively sends the
  contact UID/timestamp list to connected paired Macs so sync continues without
  requiring the app to stay in the foreground.
- **Settings control:** Settings → Permissions & Sync includes an **Allow
  contacts sync** button and reflects granted state.

## Tests

- macOS: **173/173** unit tests pass.
- Android: **53/53** JVM unit tests pass; release APK builds/signs/verifies.
- Emulator UI verification: launched installed v1.1.7 APK on Medium_Phone,
  captured Devices / Transfer / Settings / Help pages, switched Light → Dark
  theme live, verified frosted header and smooth buttons, and verified
  Allow contacts sync opens the system Contacts permission dialog and updates
  status; intent deep-link (`request_contacts_permission`) also opens the
  permission dialog for the notification path.
- Artifacts verified: DMG mounted Info.plist 1.1.7 build 9, fingerprint
  `7344c4d016577a5a3c94`, codesign OK, checksums OK; APK versionName 1.1.7,
  versionCode 9, BuildConfig fingerprint `7344c4d016577a5a3c94`, checksum OK.

## Install macOS

1. Open `Sethu-1.1.7-unsigned.dmg`, drag **Sethu** to **Applications**.
2. Unsigned build: right-click Sethu → Open → Open, or run
   `xattr -dr com.apple.quarantine "/Applications/Sethu.app"`.
3. Grant Local Network, Notifications and Accessibility as needed.

Signed/notarized builds require the repository Developer ID secrets
(`MACOS_CERTIFICATE_P12_BASE64`, etc.); when configured the release workflow
signs and notarizes automatically.

## Install Android

1. Allow installs from your browser/files app and open `Sethu-1.1.7-android.apk`.
2. Open Sethu, allow notifications; enable Notification access, call sync,
   SMS sync, lock device and any permissions you want to use.
3. Pick a theme in **Settings → Appearance** and keep both devices on the same
   Wi-Fi network.

## Upgrading from an older version

- macOS: **Settings → Check for Updates** reports Sethu 1.1.7 on older versions;
  click **Update Now** to download, verify, swap and relaunch in-app. Builds
  older than 1.1.4 use the previous Download Update button once.
- Android: **Check for Updates** reports v1.1.7; tap **Update Now** to download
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

<!-- sethu-release: {"android":{"build":9,"fingerprint":"7344c4d016577a5a3c94","version":"1.1.7"},"macos":{"build":9,"fingerprint":"7344c4d016577a5a3c94","version":"1.1.7"}} -->
