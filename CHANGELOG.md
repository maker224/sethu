# Changelog

All notable changes to KDE Connect Swift are documented here.

## [Unreleased]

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

- 139/139 unit tests pass (including break/adversarial tests and concurrent TLS
  and command-executor stress tests).
- Live integration against official KDE Connect 26.08.2 desktop daemon passed 3
  consecutive runs (Phase 0 1/1, Phase 1 5/5, Phase 2 27 passed / 0 failed /
  2 skipped, no unsupported run-command output warnings).
- Rebuilt unsigned DMG: `dist/KDEConnectSwift-1.0.0-unsigned.dmg`, SHA-256
  `758650381ba3f85e5cc6fb655a983e6131b7cc7b1951066a6e262ea6184568ec`; checksum,
  codesign verify, DMG contents (version 1.0.0, icon, unsigned readme) and fresh
  launch smoke passed.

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
