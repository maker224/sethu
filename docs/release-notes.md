# Sethu 1.1.0 — Release Notes

**Release date:** 2026-12-22
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion
**Version:** macOS 1.1.0 (build 2) · Android 1.1.0 (versionCode 2)

Sethu is a native macOS KDE Connect-compatible app plus a native Android companion
implementing KDE Connect protocol v8. This is a proper versioned release (1.1.0)
that supersedes the updated 1.0.0 artifacts; `v1.0.0` remains untouched.

## Downloadables

- `Sethu-1.1.0-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID
  notarized. 2,465,029 bytes. SHA-256
  `67a00b86ec7d7bc96087fb9c45cb0a16124070ccb97b4a208de5171c6ee2bba5`
- `Sethu-1.1.0-android.apk` — Android companion, debug-signed for sideloading
  (APK Signature Scheme v2). 932,323 bytes. SHA-256
  `06808b486acaa241dd9664efe7c9648cb9b51eef72cf928deaf20c5efedaba6e`
- `SHA256SUMS.txt` — combined checksums for both files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Highlights since 1.0.0

- **Themes & Glass design:** Settings → Appearance offers 8 selectable themes
  (System/Follow macOS, Light, Dark, Glass, Midnight, Ocean, Sunset, Forest) with
  frosted `ultraThinMaterial` panels, blurred gradient backdrop, 8 accent colors,
  immediate app/window appearance updates and preferences schema v2 migration.
  System reliably follows macOS; Glass maps the default blue accent to white.
- **Onboarding & permissions:** first-install onboarding sheet, live
  Accessibility/notification status refresh, selected-row white-on-blue device
  colors, sequential right-aligned plugin toggles, single Test Notification
  option, capability notices and structured packet diagnostics.
- **Call sync & caller ID:** Android sends incoming/missed/answered/ended call
  events; caller number via PhoneStateListener and contact name via PhoneLookup;
  Mac shows call alerts/status, pauses media and supports Mute Ringer with
  volume restore.
- **Lock Device:** Android Device Admin force-lock plugin and Enable lock device
  UI; Mac Lock Device quick action works with capability gating and error feedback.
- **In-app update checker:** Android GitHub release checker (version compare,
  APK/release links) and Mac Settings → Updates checker.
- **MPRIS album art:** Android sends album art over the TLS payload channel and
  renders on Mac Remote Media; shuffle/loop reporting where media apps expose it.
- **Android plugin parity:** Ping, Battery, Clipboard, Notifications, Find My
  Phone, Telephony, Lock, System Volume, Contacts vCard sync, SMS/MMS
  conversations/send/attachments, MPRIS + album art, Run Commands (Ring/Vibrate),
  Remote Input touchpad/keyboard, Presenter, Digitizer drawing pad, Share
  text/URL/files via TLS payload, Connectivity Report, SFTP server (Apache MINA
  SSHD, optional full shared-storage mode), plus Android update checker.
- **Reliability:** Android 47/47 unit tests (including real SFTP and TLS payload
  integration tests), macOS 153/153 tests, 25/25 live Android regression against
  official KDE Connect 26.08.2 daemon, release workflow dispatch verified both
  Android and macOS jobs succeed.

## Install macOS

1. Open `Sethu-1.1.0-unsigned.dmg`, drag **Sethu** to **Applications**.
2. Unsigned build: right-click Sethu → Open → Open, or run
   `xattr -dr com.apple.quarantine "/Applications/Sethu.app"`.
3. Grant Local Network, Notifications and Accessibility as needed.

Signed/notarized builds require the repository Developer ID secrets
(`MACOS_CERTIFICATE_P12_BASE64`, etc.); when configured the release workflow
signs and notarizes automatically.

## Install Android

1. Allow installs from your browser/files app and open `Sethu-1.1.0-android.apk`.
2. Open Sethu, allow notifications; enable Notification access for notification
   sync, Enable call sync & caller ID, Enable SMS sync, Lock device (Device
   admin), and optionally Enable full storage access for SFTP.
3. Keep both devices on the same Wi-Fi; add the Mac by IP if discovery is blocked.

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
