# Sethu

A native KDE Connect–compatible macOS app written in Swift (SwiftUI + AppKit),
plus a native Android companion app in [`Android/`](Android/). Both speak KDE
Connect protocol v8, so an Android phone and a MacBook can discover each other
on Wi-Fi, pair with an 8-character verification code, and sync over TLS.

**Version:** 1.1.17 (build 19; Android versionCode 19). Download the macOS DMG and
the Android APK from the [GitHub release](https://github.com/maker224/sethu/releases/tag/v1.1.17).
See [`CHANGELOG.md`](CHANGELOG.md) and [`docs/release-notes.md`](docs/release-notes.md).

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
  view, settings with an in-app GitHub release update checker, 8 selectable visual themes including frosted Glass + 8 accent colors, permissions
  onboarding, help, and a rich `MenuBarExtra`.
- **Persistence & preferences:** versioned `preferences.json` with migration and
  corrupt-file recovery, 0600-file certificate/private-key storage with no
  login-Keychain prompts (non-interactive Keychain guard + unlocked temp TLS
  keychain), persisted device trust, plugin settings, contacts, command allowlist,
  incoming folder, appearance, device name/type, and launch at login.
- **Android companion (`Android/`):** Kotlin-free native Java app (no third-party
  dependencies) implementing the same KDE Connect protocol v8: UDP broadcast
  discovery, manual add-by-IP, TCP + TLS mutual authentication with a persistent
  RSA-2048 certificate (`CN=deviceId`), pairing verification code, certificate
  pinning, pairing accept/reject/timeout/unpair, foreground service for background
  connectivity, Ping, Battery, Clipboard, Notifications (Android notification
  listener forwarding and Mac notification display/reply/actions), Find My Phone
  (ring/stop), and Telephony (incoming/missed/answered/ended call alerts and
  remote ringer mute). See [Android app](#android-app) below.

## Requirements

- macOS 14 or newer.
- Android 8.0+ (API 26+) for the Android companion.
- Building from source: Xcode 16+ (developed with Xcode 27 / Swift 6) and
  [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).
- Building Android: JDK 17+ and Android SDK platform 35/build-tools 35 (Android
  Studio or command-line tools); the Gradle wrapper downloads Gradle 8.11.1.
- Optional for live peer tests: `gdbus` (`brew install glib`) and an Android
  emulator AVD (default `Medium_Phone`) for `scripts/android-live-test.sh`.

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

### Android APK

The GitHub release includes `Sethu-<version>-android.apk` (package
`com.maker224.sethu`, version 1.1.17 / versionCode 19) alongside the macOS DMG, plus a combined
`SHA256SUMS.txt`:

```bash
shasum -a 256 -c SHA256SUMS.txt  # checks every downloaded Sethu artifact
```

1. On the Android phone (Android 8.0+), allow installs from the browser/files app
   you use (Settings → Apps → Special app access → Install unknown apps), then
   open `Sethu-<version>-android.apk` to install.
2. Open **Sethu**. Allow notifications when prompted. For notification sync, tap
   **Enable notification access** and enable Sethu in the system Notification
   access screen.
3. Keep the Mac app open and put both devices on the same Wi-Fi network. Sethu
   appears in the Mac app over UDP broadcast; on the phone the Mac appears under
   **Devices**. If discovery is blocked on your network, enter the Mac's Wi-Fi IP
   under **Connect by IP** (default port `1716`).
4. Tap **Connect**, then **Pair**. Compare the 8-character code on both devices
   and accept on the Mac. The certificate is pinned, and future launches reconnect
   automatically.
5. Use **Ping**, **Send clipboard**, **Send test notification**, or **Ring Mac**
   from the device card; Android notification posts are forwarded to the Mac and
   Mac notifications appear on the phone with Reply/action buttons where supported.

**APK signing:** the downloadable APK is signed with the standard Android debug
keystore (verified with APK Signature Scheme v2) so it installs by sideloading
without a private release key. It is not published on Google Play. The
device-identity certificate and private key are generated on-device and stored in
app-private storage with Android backup disabled.

## Build, test and package

```bash
# Generate the Xcode project from project.yml
xcodegen generate

# Debug build
./scripts/build.sh

# Unit tests (173 tests; file-backed secrets under XCTest)
./scripts/test.sh

# Release DMG + SHA256SUMS.txt in dist/
./scripts/package-release.sh 1.1.17

# Regenerate the app icon set from the 1024 px design
python3 scripts/make-app-icon.py

# Live integration against official KDE Connect 26.08.2 desktop daemon
# (requires gdbus, port 1716 free; backs up/restores official prefs and cleans up)
./scripts/live-integration.sh

# Bump marketing version + build number / versionCode together before a release
./scripts/bump-version.sh 1.1.17

# Android JVM unit tests (53) + debug-signed release APK + checksum in dist/
./scripts/build-android.sh 1.1.17

# Android live integration on an emulator (booted, or starts AVD Medium_Phone)
# against the official KDE Connect 26.08.2 daemon; fresh install, 25 checks
./scripts/android-live-test.sh
```

### Android app

`Android/` is a standalone Gradle project (Android Gradle Plugin 8.9.2, Gradle
8.11.1 wrapper, Java 17, minSdk 26, targetSdk 35, no AndroidX/third-party runtime
dependencies). Source layout:

- `SethuCore` — UDP discovery on 1716, manual host probing, TCP listener
  1716–1764, KDE Connect TCP/TLS role mapping, pairing state machine, reconnect,
  plugin dispatch and UI snapshot state.
- `SethuCrypto` — RSA-2048 key/cert generation (DER/X.509, `CN=deviceId`),
  persistent identity, pairing verification code (larger SPKI first + timestamp,
  SHA-256 first 8 hex uppercase) and PKCS12 `SSLContext`.
- `TlsConnection` — serialized Java `SSLEngine` stream with newline framing.
- `SethuNotificationListener` / `NotificationActionReceiver` — Android
  notification forwarding/cancel and Reply/action/dismiss handling.
- `CallStateTracker` + telephony listener in `SethuCore` — TelephonyManager
  call-state tracking (modern `TelephonyCallback` API 31+ / legacy
  `PhoneStateListener`), CallLog missed-call number lookup, and
  `kdeconnect.telephony` / `kdeconnect.telephony.request_mute` handling.
- `SethuForegroundService` — low-importance ongoing notification keeping the
  engine alive when the app is not in the foreground.
- `MainActivity` — single-screen programmatic UI: identity/name, notification
  access, manual IP, device cards with pair codes/accept/reject, ping, clipboard,
  test notification, ring/stop, unpair, and activity log.

Supported plugin capabilities (advertised in identity): Ping, Battery (receive +
send, legacy battery.request), Clipboard (`clipboard` + `clipboard.connect`),
Notifications (`notification`, `notification.request`/`reply`/`action`), Find My
Phone (`findmyphone.request`), Telephony (`telephony` outgoing events +
`telephony.request_mute` incoming), Lock Device (`lock`/`lock.request`), System
Volume (`systemvolume`), Contacts (`contacts.*`), SMS (`sms.*`), MPRIS
(`mpris`/`mpris.request`), Run Commands (`runcommand*`), Remote Input
(`mousepad.*`), and Share text/URLs and file payload transfers (send/receive with TLS side channel),
SMS attachments (MMS parts), Presenter pointer pad, Drawing tablet/digitizer
pad, real SFTP server (Apache MINA SSHD, random credentials, rooted downloads,
app-private host key, session cleanup), and MPRIS shuffle/loop/albumArtUrl when
available. Incoming/missed calls include caller number/contact name. Connectivity report sends cellular signal strengths live. MPRIS album art is sent
as a payload to the Mac and rendered in Remote Media; Android Settings now has
an in-app GitHub update checker and an optional All-files access mode for SFTP
(full shared storage). Remaining: shuffle/loop depend on media-app custom actions.

**Android limitations:** background clipboard reads are restricted by Android
10+ (sync works while Sethu is focused; use **Send clipboard** to force a send);
notification sync requires Notification access; call sync requires the runtime
Phone permission and shows a **Call sync** button (Call log permission adds
missed-call numbers; incoming-ring caller ID is not available through
`TelephonyCallback` on newer Android); cellular calls are detected via
TelephonyManager, while VoIP app calls still arrive as ordinary notifications;
call sync alerts/mutes the ringer but cannot answer or decline calls; the Mac
receives call notifications through its Telephony plugin and shows the latest
call state in the device header; reply/action delivery to a third-party Android
notification depends on that app exposing `RemoteInput`/actions; the app runs a
foreground service while active but aggressive OEM battery managers may still
need Sethu exempted from battery optimization for always-on background sync.

To build with a Developer ID certificate and notarize locally:

```bash
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
TEAM_ID="TEAMID" \
NOTARY_PROFILE="kdc-notary" \
./scripts/package-release.sh 1.1.17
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
   incoming folder, launch at login, checks for newer Sethu releases on GitHub
   ("Check for Updates" with download/release-page links), and reset/unpair-all
   actions. **Help** lists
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

**Adversarial bug-fix round + versioning/update-checker release (v1.1.1,
2026-12-22):** fixed seven bugs found in adversarial testing plus version/release
tooling and update-checker hardening — Swift TLS handshake timeout on stalled
peers, offline unpair on macOS, UTF-8-byte filename sanitation on Swift + Android,
Android MPRIS `pos`/`length` milliseconds, streamed large-file payload sending on
macOS (no whole-file RAM load), mixed share.request empty text/url fields, Reset
All Data reapplying System appearance, automated version/build/versionCode bump
with source/tag validation, and macOS parser rejection of non-version release
tags. macOS 158/158 tests, Android 48/48 tests; local Release app rebuilt/installed
at `/Applications/Sethu.app` (1.1.1 build 3).

**Android companion (v1.1.1):** `dist/Sethu-1.1.1-android.apk`
(932,375 bytes, SHA-256
`ee81744803270ff26a248a4a4ee0e6ebea5c47d0ac404709acc049060d4f9418`,
versionName 1.1.1 / versionCode 3), APK Signature Scheme v2 verified (Android
debug key, same signing certificate as v1.1.0), 48/48 Android JVM unit tests
pass, and `./scripts/android-live-test.sh` passes 25/25 checks against the
official KDE Connect 26.08.2 daemon. Android supports Ping, Battery, Clipboard,
Notifications, Find My Phone, Telephony + caller ID, Lock Admin, System Volume,
Contacts, SMS/MMS, MPRIS + album art, Run Commands, Remote Input, Presenter,
Digitizer, Share files/text/URLs via TLS payload, Connectivity Report, SFTP
(optional full-storage access), and the in-app GitHub update checker.

**Current macOS artifact:** `dist/Sethu-1.1.1-unsigned.dmg` (2,476,045 bytes,
version 1.1.1 build 3 — bug-fix round, version/update-checker fixes, 8 themes +
Glass design, onboarding/permissions, caller ID, lock/mute, update checker,
MPRIS album art and plugin parity) — SHA-256
`93d35c60eb121f431085a8a502751396ca3584d79093ede240d8055fd471d10e`.
DMG checksum, mount contents (Applications symlink, app, unsigned readme),
`codesign --verify --deep --strict`, version 1.1.1 build 3, AppIcon.icns, and
launch smoke all passed. The artifact is ad-hoc signed and clearly labeled
`-unsigned`; signed/notarized public release still needs a Developer ID
certificate + notarization secrets; the source repository is
https://github.com/maker224/sethu and `main` is pushed. The `v1.1.1` GitHub
release publishes both the macOS DMG and Android APK with a combined
`SHA256SUMS.txt`; `v1.1.0` and `v1.0.0` remain archived untouched.

**Update-checker + version-display release (v1.1.3, 2026-12-23):** in-app update
checks on macOS + Android now compare version → published build/versionCode →
embedded source fingerprint, so refreshed downloadables are offered as an
update; parsers skip malformed/example `sethu-release` marker text in notes prose
and read the real metadata marker (supersedes v1.1.2); user-facing UI shows the
marketing version only (no `(3)`/build count); release scripts embed and publish
the fingerprint marker; `bump-version.sh` requires a strictly greater marketing
version for updated downloadables. macOS 167/167 tests, Android 51/51 tests;
local Release app updated at `/Applications/Sethu.app` (1.1.3 build 5).

**In-app updater + release (v1.1.5, 2026-12-23):** **Update Now** downloads,
verifies and installs the new build inside Sethu instead of opening a browser.
macOS downloads the DMG in-app, verifies GitHub asset SHA-256 digest, checks the
enclosed app's version/build/fingerprint and code signature, stages and swaps
`Sethu.app`, then relaunches automatically. Android downloads the APK in-app,
verifies its SHA-256 digest, serves it through the read-only `ApkFileProvider`
and opens the system package installer. macOS 169/169 tests, Android 52/52 tests;
macOS updater integration harness passed a real download/mount/verify/swap flow.
`dist/` artifacts refreshed for v1.1.4.

**Bug-fix round release (v1.1.6, 2026-12-23):** fixed the 11 Flowlist Sethu/Bugs
items — manual add-by-IP endpoints (no synthetic device IDs), Glass theme
button/control contrast, device-scoped plugin errors, outgoing Reveal,
Android device-name field sync, 8-character Help copy, Ping shortcut targeting,
connectivity summary cleanup, SFTP panel live info refresh, offline Connect/Pair
gating and Android manual-host remove/validation. macOS 173/173 tests, Android
53/53 tests; refreshed dist artifacts fingerprint `dccd66d6c75d78d4d9ad`.

**Android redesign + macOS polish release (v1.1.7, 2026-12-24):** Android gets
a frosted-glass header (blurred gradient backdrop, 60% glass tint, light border,
soft shadow with opaque History/Refresh buttons), smooth gradient pill buttons,
bottom navigation with Devices / Transfer / Settings / Help tabs, a dedicated
Transfer-from-phone-to-Mac page (text/link/clipboard/file), selectable app themes
(Light/Dark/Ocean/Sunset/Forest) in Settings, and foreground/notification
Contacts-permission prompts with automatic resync. macOS gets smooth button
shapes/Glass button styling, aligned device-detail cards, and zero Keychain
prompts (file-only 0600 secrets, process-wide prompt guard, unlocked non-locking
temp TLS keychain prepared before handshakes). macOS 173/173 tests, Android
53/53 tests; emulator UI verified all tabs, live theme switch and contacts
permission dialog.

**Themes + transparent headers release (v1.1.8, 2026-12-24):** expanded to 10
themes on both platforms (System, Light, Dark, Glass, Midnight, Ocean, Sunset,
Forest, Aurora, Rose). Android Settings → Appearance shows a compact 2-column
swatch grid; Android header uses ~40% glass tint with stronger blur/border/shadow.
macOS titlebar/toolbar is now transparent with full-size content and hidden
title text; Settings → Appearance shows all 10 cards. macOS 173/173, Android
53/53 tests; UI screenshots verified both platforms.

**macOS header readability release (v1.1.9, 2026-12-24):** added
`MacWindowHeaderBackdrop` (ultraThinMaterial frosted scrim + theme tint +
hairline divider) behind the transparent macOS titlebar/toolbar so the fixed
“Sethu” title and Refresh button stay readable while scrolled content blurs
underneath instead of mixing. Carries forward all 10 themes, Android redesign
and previous fixes.

**Android header scrim release (v1.1.10, 2026-12-24):** applied the same
frosted-glass scrim treatment to Android as macOS: subtle top highlight
gradient, hairline bottom divider, ~40% theme-aware glass tint over blurred
backdrop, light border and elevation shadow, keeping fixed title/Connection/
History/Refresh readable and visually separated.

**Android compact header release (v1.1.11, 2026-12-24):** Android header height
is now dynamic (`statusBarHeight + 66dp`, ~90dp vs fixed 136dp) with compact
24sp title/12sp status/tighter padding/22dp corners and smaller History/Refresh
pills; frosted highlight/divider/border/shadow retained.

**Android floating header release (v1.1.12, 2026-12-24):** Android header now
floats as a compact rounded frosted glass card (10dp side margins, 24dp corners,
statusBarHeight+56dp, 21sp title, compact buttons) clearly distinguishable from
the old bar.

**Bidirectional payload role fix (v1.1.17, 2026-12-24):** Android→Mac sends
now negotiate inverted TLS payload roles when both apps advertise
`kdeconnect.sethu.payload.inverted` (Mac TLS server / Android TLS client),
fixing `tlsReadFailed(-50)` on macOS; Android send status now reports actual
success or exact failure. Sequential Mac→Android sends with the reported
filenames/sizes verified saved and visible.

**Current macOS artifact:** `dist/Sethu-1.1.17-unsigned.dmg` (2,608,053 bytes,
version 1.1.17 build 19 — fingerprint `63689acca38803571315`) — SHA-256
`599332820be175ebac983e887061c0bfd64c494dd4da22ce992efe1822938083`.
DMG checksum, mount contents, `codesign --verify --deep --strict`, version
1.1.17 build 19 and fingerprint verified.

**Current Android artifact:** `dist/Sethu-1.1.17-android.apk` (953,755 bytes,
versionName 1.1.17 / versionCode 19, fingerprint `63689acca38803571315`) — SHA-256
`7721f95adda0aae33b84acf0fbf2d9c274351687b78f2eddfcd96597fa93595f`.

See [`docs/test-matrix.md`](docs/test-matrix.md) for full PASS/FAIL/SKIP
coverage, bug-fix verification and residual test notes.

## Release workflow

`.github/workflows/release.yml` runs on `v*` tags (or manual dispatch):

- **macOS job:** builds and packages the DMG via `scripts/package-release.sh`;
  unsigned `-unsigned` DMG by default, or signed/notarized when the Developer ID
  secrets `MACOS_CERTIFICATE_P12_BASE64`, `MACOS_CERTIFICATE_PASSWORD`,
  `KEYCHAIN_PASSWORD`, `NOTARY_APPLE_ID`, `NOTARY_TEAM_ID`, `NOTARY_PASSWORD` are
  configured;
- **Android job:** sets up JDK 17, runs `scripts/build-android.sh` (Android JVM
  unit tests + release APK, debug-signed);
- **publish job:** downloads both artifacts, merges build metadata into the
  release notes, writes a combined `SHA256SUMS.txt` covering the DMG and APK, and
  creates/updates the GitHub Release.

CI (`.github/workflows/ci.yml`) runs the macOS build/tests and an Android APK
build job. Git remote `origin` is configured to
https://github.com/maker224/sethu.git. Tag `v1.1.17` is the current versioned
release with fresh DMG/APK artifacts; `v1.1.16`, `v1.1.15`, `v1.1.14`, `v1.1.13`, `v1.1.12`, `v1.1.11`, `v1.1.10`, `v1.1.9`, `v1.1.8`, `v1.1.7`, `v1.1.6`,
`v1.1.5`, `v1.1.4`, `v1.1.3`, `v1.1.2`, `v1.1.1`, `v1.1.0` and `v1.0.0` remain archived untouched. Run `./scripts/bump-version.sh <next-version>` before updating
downloadables so version, build number and Android versionCode always advance
for in-app update checks and package upgrades.

## Project layout

- `Sources/App/` — SwiftUI/AppKit app entry, AppModel, views, panels
- `Sources/KDCProtocol/`, `KDCCrypto/`, `KDCDiscovery/`, `KDCTransport/`,
  `KDCPairing/`, `KDCDeviceManager/`, `KDCPlugins/`, `KDCAppSupport/` — core
  protocol, security, discovery, TLS, pairing, manager, plugins, persistence
- `Resources/` — `Info.plist`, entitlements, asset catalog (app icon + accent)
- `Tests/SethuTests/` — unit tests
- `Android/` — Sethu for Android (Kotlin-free Java, Gradle wrapper, unit tests)
- `Tools/LivePeerHarness/` + `scripts/live-integration.sh` — real-peer harness
- `Tools/AndroidPeerHarness/` — Swift KDC transport peer for Android inbound
  connection checks
- `scripts/` — build, test, packaging, Android APK and live integration helpers
- `docs/kdeconnect-research.md` — protocol/plugin research and implementation notes
- `docs/test-matrix.md`, `docs/release-notes.md` — testing and release docs
- `.github/workflows/` — CI build/test and release workflows
