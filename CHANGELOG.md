# Changelog

All notable changes to KDE Connect Swift are documented here.

## [Unreleased]

### Fixed

- HIGH: UDP discovery broadcast now includes `deviceName`/`deviceType` (and
  empty capabilities), accepted by official KDE Connect 26.08.2 (verified live).
- MEDIUM: initial plugin state is resent after first pairing via new
  `PacketPlugin.devicePaired` hook; official peer battery updates automatically.
- LOW: `runcommand.output` packets are only sent when the peer advertises the
  capability; local output events and command execution unchanged.
- MEDIUM: TCP listener no longer sets `SO_REUSEADDR`, preventing IPv4/IPv6
  duplicate port 1716 binding and reliably falling back to 1717.
- HIGH: `JSONValue.intValue`/`encode` use safe finite/exclusive numeric bounds;
  malformed large integers (Int64.max / 2^63) from LAN/peer packets no longer
  trap or crash.
- HIGH: `PairRequest.isFresh` uses overflow-reporting timestamp arithmetic;
  `Int64.min` pair packets from unpaired peers no longer trap.
- HIGH: SMS attachment receive enforces a maximum size (100 MB default) and
  payload `reserveCapacity` is capped at 16 MB; huge payloadSize cannot OOM/crash.
- HIGH: `SystemCommandExecutor` no longer blocks in `Process.waitUntilExit()`;
  uses a termination-handler continuation and passes repeated/concurrent stress.

### Known issues (open, found during final live verification; pending approval)

- HIGH: `TLSChannel` concurrent `SSLRead`/`SSLWrite` can corrupt SecureTransport
  state and abort intermittently during reconnect/initial-state traffic
  (malloc abort inside `SSLRecordServiceWriteQueueInternal`; live phase 2 passed
  once then crashed). Fix requires serializing all SSLContext access and removing
  recursive `readRaw` retry. (`4T21WAJ2`)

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
