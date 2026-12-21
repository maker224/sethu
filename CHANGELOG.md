# Changelog

All notable changes to Sethu are documented here.

## [Unreleased]

### Added

- **Incoming/missed call sync (Android telephony plugin + Mac call UI):**
  Android now advertises `kdeconnect.telephony` (outgoing) and
  `kdeconnect.telephony.request_mute` (incoming) and uses `TelephonyCallback`
  (API 31+) / `PhoneStateListener` (API 26–30) with a `CallStateTracker` state
  machine to send `ringing`, `missedCall`, and `talking` events with `isCancel`
  cleanup packets. Missed-call numbers are resolved from CallLog when Call log
  permission is granted; Mac receipt of ringing/talking/pause/resume media via
  the existing PauseMusicPlugin, TelephonyPlugin presents call notifications,
  the device header shows the current call state (cleared on cancel), and
  **Mute Ringer** sends `telephony.request_mute`, which mutes the Android ring
  stream/ringer mode for the ringing call and restores the previous volume/mode
  afterward. Android manifest/UI add Phone state + Call log + Modify audio
  permissions and an **Enable call sync** button. Added 5 `CallStateTrackerTest`
  cases (Android total 13/13); emulator + TLS test-peer verification covered
  incoming/missed/answered/ended sequences, missed-call caller number, ringer
  mute, and volume restore; `scripts/android-live-test.sh` still passes 25/25;
  README/AGENTS/test matrix updated. Release APK/DMG assets not refreshed yet.
- **In-app update checker (Settings → Updates):** shows the current Sethu
  version/build and checks the public GitHub `releases/latest` endpoint for a
  newer release. Displays checking progress, up-to-date, update-available
  (version + Download Update / Release Notes actions), and friendly network/API
  error states. Version comparison is numeric (`1.10.0 > 1.9.0`), and DMG asset
  selection prefers a signed DMG over an unsigned fallback. Added 10 unit tests
  (`UpdateCheckerTests`) covering version parsing/ordering, release JSON/asset
  parsing, HTTP/network error mapping, URLProtocol fetch headers, and AppModel
  state transitions.
- **Android companion app (`Android/`, package `com.maker224.sethu`):** native
  Java implementation of KDE Connect protocol v8 with UDP discovery + manual
  add-by-IP, TCP listener 1716–1764, BSD/Java TLS mutual authentication using a
  persistent on-device RSA-2048 certificate (`CN=deviceId`), pairing
  verification code/accept/reject/timeout/unpair, certificate pinning and
  automatic reconnect, foreground service for background connectivity, and
  Ping, Battery, Clipboard, Notifications (Android `NotificationListenerService`
  forwarding/cancel plus Mac notification display/reply/actions), and Find My
  Phone ring/stop plugins. Single-screen programmatic UI with pairing codes,
  device cards, manual host, clipboard/test/ring actions, notification-access
  button and activity log. Gradle 8.11.1 wrapper + AGP 8.9.2, release build
  script `scripts/build-android.sh`, 8 JVM unit tests, reproducible live test
  `scripts/android-live-test.sh`, Swift transport peer
  `Tools/AndroidPeerHarness`, and CI/release workflow jobs that build and attach
  the APK. See README and `docs/release-notes.md`.

### Changed

- Branding: replaced remaining user-visible “KDE Connect” text in the macOS app
  (Permissions & Onboarding and empty-device prompts) and Android UI with
  **Sethu**. KDE Connect protocol identifiers (`kdeconnect.*`), KDC* internal
  type names, and compatibility documentation remain unchanged.
- Permissions & Onboarding: removed the Accessibility **Re-check** button and
  the Notifications **Request Permission** button; Notifications now shows a
  green ready signal with the permission status caption and keeps **Open
  Notification Settings**.

### Fixed

- HIGH: UDP discovery broadcast now includes `deviceName`/`deviceType` (and
  empty capabilities), accepted by official KDE Connect 26.08.2 (verified live).
- MEDIUM: initial plugin state is resent after first pairing via
  `PacketPlugin.devicePaired`; official peer battery updates automatically.
- LOW: `runcommand.output` packets are only sent when the peer advertises the
  capability; local output events and command execution unchanged.
- MEDIUM: TCP listener no longer sets `SO_REUSEADDR`, preventing IPv4/IPv6
  duplicate port 1716 binding and reliably falling back to 1717.
- HIGH: `JSONValue` uses safe finite/exclusive numeric bounds; malformed large
  integers (Int64.max / 2^63) from LAN/peer packets no longer trap or crash.
- HIGH: `PairRequest.isFresh` uses overflow-reporting timestamp arithmetic;
  `Int64.min` pair packets from unpaired peers no longer trap.
- HIGH: SMS attachment receive enforces a maximum size (100 MB default) and
  payload `reserveCapacity` is capped at 16 MB; huge payloadSize cannot OOM/crash.
- HIGH: `SystemCommandExecutor` no longer blocks in `Process.waitUntilExit()`;
  uses a termination-handler continuation and passes repeated/concurrent stress.
- HIGH: `TLSChannel` concurrent `SSLRead`/`SSLWrite` could corrupt SecureTransport
  and SIGABRT during reconnect/plugin traffic; all SSLContext access now uses a
  single `ioLock`, post-handshake TLS is non-blocking with `poll` waits outside
  the lock, and `readRaw` retry is iterative.

### Verified

- Android: 13/13 JVM unit tests pass (`ProtocolUnitTest` 8 + `CallStateTrackerTest` 5); `./scripts/android-live-test.sh` passes
  25/25 checks on a fresh install of `dist/Sethu-1.0.0-android.apk` against the
  official KDE Connect 26.08.2 daemon (discovery, TLS connect, pairing code
  match + pin, pinned reconnect after restart, battery both ways, ping both
  ways, notifications/test/listener, Find My Phone ring/stop, remote unpair).
  Additional test peer + Swift KDC transport checks covered inbound TCP/TLS
  from the Mac side, incoming pairing, clipboard both ways, and Mac→Android
  notification display/cancel. The live suite ran on the protocol-identical
  pre-branding APK (`02c9d62e...`); the refreshed branding APK passes 8/8 unit
  tests and release build/signature verification (APK Signature Scheme v2,
  Android debug key), SHA-256
  `f2374887fb6f98fad9eec39df441a0dc24907efd22005e5539b0e860c51087ef`.
- 149/149 macOS unit tests pass (including 10 update-checker tests, break/adversarial
  tests and concurrent TLS and command-executor stress tests); Android adds 8/8
  JVM unit tests.
- Live integration against official KDE Connect 26.08.2 desktop daemon passed 3
  consecutive runs (Phase 0 1/1, Phase 1 5/5, Phase 2 27 passed / 0 failed /
  2 skipped, no unsupported run-command output warnings).
- Refreshed release artifacts (2026-12-22, onboarding UI tweak + Sethu branding
  + in-app update checker): `dist/Sethu-1.0.0-unsigned.dmg`, SHA-256
  `efa8c46a1aed1f4b2bb8deda2eea4d91a345e25a3f8250c149a8806ee7e5ba0a`;
  `dist/Sethu-1.0.0-android.apk`, SHA-256
  `f2374887fb6f98fad9eec39df441a0dc24907efd22005e5539b0e860c51087ef`.
  Combined `SHA256SUMS.txt` verified, DMG codesign/mount/version/icon/launch
  smoke passed, APK Signature Scheme v2 verified, both uploaded to the GitHub
  `v1.0.0` release and downloaded checksums verified.

## [1.0.0] - 2026-12-21

### Added

- Native SwiftUI/AppKit macOS app implementing KDE Connect protocol v8
  (packet codec, identity, RSA-2048 certificates, TLS StartTLS transport with
  certificate pinning/TOFU, UDP + mDNS discovery, manual add-by-IP, pairing
  verification code/state machine, auto-reconnect and wake handling).
- Plugin framework and plugins: Ping, Battery, Clipboard, Connectivity Report,
  Share & Receive (files/text/URLs with progress/cancel/safe filenames), Notification
  sync/reply/actions, Find My Phone / Find This Device, Lock Device (opt-in),
  Run Commands (local allowlist + streamed output), MPRIS remote, Pause Music
  during calls, System Volume, Mousepad/Remote Keyboard, Presenter, Digitizer,
  Telephony, SMS, Contacts, SFTP, Screensaver Inhibit.
- Native UI: sidebar device list, device detail header/quick actions/plugin
  toggles, all plugin panels, pairing sheet, transfers view, settings, permissions
  onboarding, help, and `MenuBarExtra`.
- Persistence: versioned `preferences.json` with migration and corrupt-file
  recovery, Keychain-first certificate storage with 0600 file fallback, pinned
  paired-device store, plugin settings, contacts cache, command allowlist,
  incoming folder, appearance, device name/type, launch at login (`SMAppService`).
- Release tooling: 1024 px macOS app icon set, Release DMG with
  drag-to-Applications layout and checksums (`scripts/package-release.sh`),
  GitHub release workflow (optional Developer ID signing/notarization or clearly
  labeled unsigned DMG), README and release notes.
- Testing: 121 unit tests, reproducible live harness/script against official KDE
  Connect 26.08.2 desktop daemon (`scripts/live-integration.sh`), manual matrix
  in `docs/test-matrix.md`.

### Known issues

- HIGH: UDP discovery broadcast identity omits `deviceName`; official KDE Connect
  26.08.2 rejects it as invalid and does not initiate a connection. Swift can
  still discover/connect from its own side. Fix pending before public release.
- MEDIUM: initial battery state is sent before pairing and not resent after first
  pairing until battery state changes or a manual refresh.
- LOW: `RunCommandPlugin` sends `kdeconnect.runcommand.output` to peers that did
  not advertise the capability (official desktop daemon logs a discarded-packet
  warning; command execution still succeeds).
- MEDIUM: TCP listener can bind IPv4 1716 alongside the official daemon's IPv6
  wildcard listener when both run on the same Mac, intermittently preventing the
  outgoing connection/pairing; logged as `FBBB1FV6`.
- Headless official-daemon clipboard/share-text host assertions and Android-only
  plugin live interop remain to be exercised manually on a device/emulator; see
  `docs/test-matrix.md`.

### Notes

- 1.0.0 local release artifacts are ad-hoc signed and clearly labeled
  `-unsigned` because no Developer ID Application certificate is installed on
  the build machine. See `docs/release-notes.md` for installation instructions.
