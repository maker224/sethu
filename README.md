# Sethu

A native KDE Connect–compatible macOS app written in Swift (SwiftUI + AppKit).
It talks to official KDE Connect clients (Android, desktop, iOS) over protocol
v8: LAN discovery, TLS-encrypted links with certificate pinning, pairing, and
plugins for notifications, file sharing, clipboard, remote input, media control,
commands, SMS/contacts, SFTP and more.

**Version:** 1.0.0 (build 1). See [`CHANGELOG.md`](CHANGELOG.md) and
[`docs/release-notes.md`](docs/release-notes.md).

## Features

- **Discovery & connection:** UDP broadcast/multicast and mDNS (`_kdeconnect._udp`)
  discovery, manual add-by-IP, TCP listener on 1716–1764, TLS StartTLS with
  self-signed RSA-2048 certificates, certificate pinning after pairing, automatic
  reconnect with backoff, sleep/wake handling.
- **Pairing:** verification-code comparison, accept/reject, 30 s timeout,
  timestamp freshness check, persistent trust store, unpair from either side.
- **Plugins:**
  - Ping, Battery, Clipboard, Connectivity Report
  - Share & Receive (files, text, URLs; progress, cancel, collision-safe saves)
  - Notifications (mirror/display, dismiss, reply, actions; manual/test sends)
  - Find My Phone / Find This Device (ring/stop) and Lock Device (opt-in)
  - Run Commands (local allowlist only; streamed output) and remote command list
  - MPRIS media remote, Pause Music during calls, System Volume
  - Mousepad/Remote Keyboard, Presenter pointer, Digitizer tablet input
  - Telephony events/mute, SMS conversations/send/attachments, Contacts sync
  - SFTP browsing request, Screensaver inhibit (local display sleep prevention)
- **UI:** SwiftUI main window with device sidebar, device detail header, quick
  actions, per-device plugin toggles, all plugin panels, pairing sheet, transfers
  view, settings, permissions onboarding, help, and a rich `MenuBarExtra`.
- **Persistence & preferences:** versioned `preferences.json` with migration and
  corrupt-file recovery, Keychain-first certificate storage with 0600 file
  fallback, persisted device trust, plugin settings, contacts, command allowlist,
  incoming folder, appearance, device name/type, and launch at login.

## Requirements

- macOS 14 or newer.
- Building from source: Xcode 16+ (developed with Xcode 27 / Swift 6) and
  [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).
- Optional for live peer tests: `gdbus` (`brew install glib`).

## Install

Download the DMG from the GitHub release when published (repository: https://github.com/maker224/sethu) or use
the local artifact produced by `./scripts/package-release.sh` in `dist/`:

1. Open `Sethu-<version>[-unsigned].dmg`.
2. Drag **Sethu.app** onto **Applications**.
3. Launch it from Applications.

**Unsigned builds:** without a Developer ID Application certificate, the script
produces `Sethu-<version>-unsigned.dmg`, ad-hoc signed for local
execution and clearly labeled. macOS Gatekeeper will warn on other Macs:
right-click the app → **Open** → **Open**, or remove the quarantine attribute:

```bash
xattr -dr com.apple.quarantine "/Applications/Sethu.app"
```

Signed and notarized builds are produced automatically when the release workflow
has the Developer ID and notarization secrets configured (see below).

## Build, test and package

```bash
# Generate the Xcode project from project.yml
xcodegen generate

# Debug build
./scripts/build.sh

# Unit tests (121 tests; uses file fallback for Keychain under XCTest)
./scripts/test.sh

# Release DMG + SHA256SUMS.txt in dist/
./scripts/package-release.sh 1.0.0

# Regenerate the app icon set from the 1024 px design
python3 scripts/make-app-icon.py

# Live integration against official KDE Connect 26.08.2 desktop daemon
# (requires gdbus, port 1716 free; backs up/restores official prefs and cleans up)
./scripts/live-integration.sh
```

To build with a Developer ID certificate and notarize locally:

```bash
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
TEAM_ID="TEAMID" \
NOTARY_PROFILE="kdc-notary" \
./scripts/package-release.sh 1.0.0
```

## First run and permissions

On first launch the app shows a welcome/onboarding view with its device identity
and permission status. Grant permissions in **System Settings → Privacy &
Security**:

- **Local Network** — required for discovery (UDP 1716, mDNS `_kdeconnect._udp`)
  and connections (TCP 1716–1764). Allow Sethu if devices do not
  appear. The onboarding view shows the computer's LAN IP for manual add-by-IP.
- **Notifications** — used for mirrored phone notifications, call alerts, pings,
  and test notifications. Enable notification permission from the onboarding or
  Settings.
- **Accessibility** — required for remote pointer/keyboard control, presenter
  pointer, drawing-tablet input, media keys, and opt-in screen lock. Without it
  those features are safe no-ops and a guidance event is shown.
- **Apple Events** — needed for Music/Spotify playback control via AppleScript
  (`NSAppleEventsUsageDescription`).
- **Downloads folder** — incoming files are saved to `~/Downloads` by default;
  choose another folder in Settings (`NSDownloadsFolderUsageDescription`).

### Pairing and basic use

1. Put your phone/other computer on the same Wi-Fi network and open KDE Connect.
2. Sethu lists discovered devices in the sidebar; you can also enter
   an IP/host (optionally `:port`) under **Add device by IP**.
3. Select the device and click **Pair** (or accept an incoming pairing request),
   compare the 8-character verification code, and confirm. The certificate is
   pinned on both sides.
4. Use quick actions and plugin panels from the device detail view:
   Ping (⇧⌘P), Find Phone, Lock Device, Mute Ringer, test notification, share
   files/text/URLs, notifications, media/volume, SMS/contacts, run commands, SFTP,
   and remote input.
5. **Transfers** shows all incoming/outgoing file transfers with progress,
   cancel, open and reveal. **Settings** edits this Mac's name/type, appearance,
   incoming folder, launch at login, and reset/unpair-all actions. **Help** lists
   setup and platform notes. The menu bar extra offers quick device actions.

## Platform and plugin notes

- **KDE Connect protocol v8**: JSON packets over TLS 1.2 on TCP 1716; TLS role
  mapping follows official clients (TCP initiator = TLS server).
- **MPRIS on macOS**: no system MPRIS; mapped to media keys and AppleScript for
  Music/Spotify. Album art/stop capabilities are advertised honestly as
  unsupported.
- **Notification capture**: macOS has no public API to capture other apps'
  notifications. Incoming phone notifications are displayed; sending local
  notifications is available via manual/test send and a presenter hook for a
  future bridge.
- **SMS, Contacts, Telephony** require the official Android app's permissions;
  the desktop daemon does not expose them. **SFTP** asks the peer to start a
  session and opens the returned `sftp://` URL in the system default handler
  (Finder has no built-in SFTP client).
- **Lock Device** is opt-in (`Cmd+Ctrl+Q` / opt-in setting) and requires
  Accessibility; unlocking is not supported.
- **Share input devices / virtual monitor / ModemManager** are deferred or
  unsupported; the app does not advertise capabilities it cannot fulfill.
- **Incoming files** are filename-sanitized (no path traversal), collision-safe
  and size-limited. **Run Commands** only execute commands in the local
  allowlist.

## Post-release bug fixes and known issues

All bugs found in the Task 20/21 and break-testing rounds were fixed and
verified in the unreleased post-1.0.0 commits (Flowlist `Bugs` 9/9 done):

- **HIGH — UDP discovery broadcast:** added sanitized `deviceName`/`deviceType`
  + empty capability arrays; official 26.08.2 discovers Swift and initiates
  connections (verified live).
- **MEDIUM — post-pairing initial state:** `PacketPlugin.devicePaired` hook
  resends initial state after pairing (battery verified live automatically).
- **LOW — run-command output capability:** `runcommand.output` packets only sent
  when peer advertised the capability; no unsupported-output warnings live.
- **MEDIUM — TCP listener IPv4/IPv6 coexistence:** removed `SO_REUSEADDR`;
  falls back to 1717 with an IPv6 wildcard regression test.
- **HIGH — large-integer JSON crash (`TD8ABE5W`):** safe finite/exclusive bounds
  in `JSONValue`; hostile `Int64.max` fields rejected cleanly.
- **HIGH — pairing timestamp overflow (`3ZHT9YBA`):** overflow-safe
  `PairRequest.isFresh`; `Int64.min` timestamps rejected safely.
- **HIGH — SMS attachment OOM (`APJ5HCT8`):** attachment max size 100 MB and
  payload initial reserveCapacity capped at 16 MB.
- **HIGH — Run Commands hang (`J7GE5PMW`):** `SystemCommandExecutor` uses a
  `Process.terminationHandler` continuation instead of blocking `waitUntilExit`;
  repeated/concurrent stress test completes in ~0.06 s.
- **HIGH — concurrent TLS crash (`4T21WAJ2`):** `TLSChannel` serializes all
  SecureTransport `SSLContext` access with one `ioLock`; post-handshake TLS uses
  non-blocking sockets with `poll` waits outside the lock; `readRaw` retry is
  iterative; concurrent read/write stress test passes (3 rounds × 3 writers ×
  80 packets each direction) and live integration passed 3 consecutive runs.

**Current artifact:** `dist/Sethu-1.0.0-unsigned.dmg` (rebuilt with all
fixes) — SHA-256
`3643eb4cdfb766f4e1de1118a3b6a4a7dc6a55fcc04bac1a0bf343d9443de87e`.
Fresh launch smoke from the DMG passed (version 1.0.0, window 1080×720, TCP
listener 1716, fresh identity/cert/preferences). The artifact is ad-hoc signed
and clearly labeled `-unsigned`; signed/notarized public release still needs a
Developer ID certificate + notarization secrets; the source repository is
https://github.com/maker224/sethu and `main` is pushed.

See [`docs/test-matrix.md`](docs/test-matrix.md) for full PASS/FAIL/SKIP
coverage, bug-fix verification and residual test notes.

## Release workflow

`.github/workflows/release.yml` runs on `v*` tags (or manual dispatch):

- builds and packages the DMG + `SHA256SUMS.txt` via `scripts/package-release.sh`;
- builds an unsigned, clearly labeled DMG if signing secrets are absent;
- optionally signs with a Developer ID Application certificate and notarizes
  with `notarytool` when these repository secrets are configured:
  `MACOS_CERTIFICATE_P12_BASE64`, `MACOS_CERTIFICATE_PASSWORD`,
  `KEYCHAIN_PASSWORD`, `NOTARY_APPLE_ID`, `NOTARY_TEAM_ID`, `NOTARY_PASSWORD`;
- uploads the artifacts and creates/updates the GitHub Release.

Git remote `origin` is configured to https://github.com/maker224/sethu.git and
`main` is pushed to the fresh public repository. Tagging `v1.0.0` will trigger the
release workflow to publish the unsigned DMG (or add Developer ID/notary secrets
for a signed/notarized release).

## Project layout

- `Sources/App/` — SwiftUI/AppKit app entry, AppModel, views, panels
- `Sources/KDCProtocol/`, `KDCCrypto/`, `KDCDiscovery/`, `KDCTransport/`,
  `KDCPairing/`, `KDCDeviceManager/`, `KDCPlugins/`, `KDCAppSupport/` — core
  protocol, security, discovery, TLS, pairing, manager, plugins, persistence
- `Resources/` — `Info.plist`, entitlements, asset catalog (app icon + accent)
- `Tests/SethuTests/` — unit tests
- `Tools/LivePeerHarness/` + `scripts/live-integration.sh` — real-peer harness
- `scripts/` — build, test, packaging and icon generation helpers
- `docs/kdeconnect-research.md` — protocol/plugin research and implementation notes
- `docs/test-matrix.md`, `docs/release-notes.md` — testing and release docs
- `.github/workflows/` — CI build/test and release workflows
