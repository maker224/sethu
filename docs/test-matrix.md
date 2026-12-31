# Sethu — Test Matrix (Task 20)

Date: 2026-12-21
Host: macOS 27.3 (26C62), Apple silicon, Xcode 27.2, Swift 6 strict concurrency
Real peer: official **Sethu 26.08.2** macOS desktop daemon
(`sethu-desktop-macos-clang-arm64.dmg`), driven headlessly with
`QT_QPA_PLATFORM=offscreen` over an isolated DBus session.
Android emulator: an AVD (`Medium_Phone`, Play Store image) exists on the host,
but no Android Sethu APK/account was set up; Android-only plugins are
covered by unit/protocol tests and marked below. The desktop daemon satisfies the
task's "Android emulator and/or desktop daemon" integration requirement.

## Commands executed

| Check | Command | Result |
|---|---|---|
| Unit tests (CI-equivalent, unsigned) | `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` | **PASS** — 121/121 tests |
| Debug build | `xcodebuild -project Sethu.xcodeproj -scheme Sethu -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build` | **PASS** — BUILD SUCCEEDED |
| App launch smoke | `open -n ".../Sethu.app"` | **PASS** — window 1080×720, TCP listener ready on 1716, no Keychain prompt; idle RSS ≈ 111 MB, 0% CPU |
| Live peer integration (reproducible script) | `./Sethu peer integration` | **PASS** — phase 1: 4 passed / 0 failed; phase 2: 27 passed / 0 failed / 2 skipped |
| Live peer harness (latest manual run, fresh pair) | `/tmp/kdc-live-harness` built from `Sethu peer harness/main.swift` | **PASS** — 28 passed / 0 failed / 2 skipped |

CI workflow (`.github/workflows/ci.yml`) runs `xcodegen generate`, the same
unsigned Debug build and test commands on `macos-latest`. GitHub Actions itself
was not triggered from this local environment; the exact commands were executed
locally with the CI environment variables.

### Live integration coverage (`Sethu peer integration`)

The script caches the official 26.08.2 DMG, starts an isolated DBus session and
official daemon, compiles `Sethu peer harness` from the app sources, backs up
and restores any pre-existing `~/Library/Preferences/sethu`, then runs:

* **Phase 1 — fresh pairing**: Swift discovers the official daemon via UDP,
  opens the outgoing TCP/TLS link, official requests pairing, Swift accepts with
  matching 8-char verification code, both sides pin the certificate; pair kept.
* **Phase 2 — pinned-certificate reconnect + full plugin matrix**: fresh Swift
  process reuses the same identity/certificate/paired store, reconnects using the
  pinned certificate without re-pairing (auto-connect), then exercises the plugin
  matrix below and finally unpairs (verified removed on both sides).

Passing live checks: discovery/connect, verification code match, pair completion
+ certificate pin, pinned reconnect after restart, battery official→Swift,
battery Swift→official after manual refresh, ping both directions,
find-this-device ring/stop, find-my-phone send, clipboard Swift→official send
path, share text/URL/file official→Swift, share file Swift→official (byte hash
match), run-command list Swift→official, official triggers Swift allowlisted
command and receives streamed stdout, official command list→Swift, Swift triggers
official configured command (side-effect file), notification Swift→official
visible in official `activeNotifications`, notification action official→Swift,
MPRIS player list Swift→official, MPRIS `PlayPause` official→Swift reaches the
media controller, system volume/mute official→Swift, sink list Swift→official,
remote keyboard key press official→Swift reaches the input injector, unpair
removes trust both sides.

Skipped live checks (official 26.08.2 headless daemon limitations, not Swift
failures): clipboard official→Swift via DBus (QtDBus skips the overloaded
`sendClipboard(QVariant)` method; offscreen QClipboard is not backed by the host
pasteboard) and host-pasteboard assertion for share-text Swift→official (packet
sent without error; official's offscreen QClipboard cannot be read from the
harness).

## Plugin / flow matrix

Legend: **PASS** = verified (unit + live API where applicable); **FAIL** = defect
found and logged in Flowlist `Sethu/Bugs`; **SKIP** = not executable
in this headless/desktop-peer environment, covered by unit tests or noted gap.
UI wiring was build/preview inspected; deep interactive click-through of every
panel was not automated (API and protocol layers were exercised live).

### Protocol, transport, discovery, pairing, manager

| Flow | Unit | Live peer | Status / Notes |
|---|---|---|---|
| Packet codec/framing, malformed/oversized/CRLF/unknown-field JSON | PASS | — | ProtocolTests |
| Packet type validation, identity validation/sanitization | PASS | PASS | Identity fields accepted by official 26.08.2 |
| RSA-2048 self-signed cert generation, X.509 inspect, tamper detection | PASS | PASS | Official TLS handshake with Swift cert |
| Certificate/private key store, Keychain-first + 0600 fallback, corrupt recovery | PASS | — | Persistence/CryptoTests; ad-hoc dev build falls back safely |
| UDP discovery receive + outgoing connect | PASS | PASS | Swift discovers official broadcast and connects (official bound TCP 1716, Swift 1717) |
| UDP discovery broadcast Swift→official | PASS (own codec) | **FAIL** | Official logs "Invalid identity packet received": Swift broadcast omits `deviceName` (official validates it) — **BUG 6BN2MC0N (HIGH, open)** |
| mDNS `_sethu._udp` advertise/browse/TXT | PASS | SKIP | Official daemon mDNS fails "No route to host" in this environment; Swift mDNS browser saw official service |
| Manual add-by-IP parsing/probe | PASS | — | UI field present; unreachable port rejected |
| TCP listener port fallback (1716→1717 next to official daemon) | PASS | PASS | Verified in live runs |
| TLS StartTLS role mapping (initiator=TLS server), post-TLS identity, wrong CN/mismatch rejection | PASS | PASS | Official 26.08.2 handshake + plugin negotiation |
| Certificate pinning/TOFU, pinned mismatch rejected, unpaired packet filtering | PASS | PASS | Pinned reconnect after process restart PASS live |
| Pairing request/code/accept/reject/timeout, ±30 min timestamp, unpair | PASS | PASS | Official-initiated pairing code matched; unpair cleared both sides; Swift-initiated/reject/timeout covered by unit tests |
| Auto-connect, auto-reconnect backoff, wake handling | PASS | PASS (restart reconnect) | True network-change/sleep-wake live test not performed; `handleWake` unit-tested |
| Capability negotiation, per-device plugin toggles, routing | PASS | PASS | Official `loadedPlugins` matched Swift's registered capabilities (16 plugins) |
| Persistence: identity, trust/pinned cert, plugin settings, commands, contacts, preferences | PASS | PASS (pinned reconnect) | PersistenceTests + live restart reconnect |

### Plugins

| Plugin / flow | Unit | Live peer | Status / Notes |
|---|---|---|---|
| Ping (send/receive/custom message/notifier) | PASS | PASS | Official↔Swift custom-message ping delivered; Swift→official send path |
| Battery (receive + periodic/change send) | PASS | PASS | Official→Swift 97–98%; Swift→official after manual force refresh |
| Battery initial state on first pairing | — | **FAIL** | Official DBus battery stays `-1` until manual refresh; protected packet sent pre-pairing dropped and not resent — **BUG ADED0PNG (MEDIUM, open)** |
| Clipboard (local/remote sync, connect timestamp, echo prevention) | PASS | SKIP / PASS send path | Official→Swift DBus skipped by official headless QtDBus; Swift send path PASS; full two-way clipboard covered by unit tests |
| Connectivity report (request/parse/empty reply) | PASS | SKIP | Official desktop peer has no cellular report |
| Share & Receive: text/URL/file official→Swift | PASS | PASS | Text + clipboard, URL event (no auto-open), 220 KB file byte-matched |
| Share & Receive: file Swift→official | PASS | PASS | 180 KB file saved in official Downloads, byte-matched |
| Share & Receive: multi-file update, progress, cancel, size/path traversal, safe filenames | PASS | — | ShareTests |
| Share text Swift→official | PASS | PASS (packet) | Send path exercised; host clipboard assertion skipped due official offscreen QClipboard |
| Notifications: receive/present/reply/action/dismiss/request sync | PASS | PASS (action/echo) | Official→Swift action packet delivered; Swift→official notification visible in official `activeNotifications`; system capture limitation documented |
| Notifications: send local/test notification Swift→official | PASS | PASS | Official active notification listed |
| Find My Phone (Swift→peer request) / Find This Device (ring, second ring stop, timeout) | PASS | PASS | Alarm play/stop verified via recording alarm |
| Lock Device (lock.request, opt-in lock, failure handling, unlock unsupported) | PASS | SKIP | Official desktop daemon lacks lock plugin; default disallows lock |
| Run Commands: local allowlist, unknown-key rejection, executor streaming | PASS | PASS | Official `remotecommands.triggerCommand` executed Swift command; streamed stdout "kdc-live-ok" received; daemon logs unsupported output packets (see low bug) |
| Run Commands: Swift requests/executes official command | PASS | PASS | Official configured command executed (side-effect file); official desktop plugin does not send output packets back |
| Run Commands: output capability filtering | PASS (send) | **FAIL (protocol noise)** | Swift always sends `sethu.studio.runcommand.output`; official 26.08.2 logs "discarding unsupported packet" — **BUG 64N75288 (LOW, open)** |
| MPRIS: local player list/control, remote requests/states | PASS | PASS | Official requested player list ("Mock Player"), `PlayPause` action reached mock media controller |
| Pause music during calls | PASS | SKIP | Telephony packet not generated by desktop peer |
| System volume: local sink list, remote volume/mute/default | PASS | PASS | Official→Swift volume 77 + mute reached mock audio controller; Swift sink list reached official `sinks` |
| Mousepad pointer/scroll/click/keyboard helpers | PASS | PASS (remote keyboard route) | Official remote keyboard `sendKeyPress("a")` reached mock injector; pointer actions unit-tested with mock injector |
| Presenter normalized pointer overlay | PASS | SKIP | Unit-tested with mock injector; no live pointer movement in headless harness |
| Digitizer sessions/pointer mapping | PASS | SKIP | Unit-tested; live tablet input requires Android/UI |
| Accessibility-denied safe no-op + guidance event | PASS | — | RemoteInputTests |
| Telephony events, call notifications, mute ringer | PASS | SKIP | Official desktop plugin not loaded (no Android peer); capability/route logic unit-tested |
| SMS conversations/requests/send/attachments | PASS | SKIP | Unit-tested; Android peer not used |
| Contacts sync/cache/vCard parsing/phone matching | PASS | SKIP | Unit-tested; Android peer not used |
| SFTP request/startBrowsing/URL/error/in-memory credentials | PASS | SKIP | Unit-tested; official desktop peer lacks SFTP plugin; default opener not invoked live |
| Screensaver inhibit (power assertion lifecycle, no false capabilities) | PASS | — | Local-only plugin; unit-tested with mock power manager |
| Deferred/unsupported: share-input-devices, virtual monitor, ModemManager | PASS (honesty) | — | Evaluated/documented in Task 17; no false capabilities advertised |

### UI / manual flows

| Flow | Result | Notes |
|---|---|---|
| App launch, main window, sidebar, Library routes, manual IP field, welcome state | PASS | Window 1080×720 renders; listener ready; idle 0% CPU / ~111 MB RSS |
| Menu bar extra (device submenus, ping/find/pair/unpair, quit) | PASS | Built; menu bar item present in smoke launch |
| Pairing sheet (code, accept/reject/cancel, auto-dismiss) | PASS | Built + previews compile; protocol side live-tested; direct mouse click-through not automated |
| Device detail: header, connect/pair/unpair, quick actions, plugin toggles, offline states | PASS | Built + previews compile; APIs live/unit-tested; direct click-through not automated |
| Plugin panels: Share, Notifications, Media, Volume, SMS, Contacts, Commands, SFTP, Remote Input | PASS | Views wired to AppModel + typed plugin state; build/preview compile; underlying APIs exercised live/unit |
| Transfers view, Settings (folder, appearance, login item, device name/type, reset/unpair), Onboarding, Help | PASS | Build + launch; persistence/settings unit-tested; routes rendered in sidebar |
| Accessibility labels + keyboard shortcuts (⇧⌘P ping, refresh, find phone) | PASS | Present in code and compiled; no automated VoiceOver audit |
| Dark/light appearance | PASS | Semantic system colors + `.preferredColorScheme`; dark screenshot captured; light mode not separately screenshot-verified |

### Adversarial / negative tests

| Case | Result | Evidence |
|---|---|---|
| Malformed JSON, wrong types, missing/invalid fields, oversized framer line | PASS | ProtocolTests |
| Path traversal/oversized incoming file/batch metadata/empty payload | PASS | ShareTests, TransportTests |
| Wrong certificate CN, pinned certificate mismatch, pre-TLS target mismatch | PASS | CryptoTests, TransportTests |
| Unpaired peers allowed only identity/pair packets | PASS | TransportTests, PairingTests |
| Stale pairing timestamp, pairing timeout, incoming reject | PASS | PairingTests |
| Unknown run-command key never executed | PASS | RunCommandTests |
| Accessibility denied → no injection, guidance event | PASS | RemoteInputTests |
| Lock failure reported; lock disabled by default | PASS | FindLockTests |
| Corrupt persisted JSON backed up and recovered safely | PASS | PersistenceTests |
| Invalid SFTP state/missing connection errors | PASS | SFTPTests |

## Bugs found (logged in Flowlist `Sethu/Bugs`)

| ID | Priority | Summary | Status |
|---|---|---|---|
| `6BN2MC0N` / `01MACPQRKWZN3YB76Y6BN2MC0N` | **HIGH** | UDP discovery broadcast identity omits `deviceName`; official Sethu 26.08.2 rejects it as invalid and does not initiate a connection | Open — awaiting approval to fix |
| `ADED0PNG` / `01MACQMGRACVJK1EC1ADED0PNG` | MEDIUM | Post-pairing initial state not resent: peer never receives Swift battery until local battery changes or manual refresh | Open — awaiting approval to fix |
| `64N75288` / `01MACQMGXBS790ZNKG64N75288` | LOW | `RunCommandPlugin` sends `sethu.studio.runcommand.output` to peers that did not advertise incoming capability (official 26.08.2 logs discarding unsupported packet) | Open — awaiting approval to fix |

**Release gate:** an open HIGH bug (`6BN2MC0N`) remains; per acceptance it must
be fixed (or explicitly accepted) before Task 21 release. The two skips are
headless official-daemon limitations, not app failures.

## Residual manual testing notes

* Android emulator with official Sethu Android was not used; Telephony,
  SMS, Contacts and SFTP live interop remain to be exercised on a device/emulator.
* True Wi-Fi/network change and sleep/wake were covered by unit tests and a live
  process-restart pinned reconnect, not by physically changing networks.
* Clipboard/share-text Swift→official host-pasteboard assertions are limited by
  the official daemon's offscreen Qt platform plugin; Swift's send paths ran
  without error and unit tests cover both directions.
* Remote pointer/presenter/digitizer live injection was not performed against
  the user's desktop session to avoid moving the pointer/typing; mock injector
  tests plus a live remote-keyboard packet pass cover the protocol path.


## Task 21 fresh-install verification

Performed from the packaged `dist/Sethu-1.0.0-unsigned.dmg`
(checksum verified with `shasum -a 256 -c SHA256SUMS.txt`, mounted, copied to
`/Applications/Sethu.app`, ad-hoc signature verified with
`codesign --verify --deep --strict`; `spctl` rejected as expected for an
unsigned/not-notarized build).

- Backed up and removed existing app support/preferences, launched the app from
  `/Applications`: it created fresh `identity.json`, `preferences.json`, and
  0600 certificate/private-key fallback files; 1.0.0 Info.plist bundle version,
  icon and permission usage strings verified inside the DMG.
- Onboarding view rendered Local Network running (TCP listener 1717), Accessibility
  required with Open Settings/Re-check, Notification permission status/request
  button, computer LAN IP and device ID. Clicking **Request Permission** produced
  the macOS notification permission prompt (`com.apple.notificationcenter.askpermissions`
  for `com.maker224.sethu`).
- Against the official Sethu 26.08.2 desktop daemon, the installed app
  discovered the daemon, connected, showed the pairing sheet with code `63AD C09C`
  matching the official `verificationKey`, accepted with Return, and reached
  Paired state; official `isPaired` became true and `paired-devices.json` was
  written. Paired device detail showed Battery 98%, quick actions, plugin toggles
  and panels.
- Encountered the TCP listener IPv4/IPv6 coexistence race (`FBBB1FV6`, logged
  MEDIUM); second launch picked 1717 and pairing completed. App support and
  preferences were restored after the test.
- Screenshots captured: pairing sheet, paired device detail, onboarding, and
  notification permission prompt.


## Post-Task-21 bug-fix verification and break-testing round

### Fixed bugs (verified)

| Bug | Fix | Verification |
|---|---|---|
| HIGH `6BN2MC0N` UDP broadcast omitted deviceName | `BroadcastIdentity` carries sanitized deviceName/deviceType; `identityBroadcast` includes them + empty capability arrays; DiscoveryService sends/parses name/type | 122/122 tests; live Phase 0 PASS: official 26.08.2 daemon discovers Swift broadcast (autoConnect disabled) and initiates incoming TCP/TLS connection |
| MEDIUM `ADED0PNG` post-pairing state not resent | `PacketPlugin.devicePaired` hook invoked by DeviceManager on pairing; Battery force-refreshes; Clipboard/Connectivity/MPRIS/RunCommand/Notification/Lock/Mousepad/SystemVolume/Contacts/SMS/SFTP resend initial state | 124/124 tests; live Phase 1 PASS: official battery DBus charge updates automatically (e.g. 94) after fresh pairing with no manual refresh |
| LOW `64N75288` runcommand.output sent without capability | RunCommandPlugin tracks per-device incoming capabilities; only sends `runcommand.output` packets when advertised; local events always publish | 125/125 tests incl. no-capability output test; live script asserts official daemon log has no `discarding unsupported packet "sethu.studio.runcommand.output"` |
| MEDIUM `FBBB1FV6` TCP listener IPv4/IPv6 1716 coexistence | Removed `SO_REUSEADDR` from TCPListener; regression test binds dual-stack IPv6 wildcard listener then asserts fallback to next port | 126/126 tests; live script passes end-to-end; script also refuses to run while another app instance is active |

Live suite after all four fixes: `./Sethu peer integration` exit 0 —
Phase 0 discovery 1/1; Phase 1 pairing + auto battery 5/5; Phase 2 pinned
reconnect/plugin matrix 27 passed / 0 failed / 2 skipped; no unsupported
run-command output warnings.

### Break-testing results (new bugs logged)

- Added `Tests/SethuTests/BreakTests.swift`: malformed packet/framer
  fuzz cases, hostile identity bodies, filename traversal/control-char/length
  cases, manual endpoint fuzz, malformed bodies routed through all plugin
  handlers (plugins remain functional after), extreme plugin model values,
  malformed DER certificate cases. **134/134 tests pass.**
- Live corrupt-data recovery test: corrupted `identity.json`,
  `preferences.json`, `paired-devices.json`, `plugin-settings.json`,
  `run-commands.json`, `contacts.json` and secret cert/key files with invalid
  contents; launched app — it backed up damaged files as `*.corrupt-*`,
  regenerated identity/certificate/preferences, listened on 1716 and rendered
  the 1080×720 window; app support restored afterward.
- Live malformed network probe: sent hostile UDP datagrams (empty, invalid JSON,
  invalid identity fields, 5000-deep nested arrays, 64KB random) and TCP probes
  (empty, garbage, 100KB line, random bytes, 50 short connections) to the running
  app — process stayed alive, listener remained, window stayed rendered, logs
  showed only expected discovery ignores.
- Port exhaustion test: occupied all TCP ports 1716–1764; app logged
  `TCP listener failed: bindFailed(... code: 48)` but stayed alive and rendered
  the window gracefully (no listener).
- Reproduced new crash/hang issues (logged in Flowlist Bugs, not fixed pending
  approval):
  - HIGH `TD8ABE5W` — `JSONValue.intValue` traps on large integers (Int64.max /
    2^63) from hostile packet JSON; standalone repo-source probe exits SIGTRAP.
  - HIGH `3ZHT9YBA` — `PairRequest.isFresh` overflows `timestamp - now` on
    `Int64.min` pair request, crashable from an unpaired LAN peer.
  - HIGH `APJ5HCT8` — SMS attachment receive has no size limit and
    `TransportLink.receivePayloadSync` reserves peer-supplied `payloadSize`
    (`reserveCapacity(Int.max)` crashes; verified standalone).
  - HIGH `J7GE5PMW` — `SystemCommandExecutor` intermittently hangs in
    `Process.waitUntilExit()`; reproduced with a 20 sequential + 8 concurrent
    stress test (>15 min hang; sample stack waitUntilExit); same cause as
    earlier intermittent live run-command timeouts.


## Bug-fix round 2 (four new HIGH fixes) and final live verification

| Bug | Fix | Verification |
|---|---|---|
| HIGH `TD8ABE5W` JSONValue Int64.max trap | finite + exclusive 2^63 upper bound in `intValue` and `encode`; hostile id/payloadSize/protocolVersion reject cleanly | 135/135 tests; BreakTests large-integer cases; live UDP probe with Int64.max id/protocolVersion stayed alive and listening |
| HIGH `3ZHT9YBA` PairRequest timestamp overflow | `subtractingReportingOverflow`/`addingReportingOverflow` range check in `isFresh` | 136/136 tests; Int64.min/max/nil/boundary/extreme-now cases; wire parse of Int64.min safe |
| HIGH `APJ5HCT8` SMS attachment OOM | `SMSPlugin.maxAttachmentSize` (100 MB default) rejects missing/oversized metadata before receivePayload; `TransportLink.initialReserveCapacity` caps reservation at 16 MB | 137/137 tests; oversized/missing attachment rejection with zero receivePayload calls, no files, pluginError; reserve cap assertions |
| HIGH `J7GE5PMW` SystemCommandExecutor hang | replaced blocking `Process.waitUntilExit()` with `Process.terminationHandler` + continuation waiter; pipes still drained concurrently | 138/138 tests; 25 sequential + 10 concurrent + 120-line streamed stress passes in ~0.06 s (previously hung >15 min); first live run PASS |

Live verification after all eight fixes:
- Run 1: `./Sethu peer integration` exit 0 — Phase 0 1/1; Phase 1 5/5
  (battery auto-resend); Phase 2 27 passed / 0 failed / 2 skipped; no
  unsupported run-command output warnings.
- Run 2: Phase 0 PASS, Phase 1 PASS, then Phase 2 crashed the Swift harness with
  SIGABRT during reconnect/plugin initial-state traffic. Crash report
  `kdc-live-harness-2026-12-22-001525.ips` shows:
  `TLSChannel.readRaw` -> `SSLRead` -> `SSLRecordServiceWriteQueueInternal` ->
  malloc abort "pointer being freed was not allocated".
- New HIGH bug logged: `4T21WAJ2` (TLSChannel concurrent SSLRead/SSLWrite corrupts
  SecureTransport; intermittent SIGABRT under concurrent send/receive). Not
  fixed pending approval; DMG rebuild held until resolved.


## Final HIGH fix (`4T21WAJ2`) and stable live verification

- **Fix:** `TLSChannel` now serializes all SecureTransport calls (`SSLHandshake`,
  `SSLRead`, `SSLWrite`, `SSLClose`) with a single `ioLock`; removed separate
  `writeLock`. After handshake the socket is non-blocking (`TransportSocket.setNonBlocking`),
  and `readRaw`/`writeRaw` wait with `poll()` outside `ioLock` (100 ms slices,
  respecting receive timeout and close wakeup). `readRaw` retry is iterative;
  `close()` marks closed, shuts down the socket to wake poll, then SSLClose +
  socket.close under `ioLock`. `TransportSocket` gained `receiveTimeoutSeconds`,
  `shutdown()`, `setNonBlocking()`.
- **Regression/stress test:** `BreakTests.testTLSChannelConcurrentReadWriteStress`
  — 3 rounds of a real TLS link pair with 3 writers × 80 pings in each direction
  concurrently with both read loops receiving all 240 packets (concurrent
  readers/writers and multiple writers per channel). PASS (~1.17 s).
- **Unit suite:** **139/139 tests pass**.
- **Live suite:** `./Sethu peer integration` run **3 consecutive times**,
  all exit 0 — Phase 0 1/1, Phase 1 5/5 (automatic post-pairing battery), Phase 2
  27 passed / 0 failed / 2 skipped, no unsupported run-command output warnings,
  no SIGABRT/crash.
- **Rebuilt DMG:** `./scripts/package-release.sh 1.0.0` succeeded —
  `dist/Sethu-1.0.0-unsigned.dmg` (2.2 MB) + `SHA256SUMS.txt`;
  SHA-256 `3643eb4cdfb766f4e1de1118a3b6a4a7dc6a55fcc04bac1a0bf343d9443de87e`;
  `shasum -a 256 -c` OK; mounted DMG contents verified (Applications symlink,
  app, `READ ME - UNSIGNED BUILD.txt`, Info version 1.0.0 build 1, AppIcon.icns
  71 KB, codesign --verify --deep --strict valid, spctl rejected as expected
  unsigned).
- **Fresh launch smoke from rebuilt DMG:** copied to `/Applications`, launched
  with fresh app support/preferences; listener ready on port 1716, window
  1080×720, fresh identity/preferences/0600 cert+key files created, idle RSS
  ~123 MB / ~0.1% CPU; previous app data restored afterward.


## Android companion app testing (2026-12-22)

Environment: macOS 27.3 (Apple silicon), JDK 17/21, Android SDK platforms 35–37,
Android Emulator AVD `Medium_Phone` (Android 17 / API 36, arm64-v8a), official
**Sethu 26.08.2** macOS desktop daemon (isolated headless DBus), Sethu
Android `1.0.0` (versionCode 1), package `com.maker224.sethu`.

### Commands executed

| Check | Command | Result |
|---|---|---|
| Android JVM unit tests | `./scripts/build-android.sh 1.0.0` (`:app:testReleaseUnitTest`) | **PASS** — 8/8 tests in `ProtocolUnitTest` |
| Android release APK | `./scripts/build-android.sh 1.0.0` | **PASS** — `dist/Sethu-1.0.0-android.apk`, 111,780 bytes, SHA-256 `02c9d62e93a061777c34d5a4d49904dd6d9550a20a5df0bc9695e08cd6eaaac9` |
| APK metadata/signature | `aapt2 dump badging`, `apksigner verify --verbose --print-certs` | **PASS** — package `com.maker224.sethu`, versionName 1.0.0, minSdk 26, targetSdk 35, label Sethu; APK Signature Scheme v2 verified with Android debug key (v1/v3 false) |
| Android live integration (fresh release APK install) | `./Sethu Android peer integration` | **PASS** — 25 passed / 0 failed (`ANDROID_LIVE_SUMMARY passed=25 failed=0`) |
| Swift transport inbound to Android | `Sethu Android peer harness/main.swift` compiled from KDC sources, run against `adb forward tcp:3716 tcp:1716` | **PASS** — Swift `DeviceManager` / `TransportLinkFactory.connect` completed TCP pre-TLS identity, TLS mutual auth with Android as TLS client presenting its certificate, post-TLS identity exchange, and reported `deviceConnected` unpaired |
| Test Sethu peer inbound | custom Python TLS peer against Android listener (via adb forward) | **PASS** — accepted incoming connection, pairing verification code matched Python-computed SHA-256 SPKI+timestamp code, incoming pair request Accept/Reject UI, pinned pairing, plugins (details below) |

Android live test coverage (`Sethu Android peer integration`, official 26.08.2
daemon, fresh install of release APK):

1. App launch/engine initialization, device ID read from UI.
2. Manual host (`10.0.2.2:2716` UDP relay in emulator NAT) and discovery.
3. Outbound TCP + TLS connection with official identity exchange.
4. Android-initiated pairing request; 8-character code read from Android UI
   matched official DBus `org.sethu.service.device.verificationKey`.
5. Daemon `acceptPairing()`, Android `Connected • Paired`, official `isPaired`
   true, certificate pinned.
6. Battery: Mac battery shown on Android; Android battery (`100`, charging)
   received by official daemon `/battery` plugin.
7. Ping Mac → Android with custom message shown in Android activity; Ping
   Android → Mac sent (`Ping sent to …`).
8. Notifications: Android **Send test notification** visible in official
   `activeNotifications`; a notification posted via `cmd notification post` was
   forwarded by `SethuNotificationListener` and increased daemon active count.
9. Find My Phone: daemon `/findmyphone.ring` → Android UI `FIND MY PHONE
   RINGING` + `Stop ringing` button; tap stops ringing and state clears.
10. App restart (force-stop + relaunch): automatic pinned-certificate reconnect
    without re-pairing (`Connected • Paired`).
11. Remote unpair from daemon: Android clears pairing (`Not paired`), official
    `isPaired` false.

Additional peer checks (manual test peer, non-automated in the shell script):

- Inbound connection from test Sethu peer: Android accepted TCP, acted as
  TLS client, exchanged identities, showed incoming pair request with matching
  code, accepted pairing on Android (sent `pair: true`, pinned peer cert).
- Mac → Android plugin traffic: battery 42% reflected in Android UI, clipboard
  text applied to Android clipboard and shown in UI/log, ping with message
  displayed, notification displayed by Android `NotificationManager` (title,
  text, subtext), `isCancel` cleared the displayed notification; Find My Phone
  request toggled ringing and `Stop ringing` stopped it.
- Android → Mac from test peer: automatic battery after pairing (`100`,
  charging), custom ping message, forced clipboard send, test notification
  packet fields, unpair (`pair: false` + EOF).
- Android notification listener: posted status-bar notification forwarded to
  test peer; swiping it away produced `sethu.feed.notification` with
  `isCancel: true`.
- Foreground service: `SethuForegroundService` started with type
  `connectedDevice`, ongoing notification ID 3001, no crash on Android 17
  emulator; `dumpsys activity services` confirmed `isForeground=true`.

### Android flow/plugin matrix

| Flow | Unit | Live peer | Status / Notes |
|---|---|---|---|
| Packet codec/type validation | PASS | PASS | ProtocolUnitTest 8 tests; round-trip, payload metadata, rejects invalid types |
| Identity sanitize/validate/protocol v8 fields | PASS | PASS | Test peer/official daemon identity fields accepted |
| RSA-2048 key/cert generation, `CN=deviceId`, pairing verification code | PASS | PASS | Code matched official daemon and independent Python computation |
| TCP + TLS roles (Android initiator = TLS server, Android acceptor = TLS client) | — | PASS | Official daemon + Python peer (outbound), Swift KDC harness + Python peer (inbound) |
| Pairing request/incoming prompt/accept/verification code/pin/timeout | — | PASS | Incoming accept and Android-initiated pair both verified; reject/timeout code paths implemented |
| Pinned certificate reconnect | — | PASS | Automatic reconnect after app force-stop/restart against official daemon; mismatched pin path rejects |
| Battery both ways | — | PASS | Android→official 100 charging; official→Android 68%; test peer→Android 42% |
| Ping both ways/custom message | — | PASS | Official↔Android and test peer↔Android |
| Clipboard `clipboard` / `clipboard.connect` | — | PASS | Mac→Android applied via test peer; Android force-send delivered; automatic poll sends on local clipboard change while focused |
| Notifications Android→Mac (test + listener + cancel) | — | PASS | Official activeNotifications + test peer packet/cancel verification |
| Notifications Mac→Android (display/cancel) | — | PASS | Displayed by NotificationManager from test peer; cancel removed; Reply/Open actions constructed when supplied |
| Notification reply/action delivery back to Android app | — | SKIP | Broadcast receiver/PendingIntent paths implemented; not exercised end-to-end with an app exposing RemoteInput/actions |
| Find My Phone ring/stop (Android) | — | PASS | Ring state + alarm notification + Stop button; second request toggles stop; 30 s auto-stop |
| Foreground service/background keepalive | — | PASS | Service running `isForeground=true`; OEM battery-optimization behavior not tested |
| Unsupported plugins (share/SMS/contacts/MPRIS/runcommand/remote input/SFTP) | — | — | Not advertised on Android; no packets accepted/routed; documented limitation |
| Permissions/onboarding | — | PASS | POST_NOTIFICATIONS requested/granted; Notification access button/status; foreground service starts from Activity |
| Device rename/manual host persistence | — | PASS | Manual host persisted across restart; name field/save implemented (unit sanitization verified) |

### Android known limitations / residual notes

- APK is debug-signed for sideloading (no Play Store distribution or private
  release keystore). Device identity private key/certificate are stored in
  app-private SharedPreferences with `android:allowBackup="false"`; they are not
  hardware-backed Keystore keys (kept compatible with raw RSA TLS key material).
- Android 10+ restricts background clipboard reads; sync works while Sethu is
  focused and via the explicit **Send clipboard** action.
- Notification reply/action dispatch to third-party apps depends on their
  published `RemoteInput`/actions and was not exercised end-to-end; display and
  cancel paths were verified.
- The app uses a foreground service for background connectivity; aggressive OEM
  battery management may require exempting Sethu from battery optimization.
- Emulator NAT discovery was bridged with a test UDP relay (`10.0.2.2:2716`);
  on real Wi-Fi both apps use standard UDP 1716 broadcast + TCP 1716–1764.


## In-app update checker testing (2026-12-22)

Settings → Updates checks `https://api.github.com/repos/maker224/sethu/releases/latest`
and compares the latest GitHub release tag numerically with the app's
`CFBundleShortVersionString` (fallback `1.0.0`), then the published build
(`CFBundleVersion` on macOS, `versionCode` on Android) and a build fingerprint
embedded at release time. Refreshed downloadables are therefore offered as an
update even when the marketing version did not change; release scripts publish
the fingerprint in a hidden `sethu-release` marker in the release notes.
`Download Update` opens a
`.dmg` asset (preferring a signed DMG over `-unsigned`), falling back to the
GitHub release page; `Release Notes` opens the release page.

| Check | Command / fixture | Result |
|---|---|---|
| Full macOS unit suite | `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` | **PASS** — 149/149 tests, 10 new `UpdateCheckerTests` |
| Version parsing/ordering | `AppVersion` tests (`v` prefix, suffix/build stripping, padding, 1.9.9 < 1.10.0, invalid versions) | **PASS** |
| GitHub release JSON + asset selection | parser tests: signed DMG preferred, unsigned fallback, no-asset release URL fallback, draft/prerelease withholds download, invalid payloads rejected | **PASS** |
| HTTP/network error mapping | `URLProtocol` stub: 404 no release, 403/429 rate-limited, 500 status, offline URL error, custom Accept/User-Agent headers | **PASS** |
| AppModel states | up-to-date, update-available, comparison (`1.10.0 > 1.0.0`), failure state/status flag | **PASS** |
| Live GitHub API shape | `curl -H 'Accept: application/vnd.github+json' https://api.github.com/repos/maker224/sethu/releases/latest` | **PASS** — `v1.0.0`, release page URL + `Sethu-1.0.0-unsigned.dmg` download asset present; current app 1.0.0 reports up to date |
| Release app build/install | Release `xcodebuild` + `codesign --verify --deep --strict` + launch smoke, copied to `/Applications/Sethu.app` | **PASS** — BUILD SUCCEEDED, signature valid, launched |


## Release refresh verification (2026-12-22)

Rebuilt and uploaded the `v1.0.0` downloadable artifacts after the onboarding UI
tweak, Sethu branding cleanup and Settings in-app update checker:

| Check | Command | Result |
|---|---|---|
| macOS unit suite | `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` | **PASS** — 149/149 tests |
| macOS DMG package | `./scripts/package-release.sh 1.0.0` | **PASS** — `dist/Sethu-1.0.0-unsigned.dmg`, 2,353,292 bytes, SHA-256 `efa8c46a1aed1f4b2bb8deda2eea4d91a345e25a3f8250c149a8806ee7e5ba0a` |
| DMG verification | `shasum -a 256 -c SHA256SUMS.txt`; mount read-only; `codesign --verify --deep --strict`; version/icon/readme inspect; launch smoke | **PASS** — checksum OK; Applications symlink + app + unsigned readme; version 1.0.0 build 1; AppIcon.icns 71 KB; valid signature; launched from mounted DMG |
| Android unit tests + APK | `./scripts/build-android.sh 1.0.0` | **PASS** — 8/8 `ProtocolUnitTest`; `dist/Sethu-1.0.0-android.apk`, 111,780 bytes, SHA-256 `f2374887fb6f98fad9eec39df441a0dc24907efd22005e5539b0e860c51087ef` |
| APK signature | `apksigner verify --verbose --print-certs` | **PASS** — APK Signature Scheme v2 verified, Android Debug signer |
| Combined checksums | `shasum -a 256 -c SHA256SUMS.txt` in `dist/` | **PASS** — DMG + APK both OK |
| GitHub release assets | `gh release upload v1.0.0 ... --clobber`, `gh release edit v1.0.0 --notes-file docs/release-notes.md`, download + `shasum -a 256 -c` | **PASS** — DMG, APK and combined `SHA256SUMS.txt` updated; downloaded assets verified against release digest/checksums |

Historical Android live test results above were recorded on the pre-branding APK
(`02c9d62e...`); protocol code is unchanged, while the refreshed branding APK
passed unit tests, release build and signature verification.


## Call sync testing (2026-12-22)

Android telephony plugin + Mac call alert verification:

| Check | Command / method | Result |
|---|---|---|
| Android unit tests | `DIST_DIR=<temp> ./scripts/build-android.sh 1.0.0` | **PASS** — 13/13 JVM tests (`ProtocolUnitTest` 8 + `CallStateTrackerTest` 5) |
| macOS unit tests | `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` | **PASS** — 149/149 tests |
| Release app build/install | Release `xcodebuild` + `codesign --verify --deep --strict` + launch smoke, copied to `/Applications/Sethu.app` | **PASS** — BUILD SUCCEEDED, signature valid, launched |
| Official daemon regression | `APK=<call-sync-apk> ./Sethu Android peer integration` | **PASS** — 25 passed / 0 failed (fresh install; discovery, pairing, battery, ping, notifications, Find My Phone, pinned reconnect, unpair) |
| Emulator call sequence via TLS test peer | `adb emu gsm call 5552222` → `adb emu gsm cancel 5552222`; `adb emu gsm call 5559876` → `gsm accept 5559876` → `gsm cancel 5559876` | **PASS** — peer received `sethu.people.telephony` `ringing`, then `ringing` `isCancel:true` + `missedCall` with `phoneNumber:"5552222"`; answered call produced `ringing isCancel` + `talking`; hangup produced `talking isCancel` |
| Ringer mute + restore | peer sends `sethu.people.telephony.request_mute {}` on first ringing; inspect UI log + `dumpsys audio` | **PASS** — UI `Call ringer muted`; `STREAM_RING Muted: true`; after answer/hangup `Muted: false`, volume restored (5/7) |
| Call sync permission UI | fresh install + `pm grant READ_PHONE_STATE/READ_CALL_LOG` (button requests both via runtime dialog) | **PASS** — `Call sync enabled ✓ (tap to manage)` shown; core logs `Call sync enabled`; permission functions also handle Call log denied (call events still fire, caller numbers omitted) |
| Mac in-app call state | DeviceManager clears `lastTelephonyEvent` on `isCancel`; DeviceDetailView header renders ringing/missed/talking; existing TelephonyPlugin tests cover notifications + `muteRinger` packet | **PASS** — builds + 149 tests pass |

Notes: Emulator API 37 `TelephonyCallback.CallStateListener` does not expose the
incoming number during ringing (`ringing` event has no `phoneNumber`; Mac shows
"Incoming call"). Missed-call numbers are resolved from `CallLog.Calls` with a
ring-start time window when Call log permission is granted (verified
`missedCall phoneNumber:"5552222"`). Emulator `gsm cancel/accept` require the
phone number argument (`gsm cancel <number>`). Call sync is for cellular calls;
VoIP app calls continue via notification sync.


## Release refresh verification 2 (2026-12-22, call sync)

Rebuilt and uploaded the `v1.0.0` downloadable artifacts after adding incoming/
missed call sync:

| Check | Command | Result |
|---|---|---|
| macOS unit suite | `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` | **PASS** — 149/149 tests |
| macOS DMG package | `./scripts/package-release.sh 1.0.0` | **PASS** — `dist/Sethu-1.0.0-unsigned.dmg`, 2,355,095 bytes, SHA-256 `9c0c5d7b1f785322953591ee074e1a1ee3b4ce1e77da882c1ba46cb0f7ce3e3e` |
| DMG verification | `shasum -a 256 -c SHA256SUMS.txt`; mount read-only; `codesign --verify --deep --strict`; version/icon/readme inspect; launch smoke | **PASS** — checksum OK; Applications symlink + app + unsigned readme; version 1.0.0 build 1; AppIcon.icns 71 KB; valid signature; launched from mounted DMG |
| Android unit tests + APK | `./scripts/build-android.sh 1.0.0` | **PASS** — 13/13 tests (8 `ProtocolUnitTest` + 5 `CallStateTrackerTest`); `dist/Sethu-1.0.0-android.apk`, 116,432 bytes, SHA-256 `2ab0eb5af55bed904ed50f3f66139f654de01f4904273608af25d842588d5a6d` (exact APK used for call-sync emulator/TLS-peer verification and 25/25 live regression) |
| APK signature/badging | `apksigner verify --verbose --print-certs`; `aapt2 dump badging` | **PASS** — APK Signature Scheme v2 verified (Android Debug); package `com.maker224.sethu`, versionName 1.0.0, minSdk 26, targetSdk 35 |
| Combined checksums | `shasum -a 256 -c SHA256SUMS.txt` in `dist/` | **PASS** — DMG + APK both OK |
| GitHub release assets | `gh release upload v1.0.0 ... --clobber`, `gh release edit v1.0.0 --notes-file docs/release-notes.md`, download + `shasum -a 256 -c` | **PASS** — DMG, APK and combined `SHA256SUMS.txt` updated; downloaded assets verified |


## UX, caller-ID, lock and plugin audit pass (2026-12-22)

Root causes/fixes verified:

| Item | Root cause | Fix / verification |
|---|---|---|
| First-install onboarding | Onboarding was only a sidebar page, never shown automatically | First-launch sheet gated by `sethu.onboardingCompleted`, Continue button, persists dismissal; 149/149 macOS tests, Release build/launch |
| Accessibility/notification status stale | No refresh loop or activation observer (Re-check had been removed) | 1 s `.task` refresh + `NSApplication.didBecomeActiveNotification`; granted Accessibility updates immediately |
| Device row green on blue selection | DeviceRow forced green icon/lock/status even on blue selected row | Selected row uses white icon/lock/status (blue selection kept); unselected rows retain accent/blue + green |
| Plugin toggle layout / unsupported toggles | 3-column adaptive grid with inline labels misaligned; unsupported switches still editable | Sequential vertical rows, right-aligned `.labelsHidden()` switches, unsupported disabled with orange reason |
| Duplicate test notification | Button in both Quick Actions and Notifications panel | Removed Notifications panel button; kept Quick Actions with capability gating |
| Lock Device / Mute Ringer | Android lacked lock plugin; Quick Actions always enabled and swallowed errors | Android Device Admin force-lock receiver + lock.request/lock caps + Enable lock device button (lockNow verified on API 37); mute uses telephony plugin + explicit success/error feedback; Quick Actions disabled when unsupported |
| Caller identity | API 31+ TelephonyCallback only reports state, no incoming number | Prefer legacy PhoneStateListener (with modern fallback); emulator event `ringing phoneNumber:"5551234"` verified; PhoneLookup contactName when READ_CONTACTS; missed-call CallLog number + contactName |
| Plugin sections dead on Sethu Android | Sethu Android only implements a subset of Sethu plugins; Mac panels rendered active controls regardless of peer capabilities | Mac now hides dead controls behind clear capability/permission notices, disables unsupported toggles, logs identity capabilities/incoming/outgoing packets, and reports disconnected/disabled/unsupported errors. Remaining plugins (MPRIS, System Volume, SMS, Contacts, Run Commands, SFTP, Remote Input, etc.) require official Sethu Android or a future Sethu Android plugin-parity implementation |

Android emulator checks: incoming `5551234` number delivered; `gsm call`/cancel
ring/missed handled; Device Admin `dpm set-active-admin` + peer
`sethu.sentinel.lock.request {"setLocked":true}` locked emulator screen; stale
`android-live-test.sh` regression 25/25 on the new APK; Android 13/13 unit tests.


## Android plugin parity + final release refresh (2026-12-22)

Implemented Android handlers for System Volume, Contacts, SMS, MPRIS, Run
Commands (Ring/Vibrate), Remote Input touchpad/keyboard, and Share text/URLs;
caller ID via legacy PhoneStateListener + PhoneLookup; Device Admin lock
handling. Build/test verification:

- `DIST_DIR=temp ./scripts/build-android.sh 1.0.0`: **17/17** JVM tests
  (`ProtocolUnitTest` 8 + `CallStateTrackerTest` 5 + `PluginParityTest` 4);
  release APK built.
- `APK=<parity apk> ./Sethu Android peer integration`: **25/25** checks passed.
- Emulator incoming call delivered `phoneNumber:"5551234"`; prior call-sync
  missed/answered/mute tests remain valid; Device Admin `lockNow` locked screen.
- macOS suite: **149/149**, Release build/codesign/mount/launch PASS.
- Final uploaded v1.0.0 assets: `Sethu-1.0.0-unsigned.dmg` (2,416,722 bytes,
  SHA-256 `2b7d4306d2bccb0232b176539fa8b91c367f11fbb8e9f599791396a87794bb71`);
  `Sethu-1.0.0-android.apk` (135,008 bytes, SHA-256
  `a21e563f6c7d234b02e32967127971e7d0d6620c31aa428aee7316d6bc806902`);
  both verified with `shasum -a 256 -c SHA256SUMS.txt`; APK v2 signature
  verified; downloaded release assets checksum OK.
- Remaining parity gaps: file payload share, SMS attachments, SFTP server,
  full digitizer/presenter parity; MPRIS active sessions require notification
  access; Remote Input requires macOS Accessibility.


## Android parity phase 2 + release refresh (2026-12-22)

Implemented Android TLS payload side-channel file share (receive as TLS client,
send as TLS server with pinned cert validation, sanitized/collision-safe saves,
2 GiB guard), SMS/MMS attachment download + payload send, MMS metadata, Presenter
pointer pad/stop, Digitizer session/stylus pad, and explicit SFTP not-available
error response (no bundled SFTP server).

- Android tests: **26/26** (`ProtocolUnitTest` 8, `CallStateTrackerTest` 5,
  `PluginParityTest` 4, `PayloadParityTest` 7, `PayloadChannelTest` 2 including
  real TLS payload streaming/truncation rejection).
- Android release build/signature verified; final v1.0.0 APK:
  `Sethu-1.0.0-android.apk`, SHA-256
  `b07a1de52c389a2b7f03078201c30051e085b90e5e1b230b5a94efb3f11ed1e4`.
- Mac DMG unchanged (`2b7d4306...`, 2,416,722 bytes; 149/149 tests).
- Remaining gap: true SFTP server (requires external SFTP library); MPRIS
  shuffle/loop and album art not supported.


## Android parity phase 3 + release refresh (2026-12-22)

- Real SFTP server via Apache MINA SSHD 2.21.0 (`sshd-core`, `sshd-sftp`,
  `slf4j-nop`): ephemeral port, password-only random credentials, SFTP subsystem
  only, filesystem rooted to app Downloads, persistent app-private RSA host key,
  30-minute session timeout/cleanup; `sethu.vault.sftp` response matches Swift
  `SFTPConnectionInfo`.
- MPRIS protocol parser (`MprisProtocol`) with Swift field casing/case
  fallbacks, shuffle/loop normalization/custom actions, albumArtUrl metadata.
- Tests: Android **35/35** (`ProtocolUnitTest` 8, `CallStateTrackerTest` 5,
  `PluginParityTest` 4, `PayloadParityTest` 7, `PayloadChannelTest` 2,
  `SftpSupportTest` 4, `SftpServerIntegrationTest` 1, `MprisProtocolTest` 4);
  Android runtime emulator smoke of real SFTP server passed; release APK built
  and v2 signature verified. Final v1.0.0 APK: 922,399 bytes, SHA-256
  `879ca4fd371ebab628b3fa46e7e59cc0a4ccd3d1f38699af803da34d5b6b2553`;
  DMG unchanged `2b7d4306...`; uploaded and downloaded checksum verified.
- Remaining: album-art payload unsupported; shuffle/loop control depends on
  media-app custom actions/extras; SFTP root is app-scoped Downloads.


## Android connectivity report + release refresh (2026-12-22)

- Added ConnectivityReportSupport + TelephonyManager signal report packets
  (`connectivity_report`, `connectivity_report.request`) on paired connect,
  request and 60 s refresh; 2 unit tests -> Android **37/37** tests.
- Rebuilt release APK and verified v2 signature; uploaded to v1.0.0 with DMG
  `2b7d4306...`; downloaded checksum verification OK. Mac device header now
  receives cellular networkType/signalStrength/name/slot from Sethu Android.
- Remaining: MPRIS album-art payload unsupported; shuffle/loop depend on media
  app extras/custom actions; SFTP root app-scoped Downloads.

- Final APK live regression after connectivity report: `APK=dist/Sethu-1.0.0-android.apk ./Sethu Android peer integration` -> **25 passed / 0 failed** (UI helper updated to sweep tall device pages to activity log/top).


## Phase 4: Android update checker, full-storage SFTP, MPRIS album art, release workflow (2026-12-22)

- Android `UpdateChecker` + UI: numeric version compare/JSON parse tests 4;
  browser APK/release links.
- Android SFTP `selectRootDirectory` full-storage option (MANAGE_EXTERNAL_STORAGE
  + legacy maxSdkVersion 29 perms, Settings flow, status button); SftpSupportTest
  +2.
- MPRIS album-art payload: Android sends PNG/JPEG payload (2 MiB cap) with state
  packet; Mac MPRISPlugin receives via receivePayload (5 MiB cap), preserves art
  across partial state updates, and MediaPanel renders 72x72 image. Swift
  MPRISAlbumArtTests 4; Android MprisAlbumArtSupportTest 4.
- Tests: macOS **153/153**; Android **47/47**; Android release build/v2 signature;
  APK includes MANAGE_EXTERNAL_STORAGE + legacy storage permissions.
- Release workflow dispatching on main verified Android job success; macOS job
  was queued at verification time; local `./scripts/package-release.sh 1.0.0`
  passed build, codesign, DMG mount and launch. Developer ID signing/notarization
  still requires repository secrets (not present); release scripts already handle
  optional SIGN_IDENTITY/NOTARY_PROFILE.
- Final v1.0.0 assets: DMG 2,399,994 bytes SHA-256
  `c3c35a42ef06005d2287b5b406351e75a6f6004056659ad57b4cc3cd3e34edaa`;
  APK 932,323 bytes SHA-256
  `a2ecf4b4960689934798efc7a73ea81f6bb6fd2e31a61041fa12943162bc713c`.


## Appearance settings + release refresh (2026-12-22)

- Settings → Appearance now has Theme (System/Light/Dark) and Accent color
  (Blue/Purple/Pink/Orange/Green/Graphite) pickers with live preview text;
  `AppPreferences` schema v2 migrates missing accent color to blue; AppModel applies
  `NSApp.appearance` immediately and root view `.tint` updates the whole app.
- macOS tests 153/153 (PersistenceTests updated for accent color/migration).
- Refreshed v1.0.0 DMG: `Sethu-1.0.0-unsigned.dmg`, 2,416,224 bytes, SHA-256
  `443e505c54f5007a4727a0d104ef71448739348ee25b4defdde54357f3468983`;
  APK unchanged `a2ecf4b4...`; downloaded checksum verification OK.


## Theme gallery + Glass design (2026-12-22)

- AppearanceMode extended to 8 themes (System/Light/Dark/Glass/Midnight/Ocean/
  Sunset/Forest) with themed backdrops, `ThemedGroupBoxStyle`, glass
  `.ultraThinMaterial` panels + blurred gradient light blobs, and 8 accent colors.
- Settings → Appearance uses selectable theme preview cards + accent swatches;
  changes apply immediately via NSApp appearance + SwiftUI environment/tint.
- macOS tests 153/153 (PersistenceTests cover glass/teal persistence and
  8 themes/accents); Release app rebuilt, codesign verified, installed and
  launched at `/Applications/Sethu.app` (version 1.0.0 local build). Release
  assets not refreshed for this theme pass.


## Theme fixes (2026-12-22)

- System theme now clears NSApp + each existing window appearance (nil) so it
  follows macOS again after selecting Dark/Glass/custom themes; removed stale
  SwiftUI preferredColorScheme override.
- Glass theme computes effective accent white when the default blue accent is
  selected, so controls/checkmarks/borders are readable on the frosted backdrop;
  local Release app rebuilt/installed/launched; macOS 153/153 tests.


## Versioned v1.1.0 release (2026-12-22)

- Bumped macOS `MARKETING_VERSION` 1.1.0 / `CURRENT_PROJECT_VERSION` 2 and Android
  `versionName` 1.1.0 / `versionCode` 2 so in-app update checks detect new builds.
- macOS tests 153/153; Android tests 47/47; new artifacts:
  `Sethu-1.1.0-unsigned.dmg` (2,465,029 bytes, SHA-256
  `67a00b86ec7d7bc96087fb9c45cb0a16124070ccb97b4a208de5171c6ee2bba5`) and
  `Sethu-1.1.0-android.apk` (932,323 bytes, SHA-256
  `06808b486acaa241dd9664efe7c9648cb9b51eef72cf928deaf20c5efedaba6e`);
  checksums/signatures/DMG mount/launch verified; `/Applications/Sethu.app`
  updated to 1.1.0 build 2.
- Release workflow dispatch run 51002101786 completed **success** for both
  Android and macOS jobs (publish skipped on non-tag dispatch).
- New GitHub release `v1.1.0` created; `v1.0.0` left untouched.


## Adversarial testing & bug-fix round (2026-12-22)

- Reproduced/verified and fixed sequentially priority-wise (Flowlist Bugs 16/16 done):
  - HIGH: Swift stalled TLS handshake hang -> `TLSChannel.handshake(policy:timeout:)`
    deadline + `TransportError.tlsHandshakeTimedOut`; payload sender accepted
    socket timeout; `TransportTests.testStalledTLSHandshakeTimesOut` passes (~1.5s).
  - MEDIUM: macOS offline paired device unpair silently threw `noActiveLink` ->
    store/plugin-settings/task cleanup without session; `DeviceManagerTests.testOfflineUnpairRemovesTrustAndPluginSettings` passes.
  - MEDIUM: filename sanitizer long-extension/multibyte overflow (Swift+Android) ->
    UTF-8 byte cap 200 with extension bound and boundary-safe truncation;
    ShareTests `testFilenameSanitizerAndUniqueNaming`, Android `PayloadParityTest`
    pass.
  - MEDIUM: Android MPRIS pos/length x1000 microseconds bug -> milliseconds via
    `MprisProtocol.putPlaybackTiming`; `MprisProtocolTest` passes.
  - MEDIUM: macOS share whole-file RAM load -> `TransportLink.sendFilePayloadPacket`
    streams 64KiB FileHandle chunks with progress/cancel/size checks;
    `TransportTests.testFilePayloadSideChannelStreamsFileBytes`, ShareTests pass.
  - LOW: empty text/url share fields blocking filename payload -> fixed + test.
  - LOW: Reset All Data not reapplying System appearance -> `applyAppAppearance()`.
- Full suites: `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` -> **157/157 macOS**;
  `./gradlew --no-daemon :app:testReleaseUnitTest` -> **48/48 Android**;
  `:app:assembleRelease` builds signed v2 APK (not copied to dist/).
- Local Release app rebuilt (`xcodebuild ... Release`), codesign verified
  (exit 0), installed/launched at `/Applications/Sethu.app` (1.1.0 build 2);
  downloadable v1.1.0 release assets untouched.

## Versioning/update-checker fix + v1.1.1 release (2026-12-22)

- Added `scripts/bump-version.sh <version> [build]`: updates project.yml
  MARKETING_VERSION/CURRENT_PROJECT_VERSION and Android
  sethuVersionName/sethuVersionCode together (auto-increments build/versionCode
  when omitted). Released 1.1.1 build 3 / Android versionCode 3.
- `scripts/package-release.sh`/`scripts/build-android.sh` now require requested
  version == repository source version, pass and verify build number/versionCode
  (Info.plist + aapt2 badging), and generate combined order-independent
  SHA256SUMS.txt. Verified mismatch invocations (1.1.0 vs source 1.1.1) fail with
  exit 2 and bump hint. Release workflow now rejects tag/project version mismatch.
- Swift GitHub release parser rejects non-version tags (nightly/v/v1..0) and trims
  tags; AppModel reports version comparison failure instead of offering bogus
  update; tests 158/158 pass (`CODE_SIGNING_ALLOWED=NO ./scripts/test.sh`).
- Android 48/48 JVM unit tests pass; APK built versionName 1.1.1, versionCode 3,
  v2-signed with same debug certificate SHA-256
  `FE:4A:32:BE:...:82:12` as v1.1.0.
- Artifacts verified: DMG 2,476,045 bytes SHA-256
  `93d35c60eb121f431085a8a502751396ca3584d79093ede240d8055fd471d10e`
  (mount Info.plist 1.1.1 build 3, codesign verify exit 0, launch smoke passed,
  installed at /Applications/Sethu.app); APK 932,375 bytes SHA-256
  `ee81744803270ff26a248a4a4ee0e6ebea5c47d0ac404709acc049060d4f9418`.
- GitHub release v1.1.1 created (v1.1.0/v1.0.0 untouched); downloaded release
  assets `shasum -a 256 -c SHA256SUMS.txt` OK. Tag-triggered release workflow
  canceled after manual verified upload to prevent clobbering artifacts.
- Live update-check verification against GitHub releases/latest v1.1.1:
  - macOS GitHubUpdateChecker: latest v1.1.1, DMG
    `Sethu-1.1.1-unsigned.dmg`; 1.1.0 -> update available=true; 1.1.1 -> up to
    date=true.
  - Android UpdateChecker.checkForUpdate: 1.1.0 -> UPDATE_AVAILABLE
    ("Update available: v1.1.1 (current: 1.1.0)", APK target URL v1.1.1); 1.1.1
    -> UP_TO_DATE ("You're up to date (v1.1.1).").

## Refreshed-downloadable update check fix (2026-12-23)

- Update decisions now compare version → published build (`CFBundleVersion` /
  Android `versionCode`) → embedded source fingerprint, so rebuilt downloadables
  are offered as updates even at the same marketing version/build. Release
  scripts embed the fingerprint in the app (`SethuBuildFingerprint`,
  `BuildConfig.SETHU_BUILD_FINGERPRINT`) and publish it in a hidden
  `<!-- sethu-release: {...} -->` release-notes marker (workflow merges both
  platform metadata files; manual builds update `docs/release-notes.md`).
  Older releases without a marker fall back to the human-readable
  `macOS X (build N)` / `Android X (versionCode N)` line.

| Check | Command / fixture | Result |
|---|---|---|
| macOS unit suite | `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` | **PASS** — 165/165 tests (new marker/human build parse, prerelease withholding, newer-build, refreshed-fingerprint, AppModel newer-build tests) |
| Android unit suite | `JAVA_HOME=…/openjdk@17 ./gradlew --no-daemon :app:testReleaseUnitTest` | **PASS** — 50/50 tests (versionCode + fingerprint + human versionCode parse/evaluate tests) |
| Release metadata helper | `python3 scripts/release_metadata.py fingerprint`; temp `record`/`merge` | **PASS** — deterministic fingerprint `b991f3f7484e13b0b369`; marker merged both platforms |
| macOS release build | `DIST_DIR=<tmp> ./scripts/package-release.sh 1.1.1` | **PASS** — DMG 2,487,565 bytes SHA-256 `2faaac00b892b3fc342f0c2c939ef146493a787b550ed18799adb1bf6c641d9c`; mounted Info.plist 1.1.1 build 3 fingerprint `b991f3f7484e13b0b369`; codesign verify OK; checksum OK |
| Android release build | `DIST_DIR=<tmp> ./scripts/build-android.sh 1.1.1` | **PASS** — APK 933,211 bytes SHA-256 `835721bdcb5af19ff300cd3db178fc06954d06c67d4f29fd5eb606a3e9e7606e`; BuildConfig fingerprint `b991f3f7484e13b0b369`; aapt2 versionName 1.1.1 versionCode 3; checksum OK |
| Live GitHub check | compiled `GitHubUpdateChecker` against `releases/latest` v1.1.1 | **PASS** — build 3 parsed; 1.1.0 → update available; 1.1.1 build 3 same fingerprint → up to date |
| Marker decision check | parsed marker JSON + `UpdateDecision` | **PASS** — same fingerprint → up to date; refreshed fingerprint → update available; newer build 4 → update available |
| Live macOS UI | launched temp Release app, Settings → Updates → Check for Updates | **PASS** — shows “Sethu 1.1.1 (3) is up to date.” |
| Local install | mounted temp DMG → `/Applications/Sethu.app` | **PASS** — codesign OK; 1.1.1 build 3 fingerprint `b991f3f7484e13b0b369`; launched |

## Version display cleanup + mandatory version bump (2026-12-23)

- Removed the internal build count from all user-facing update/version strings:
  macOS Settings now shows “Sethu 1.1.1”, “Sethu 1.1.1 is up to date.” and
  “Update available: Sethu 1.2.0.”; Android shows “Current version: 1.1.1” and
  the equivalent update text without `(build N)`/`(versionCode N)`. Build and
  fingerprint comparison remain internal for refreshed-downloadable detection.
- `scripts/bump-version.sh` rejects same-or-lower versions (verified 1.1.1 and
  1.1.0 fail with exit 1; temp copy 1.1.1 → 1.1.2 build 4 updated both
  `project.yml` and `Android/app/build.gradle.kts`), so the version visibly
  changes after installing an updated build.

| Check | Command / fixture | Result |
|---|---|---|
| macOS unit suite | `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` | **PASS** — 166/166 tests (version display/update text contains no build suffix) |
| Android unit suite | `JAVA_HOME=…/openjdk@17 ./gradlew --no-daemon :app:testReleaseUnitTest` | **PASS** — 50/50 tests; update message exact `Update available: v1.1.1 (current: v1.1.1)`, no build text |
| Version bump guard | `./scripts/bump-version.sh 1.1.1` / `1.1.0` | **PASS** — both rejected (version must be strictly greater) |
| Temp release builds | `DIST_DIR=<tmp> ./scripts/package-release.sh 1.1.1` + `./scripts/build-android.sh 1.1.1` | **PASS** — DMG 2,486,780 bytes SHA-256 `518cea9163c82cf4cea1d12c8cfb0ef0cd241cf0e3f7956466973bba02453be4`; APK 933,063 bytes SHA-256 `1b0caf1fb99e8f8ad5c9561de2ca1ae1328f12142eaec1e913a0473b720ddd57`; both fingerprint `6a2a2158e73a4feb5751`; checksums OK |
| Live macOS UI | installed temp DMG app, Settings → Updates → Check for Updates | **PASS** — shows “Sethu 1.1.1” and after check “Sethu 1.1.1 is up to date.”; no `(3)`/build suffix |

## v1.1.2 release (2026-12-23)

- Bumped version 1.1.1 build 3 → **1.1.2 build 4**; Android versionName 1.1.2 /
  versionCode 4 (`scripts/bump-version.sh 1.1.2`).
- Built refreshed downloadables in `dist/` with deterministic source fingerprint
  `1297153575a474087e76` (both platforms):
  - `dist/Sethu-1.1.2-unsigned.dmg` — 2,486,806 bytes, SHA-256
    `b52809e58410f27f01a8b045a31a2c9ce2a80dae21362cb30b1dbb20090a697e`
  - `dist/Sethu-1.1.2-android.apk` — 933,067 bytes, SHA-256
    `43c3f1a00ef50478aaddc93c18867382d75f741d73a78d960875bf209857b5ec`
  - `dist/SHA256SUMS.txt` (combined), `dist/release-metadata-{macos,android}.json`.

| Check | Command | Result |
|---|---|---|
| macOS unit suite | `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` | **PASS** — 166/166 tests |
| Android unit suite | via `./scripts/build-android.sh 1.1.2` | **PASS** — 50/50 tests |
| DMG verification | mount read-only; PlistBuddy; codesign; checksum | **PASS** — version 1.1.2 build 4 fingerprint `1297153575a474087e76`, codesign OK |
| APK verification | aapt2 badging; BuildConfig; checksum | **PASS** — versionName 1.1.2 versionCode 4 fingerprint `1297153575a474087e76` |
| Release notes marker | `docs/release-notes.md` tail + `dist/release-metadata-*.json` | **PASS** — marker version 1.1.2 build 4 fingerprint matches both platforms |
| Local install | mounted DMG → `/Applications/Sethu.app` | **PASS** — codesign OK; version 1.1.2 launched |
| GitHub main + release | commit/push main; `gh release create v1.1.2`; upload dist assets | **PASS** — see AGENTS release log |

## v1.1.3 release — marker parser fix (2026-12-23)

- Live check of the published v1.1.2 release exposed that release-note prose
  contained an example `<!-- sethu-release: {...} -->` string before the real
  metadata marker; both parsers stopped at the first marker and returned no
  fingerprint. Fixed Swift `macOSTargetMetadata` and Android
  `parseMetadataMarker` to scan all marker occurrences until valid target
  metadata decodes; added example-marker regression tests on both platforms.
- Bumped 1.1.2 build 4 → **1.1.3 build 5** / Android versionName 1.1.3
  versionCode 5.
- Refreshed `dist/` artifacts (source fingerprint `285c2479df518d5d6a07`):
  - `dist/Sethu-1.1.3-unsigned.dmg` — 2,486,496 bytes, SHA-256
    `5dd6bab63d8494f1b06c53c23d2dfd5780b9ae09e9d59a4239e083be82b2b3b4`
  - `dist/Sethu-1.1.3-android.apk` — 933,231 bytes, SHA-256
    `240242f4516a6096b27efd8bf06a40c76853ec01526de378847748ffdba190d0`
  - `dist/SHA256SUMS.txt`, `dist/release-metadata-{macos,android}.json`.

| Check | Command | Result |
|---|---|---|
| macOS unit suite | `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` | **PASS** — 167/167 tests (example-marker regression included) |
| Android unit suite | via `./scripts/build-android.sh 1.1.3` | **PASS** — 51/51 tests (example-marker regression included) |
| Live v1.1.2 parser | `GitHubReleaseParser.parse` on GitHub latest body | **PASS** — build 4, fingerprint `1297153575a474087e76` parsed after fix |
| DMG verification | mount read-only; PlistBuddy; codesign; checksum | **PASS** — version 1.1.3 build 5 fingerprint `285c2479df518d5d6a07`, codesign OK |
| APK verification | aapt2 badging; BuildConfig; checksum | **PASS** — versionName 1.1.3 versionCode 5 fingerprint `285c2479df518d5d6a07` |
| Release notes marker | docs/release-notes.md + dist metadata JSON | **PASS** — marker version 1.1.3 build 5 fingerprint matches both platforms |
| Local install | dist DMG → `/Applications/Sethu.app` | **PASS** — codesign OK; version 1.1.3 launched |
| GitHub main + release | push main; `gh release create v1.1.3` with dist assets + notes | **PASS** — see AGENTS release log |

## v1.1.4 release — in-app updates (2026-12-23)

- **macOS:** added `Sources/App/InAppUpdater.swift` (`MacUpdateInstaller`,
  `PreparedUpdate`, `InAppUpdateError`); Update Now downloads the DMG in-app,
  verifies GitHub asset SHA-256 digest, mounts read-only, validates app
  version/build/fingerprint + codesign, stages beside installed app and swaps/
  relaunches with a detached helper after the old process exits. UpdateChecker
  parses asset `digest`/`size`; AppModel exposes `isInstallingUpdate` and UI uses
  Update Now/progress.
- **Android:** Update Now checks unknown-app install permission, downloads APK
  on update executor with progress, verifies GitHub asset SHA-256 digest, stores
  in app cache and opens system package installer via read-only
  `ApkFileProvider` content URI. Manifest declares `REQUEST_INSTALL_PACKAGES`
  and provider.
- Bumped 1.1.3 build 5 → **1.1.4 build 6** / Android versionName 1.1.4
  versionCode 6; artifacts in dist/ fingerprint `3252d241859871399c6b`:
  - `dist/Sethu-1.1.4-unsigned.dmg` — 2,515,274 bytes, SHA-256
    `fdf5a9a6d1dd8ec499935239185dcc5f32c74fa09d6c7be5c72273e0415c74e4`
  - `dist/Sethu-1.1.4-android.apk` — 937,023 bytes, SHA-256
    `27279f2b8236c86c76f977256c7c4c36737f0960f54c31060d8614d12ed19690`

| Check | Command / fixture | Result |
|---|---|---|
| macOS unit suite | `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` | **PASS** — 169/169 tests (in-app install success/failure, digest parsing, prior tests) |
| Android unit suite | via `./scripts/build-android.sh 1.1.4` | **PASS** — 52/52 tests (SHA-256 digest verification, asset digest parsing, prior tests) |
| macOS updater integration | temp app copy 1.1.2 + local HTTP serving real v1.1.4 DMG + harness | **PASS** — download, SHA-256 digest check, mount, Info.plist 1.1.4/build 6/fingerprint validation, codesign, staging, helper swap → target app became 1.1.4 build 6 fingerprint `3252d241859871399c6b`, no staging/backup leftovers |
| DMG verification | mount read-only; PlistBuddy; codesign; checksum | **PASS** — version 1.1.4 build 6 fingerprint `3252d241859871399c6b`, codesign OK |
| APK verification | aapt2 badging/xmltree; BuildConfig; checksum | **PASS** — versionName 1.1.4 versionCode 6 fingerprint `3252d241859871399c6b`; REQUEST_INSTALL_PACKAGES permission + com.maker224.sethu.updates read-only provider present |
| Release notes marker | docs/release-notes.md + dist metadata JSON | **PASS** — marker version 1.1.4 build 6 fingerprint matches both platforms |

## v1.1.5 release — in-app updater target (2026-12-23)

- Refreshed release containing the in-app update feature (macOS 1.1.5 build 7 /
  Android 1.1.5 versionCode 7, fingerprint `986932b11d39c06b8841`) so the
  installed v1.1.4 app can upgrade to v1.1.5 entirely in-app.
- Artifacts: `dist/Sethu-1.1.5-unsigned.dmg` (2,515,282 bytes, SHA-256
  `997e4a9983a5380a83f42ffe21002009c003fc3facd6b9669c6029193857f049`),
  `dist/Sethu-1.1.5-android.apk` (937,027 bytes, SHA-256
  `9eb72b17e664228ad0ac008c29b9e5d27821436297dec43330bc9bd821c1fcbc`),
  `dist/SHA256SUMS.txt`.
- macOS 169/169 tests, Android 52/52 tests (via build-android 1.1.5).
- Release notes marker matches v1.1.5 build 7 fingerprint; local installed app
  intentionally kept at v1.1.4 so **Update Now** is exercised from the previous
  release; live UI/temp copy updates in-app to v1.1.5.

## v1.1.6 bug-fix round — all 11 Flowlist bugs (2026-12-23)

- Fixed HIGH: manual add-by-IP uses separate `ManualEndpoint` tracking + UI
  Remove list; no synthetic `manual:host:port` devices; real peer identity
  registers actual device ID. Updated DiscoveryTests.
- Fixed MEDIUM Glass theme controls with `GlassReadableButtonStyle` (dark
  translucent fill/light label) + light control contrast for picker; live
  screenshot pixel check on Save button showed dark fill vs light label
  (luminance range ~103–188, not white-on-white) while selected theme indicators
  keep white accent.
- Fixed MEDIUM plugin error leakage: device-scoped `lastPluginErrorDeviceId`,
  clear on connect/disconnect/pair/unpair/selection, SMSPanel gates initial
  refresh on connected+paired+supported and retries on pairing/state changes.
- Fixed LOW outgoing Reveal via `ShareTransfer.sourceURL` (ShareTests assert
  reveal URL), Android name sync after sanitization, 8-character Help copy,
  Device-menu Ping Selected Device ⇧⌘P with selected-connected target and
  disabled disconnected Pair, `ConnectivitySummaryFormatter` (test added),
  SFTP connection info carried in events/DevicePluginState and panel renders live
  info (session-restart test added), offline Connect/Pair gating +
  `DeviceManager.connect` missingEndpoint error (test added), Android manual host
  validation/normalization + Remove buttons persisted + inline errors (unit test
  added).
- Bumped 1.1.5 build 7 → **1.1.6 build 8** / Android versionName 1.1.6
  versionCode 8; dist artifacts fingerprint `dccd66d6c75d78d4d9ad`:
  - `dist/Sethu-1.1.6-unsigned.dmg` — 2,565,636 bytes, SHA-256
    `ecc72923ffaccd0de84480ba72bafa788d63fd4b1696c72da25623cc5fa6cadc`
  - `dist/Sethu-1.1.6-android.apk` — 938,295 bytes, SHA-256
    `a8429906b9566f5c599acb81ca2fdc7beff6395112793de36f8294c5ef35cfad`

| Check | Command / fixture | Result |
|---|---|---|
| macOS unit suite | `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` | **PASS** — 173/173 tests |
| Android unit suite | via `./scripts/build-android.sh 1.1.6` | **PASS** — 53/53 tests |
| DMG verification | mount read-only; PlistBuddy; codesign; checksum | **PASS** — version 1.1.6 build 8 fingerprint `dccd66d6c75d78d4d9ad`, codesign OK |
| APK verification | aapt2 badging/permissions; BuildConfig; checksum | **PASS** — versionName 1.1.6 versionCode 8 fingerprint `dccd66d6c75d78d4d9ad`, REQUEST_INSTALL_PACKAGES present |
| Live UI copy/menu | temp v1.1.6 app: Help + Device menu | **PASS** — Help shows “8-character pairing code” and “Ping: ⇧⌘P (when a connected device is selected)”; Device menu shows Ping Selected Device |
| Live Glass screenshot | temp v1.1.6 app Glass theme screenshot | **PASS** — Save control dark translucent fill with light label (luminance min 103 / p50 105 / max 188) instead of white-on-light |
| Release notes marker | docs/release-notes.md + dist metadata JSON | **PASS** — v1.1.6 build 8 marker matches both platforms |

## v1.1.7 release — Android redesign, macOS polish, zero Keychain prompts (2026-12-24)

- Android `MainActivity`: frosted-glass top header (blurred gradient/blobs via
  RenderEffect on API 31+, 60% glass tint, light border, elevation shadow,
  opaque Sethu/Connection + History/Refresh pill buttons); bottom navigation
  with Devices / Transfer / Settings / Help tabs; smooth gradient ripple pill
  buttons and elevated rounded cards; dedicated Transfer page (send text/link,
  choose file, clipboard, target Mac status, received folder, recent transfer
  activity); Settings theme picker (Light/Dark/Ocean/Sunset/Forest persisted in
  `sethu_ui`); History dialog; Help page.
- Android Contacts permission: SethuCore prompts via foreground or
  `Allow contacts sync` high-priority notification when contacts requested
  without READ_CONTACTS; `consumeContactsPermissionRequest`,
  `onContactsPermissionGranted` auto-resends UID/timestamp list; Settings
  `Allow contacts sync` button; intent extra `request_contacts_permission` opens
  the prompt from notification.
- macOS: Glass button style upgraded (continuous 12pt rounded gradient fill,
  light border, shadow, press scale); root buttonBorderShape rounded 10pt;
  DeviceDetailView header/sections/plugin panels/error/offline notice full-width
  aligned; CertificateStore.defaultStore uses 0600 files only (never login
  Keychain); `KeychainPromptGuard.disableForProcess()` called in AppModel.start;
  TLSIdentity temp keychain never locks on sleep/interval, unlocked on init and
  `prepareForTLS()` before every handshake.
- Bumped 1.1.6 build 8 → **1.1.7 build 9** / Android versionName 1.1.7
  versionCode 9; dist fingerprint `7344c4d016577a5a3c94`:
  - `dist/Sethu-1.1.7-unsigned.dmg` — 2,572,836 bytes, SHA-256
    `c093a98c4e169142a95ec1fb73e7a76b0aab50029afc0426fbc91dd4b99d61d2`
  - `dist/Sethu-1.1.7-android.apk` — 946,755 bytes, SHA-256
    `713afb4125e7aa35156551a9021255898b011c3c0118205a7dca935045937c72`

| Check | Command / fixture | Result |
|---|---|---|
| macOS unit suite | `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` | **PASS** — 173/173 tests |
| Android unit suite | via `./scripts/build-android.sh 1.1.7` | **PASS** — 53/53 tests |
| Android emulator UI | installed release APK on Medium_Phone; screenshots | **PASS** — frosted header, smooth pill buttons/cards, Devices/Transfer/Settings/Help tabs, Light→Dark live theme switch |
| Contacts permission UI | Settings Allow contacts sync + intent deep link `request_contacts_permission` | **PASS** — system Contacts permission dialog opens; status updates to “Contacts sync allowed ✓” after Allow |
| DMG verification | mount read-only; PlistBuddy; codesign; checksum | **PASS** — version 1.1.7 build 9 fingerprint `7344c4d016577a5a3c94`, codesign OK |
| APK verification | aapt2 badging; BuildConfig; checksum | **PASS** — versionName 1.1.7 versionCode 9 fingerprint `7344c4d016577a5a3c94` |
| Release notes marker | docs/release-notes.md + dist metadata JSON | **PASS** — v1.1.7 build 9 marker matches both platforms |

## v1.1.8 release — 10 themes both platforms + transparent headers (2026-12-24)

- macOS AppearanceMode adds Aurora (northern lights) and Rose (soft rose
  daylight) -> 10 themes (System, Light, Dark, Glass, Midnight, Ocean, Sunset,
  Forest, Aurora, Rose); AppTheme palettes updated; Settings Appearance grid
  shows all 10; PersistenceTests expected count updated 8 -> 10.
- macOS WindowChromeConfigurator + `.toolbarBackground(.hidden, for:
  .windowToolbar)` makes titlebar/toolbar transparent with fullSizeContentView,
  hidden title, themed window background and movable window.
- Android THEME_KEYS expanded to 10 including System (follows system dark mode),
  Glass, Midnight, Aurora, Rose with palettes; Settings Appearance uses compact
  2-column theme cards; header glass tint reduced to ~40% (`0x66` alpha) with
  stronger blur/border/shadow.
- Bumped 1.1.7 build 9 -> **1.1.8 build 10** / Android versionName 1.1.8
  versionCode 10; dist fingerprint `22648fdb325dc3cd2422`:
  - `dist/Sethu-1.1.8-unsigned.dmg` — 2,577,792 bytes, SHA-256
    `4497c4ee84dba6bbc1cd1696dd2c1fa54606e3290918e6a682b9614cc3723cfa`
  - `dist/Sethu-1.1.8-android.apk` — 947,423 bytes, SHA-256
    `71e20edd9493322c944ba006a77628299c6ce9e8fae80eedc2600a47468e9d80`

| Check | Command / fixture | Result |
|---|---|---|
| macOS unit suite | `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` | **PASS** — 173/173 tests |
| Android unit suite | via `./scripts/build-android.sh 1.1.8` | **PASS** — 53/53 tests |
| macOS UI screenshot | temp v1.1.8 Release app | **PASS** — transparent full-size titlebar/toolbar; Settings Appearance grid shows 10 themes (Aurora + Rose included) |
| Android emulator UI | installed v1.1.8 APK on Medium_Phone | **PASS** — frosted transparent header (~40% tint), Settings two-column grid shows Midnight/Ocean/Sunset/Forest/Aurora/Rose (plus System/Light/Dark/Glass above), no layout issues |
| Artifacts | checksum/DMG mount/Info.plist/codesign/aapt2 | **PASS** — v1.1.8 build 10/code 10, fingerprint `22648fdb325dc3cd2422` |
| Release notes marker | docs/release-notes.md + dist metadata JSON | **PASS** — v1.1.8 marker matches both platforms |

## v1.1.9 release — macOS frosted header scrim for scroll readability (2026-12-24)

- Added `MacWindowHeaderBackdrop` overlay in ContentView: `ultraThinMaterial`
  frosted scrim + theme-aware subtle tint + hairline bottom divider behind the
  transparent full-size titlebar/toolbar so fixed “Sethu” title and Refresh
  button never mix with scrolled Settings/device content.
- Bumped 1.1.8 build 10 → **1.1.9 build 11** / Android versionName 1.1.9
  versionCode 11; dist fingerprint `41c1ec7392f8a373bc18`:
  - `dist/Sethu-1.1.9-unsigned.dmg` — 2,585,745 bytes, SHA-256
    `0a40481b74d24add9cc81fef0bdea0b3d529eb89fee4af69d6c7d2293569da95`
  - `dist/Sethu-1.1.9-android.apk` — 947,427 bytes, SHA-256
    `6f2fa46cd6b01376cdef1a574800f08a405af9cc0c37f5d50fa0834c96ea9cf6`

| Check | Command / fixture | Result |
|---|---|---|
| macOS unit suite | `CODE_SIGNING_ALLOWED=OFF ./scripts/test.sh` | **PASS** — 173/173 tests |
| Android unit suite | via `./scripts/build-android.sh 1.1.9` | **PASS** — 53/53 tests |
| macOS scrolled header screenshot | temp v1.1.9 Release app Glass theme + Settings scroll | **PASS** — frosted blur bar + divider separates scrolled content from fixed Sethu title/Refresh; no mixed text |
| Artifacts | checksum/DMG mount/Info.plist/codesign/aapt2 | **PASS** — v1.1.9 build 11/code 11, fingerprint `41c1ec7392f8a373bc18` |

## v1.1.10 release — Android frosted header scrim (2026-12-24)

- Android header now matches macOS scrim treatment: added subtle top highlight
  gradient + hairline bottom divider over the ~40% theme-aware glass tint and
  blurred backdrop, keeping opaque title/Connection/History/Refresh readable and
  visually separated from content.
- Bumped 1.1.9 build 11 → **1.1.10 build 12** / Android versionName 1.1.10
  versionCode 12; dist fingerprint `e25078670b57079f2900`:
  - `dist/Sethu-1.1.10-unsigned.dmg` — 2,585,761 bytes, SHA-256
    `47b2bfffbd7c04f9f0b4efab4a8a1966edb0092f19a93ce509b79ae68c303883`
  - `dist/Sethu-1.1.10-android.apk` — 947,415 bytes, SHA-256
    `51c590d568d864ecdb84564bbaf26a9c6f4d78c91e149bb72d93d0e00c909f2b`

| Check | Command / fixture | Result |
|---|---|---|
| macOS unit suite | `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` | **PASS** — 173/173 tests |
| Android unit suite | via `./scripts/build-android.sh 1.1.10` | **PASS** — 53/53 tests |
| Android emulator UI | v1.1.10 release APK on Medium_Phone | **PASS** — frosted transparent header with highlight/divider, readable title/Connection/History/Refresh, 10-theme two-column Settings grid visible |
| Artifacts | checksum/DMG mount/codesign/aapt2 | **PASS** — v1.1.10 build 12/code 12, fingerprint `e25078670b57079f2900` |

## v1.1.11 release — compact Android frosted header (2026-12-24)

- Android header height now dynamic `statusBarHeight + 66dp` (~90dp vs fixed
  136dp); title 24sp, status 12sp, tighter padding, 22dp corner radius, compact
  History/Refresh buttons; frosted highlight/divider/border/shadow retained.
- Bumped 1.1.10 build 12 → **1.1.11 build 13** / Android versionName 1.1.11
  versionCode 13; dist fingerprint `46db0fe45a101b821d4e`:
  - `dist/Sethu-1.1.11-unsigned.dmg` — 2,585,773 bytes, SHA-256
    `b54a30b2d6b64da60545fe38ec875138387dd9514cefb38abe59e8847e62ebd2`
  - `dist/Sethu-1.1.11-android.apk` — 947,439 bytes, SHA-256
    `5deb4c321b59e219d5452bbaa73c83eac41b83032061bbf17f74501389fec6d5`

| Check | Fixture | Result |
|---|---|---|
| macOS tests | `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` | **PASS** — 173/173 |
| Android tests | via `./scripts/build-android.sh 1.1.11` | **PASS** — 53/53 |
| Android emulator UI | v1.1.11 APK on Medium_Phone | **PASS** — compact frosted header (Sethu y79-164, status y164-207, content starts y400; previously y441), visible highlight/divider, 10-theme grid |

## v1.1.12 release — Android floating compact frosted header (2026-12-24)

- Android header restyled as floating rounded frosted glass card: 10dp side
  margins, 2dp top / 4dp bottom margins, 24dp all-corner radius, dynamic height
  statusBarHeight + 56dp (~80dp), 21sp title, 11sp Connection status, compact
  11sp History/Refresh pills; ~40% glass tint/blur/highlight/divider/border/
  shadow retained.
- Bumped 1.1.11 build 13 → **1.1.12 build 14** / Android versionName 1.1.12
  versionCode 14; dist fingerprint `2a7365fb40c888ed3ab5`:
  - `dist/Sethu-1.1.12-unsigned.dmg` — 2,585,794 bytes, SHA-256
    `65accdd976f31f153d3a23d10ab37e59f55bd4f280b715513b16817d9edfde36`
  - `dist/Sethu-1.1.12-android.apk` — 947,483 bytes, SHA-256
    `dca9d2ffc1898128a99af745c0ccfa79f47901e4c293bf9eead3453744124c7f`

| Check | Fixture | Result |
|---|---|---|
| macOS tests | `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` | **PASS** — 173/173 |
| Android tests | via `./scripts/build-android.sh 1.1.12` | **PASS** — 53/53 |
| Android emulator UI | v1.1.12 APK on Medium_Phone | **PASS** — floating rounded translucent glass header card with side margins, compact title/status/buttons, visible highlight/divider and 10-theme grid |

## v1.1.13 release — macOS stale previous-session device dedupe (2026-12-24)

- DeviceManager: unpaired devices removed on `deviceLost`; stale unpaired
  duplicates with same normalized name/deviceType pruned on discover/adopt;
  old paired sessions same name/type removed from devices/store/links when a new
  pairing completes; startup keeps only latest pairedAt per name/type.
- DiscoveryService.removeDevice added for stale duplicate cleanup.
- Added DeviceManagerTests `testStaleUnpairedSessionRowsAreRemovedWhenReplacedOrLost`
  and `testStartupKeepsOnlyLatestPairedSessionForSamePhoneName`.
- Bumped 1.1.12 build 14 → **1.1.13 build 15** / Android versionName 1.1.13
  versionCode 15; fp `4b849ce8080f0bef87bb`:
  - `dist/Sethu-1.1.13-unsigned.dmg` — 2,594,200 bytes, SHA-256
    `0ad529b1ac9713c6dbfcf309c07597928903f4aa3825ceb91965cce8061e054d`
  - `dist/Sethu-1.1.13-android.apk` — 947,487 bytes, SHA-256
    `efb8b53df5afea57cef01944abce3ef1918a5742694ad9c0081ffe5c23ac2418`

| Check | Fixture | Result |
|---|---|---|
| macOS tests | `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` | **PASS** — 175/175 (2 new dedupe tests) |
| Android tests | via `./scripts/build-android.sh 1.1.13` | **PASS** — 53/53 |
| Artifacts | checksum/DMG mount/codesign/aapt2 | **PASS** — v1.1.13 build 15/code 15, fp `4b849ce8080f0bef87bb` |

## v1.1.14 release — view received/transfer history on Android + macOS (2026-12-24)

- Android Transfer page: RECEIVED FROM MAC card lists received files (filename,
  size, time, sender) with Open button/row tap; new read-only
  `SethuFileProvider` (authority `.files`) serves files from Sethu Downloads;
  files already present in Sethu Downloads are scanned and shown even without a
  stored record; transfer history persisted in `sethu_transfers` prefs (latest
  100) with direction/peer/size/time/state; RECENT TRANSFER ACTIVITY shows
  them across restarts (event-log fallback kept).
- macOS: ShareTransfer/Direction/State Codable; SharePlugin persists finished
  transfers to `share-transfers.json` (0600, latest 200) and loads at launch;
  AppModel merges live + persisted history for Transfers page, badge and Share
  panel; TransferRow shows timestamp and Open + Reveal for sent and received
  files when the local file exists.
- Added ShareTests `testTransferHistoryPersistsAcrossRelaunch` and
  `testTransferStateCodableRoundTrip`.
- Bumped 1.1.13 build 15 → **1.1.14 build 16** / Android versionName 1.1.14
  versionCode 16; fp `1e89347e5e7df8d85071`:
  - `dist/Sethu-1.1.14-unsigned.dmg` — 2,607,564 bytes, SHA-256
    `cd1aca0f3ad51d629bb915d4a3340314e05ed1f98b12dbdd2c85609b53598691`
  - `dist/Sethu-1.1.14-android.apk` — 952,203 bytes, SHA-256
    `eb317927d50d66a7b542cd1dd7977d811984014f83cf71f744ea0991e005dc5c`

| Check | Fixture | Result |
|---|---|---|
| macOS tests | `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` | **PASS** — 177/177 (2 new transfer persistence tests) |
| Android tests | via `./scripts/build-android.sh 1.1.14` | **PASS** — 53/53 |
| Android emulator UI | v1.1.14 APK on Medium_Phone with sample file in Sethu Downloads | **PASS** — Transfer page lists `received-from-mac.txt` with size/time + Open; history line `Received received-from-mac.txt from Mac (33 B)`; tapping Open launches Android resolver `android/com.android.internal.app.ResolverActivity` |
| Artifacts | checksum/DMG/aapt2 | **PASS** — v1.1.14 build 16/code 16, fp `1e89347e5e7df8d85071` |

## v1.1.15 release — Android incoming receive hardening + failure reason (2026-12-24)

- Android receiver: ordered destination fallback (external app Downloads →
  internal app Downloads → cache Received); payload connect retries up to 3
  times with 3s connect timeout; payload read timeout 60s; success save is
  decoupled from history recording so bookkeeping cannot delete a received
  file; failure reason stored in `TransferUi.error` and displayed in RECENT
  TRANSFER ACTIVITY (`— failed: <reason>`).
- `SethuFileProvider` URI now carries the exact file path query parameter and
  resolves canonical paths only inside receive directories, supporting all
  fallback dirs.
- Verified end-to-end on emulator with a Swift KDC `TransportLink` sender to the
  actual Android app: 370,244-byte file over TLS payload → saved in Sethu
  Downloads and recorded `completed` in `sethu_transfers` prefs.
- Bumped 1.1.14 build 16 → **1.1.15 build 17** / Android versionName 1.1.15
  versionCode 17; fp `c25171bb581a3895356b`:
  - `dist/Sethu-1.1.15-unsigned.dmg` — 2,607,574 bytes, SHA-256
    `8aae106d990aea8edbf64adc0d36e694ddc423e450ae83ec11dd3f68c2e113e2`
  - `dist/Sethu-1.1.15-android.apk` — 953,143 bytes, SHA-256
    `c66d10e12cf6ca1fbba2cd386b93387d11065861ec2636998ebe5c0c9c7e5be9`

| Check | Fixture | Result |
|---|---|---|
| macOS tests | `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` | **PASS** — 177/177 |
| Android tests | via `./scripts/build-android.sh 1.1.15` | **PASS** — 53/53 |
| Android receive E2E | Swift KDC sender → Android app on Medium_Phone | **PASS** — 370,244 bytes received, saved, history `completed` |
| Android emulator UI | v1.1.14 UI retained; provider Open verified earlier | **PASS** |
| Artifacts | checksum/DMG/aapt2 | **PASS** — v1.1.15 build 17/code 17, fp `c25171bb581a3895356b` |

## v1.1.16 release — Android stale failed transfer row cleanup (2026-12-24)

- `SethuCore.loadTransfers` drops legacy failed entries with no stored error
  (v1.1.14 format); `recordTransfer` removes earlier failed incoming rows for
  the same filename when a completed incoming transfer is recorded, so a
  successful resend clears the old failed status. 1.1.15 receive fallback/retry
  and exact failure reasons retained.
- Bumped 1.1.15 build 17 → **1.1.16 build 18** / Android versionName 1.1.16
  versionCode 18; fp `d8b0951c752f9765a1ca`:
  - `dist/Sethu-1.1.16-unsigned.dmg` — 2,607,562 bytes, SHA-256
    `ff152dc1b936276b043fe010b1546208e74d3091874d8cab72e931da06998e4e`
  - `dist/Sethu-1.1.16-android.apk` — 953,251 bytes, SHA-256
    `959b7a45be485363c512b8c9b872ed4f870a755330d779c631759291c56a5f12`

| Check | Fixture | Result |
|---|---|---|
| macOS tests | `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` | **PASS** — 177/177 (from unchanged 1.1.15 test run) |
| Android tests | via `./scripts/build-android.sh 1.1.16` | **PASS** — 53/53 |
| Android receive E2E | retained from v1.1.15 emulator harness | **PASS** — 370,244 bytes received/recorded |
| Artifacts | checksum/DMG/aapt2 | **PASS** — v1.1.16 build 18/code 18, fp `d8b0951c752f9765a1ca` |

## v1.1.17 release — bidirectional payload fix (Android→Mac) + sequential Mac→Android verification (2026-12-24)

- Added Sethu custom capability `sethu.vault.payload.inverted` (Mac
  SharePlugin descriptor; Android DeviceIdentity incoming/outgoing). Android
  sender sets body `sethuPayloadRole: macServer`; it then acts as TLS client
  while Mac `PayloadTransfer.receivePayloadSync` acts as TLS server. Standard
  Sethu peers keep normal roles. Fixes Mac `tlsReadFailed(-50)`.
- Android `sendShareFile` now uses `sendFilePayloadResult` error string,
  records `completed` only on success, records early failures and reasons;
  payload read buffer 16KB.
- Verified emulator:
  - Android app file picker → Swift Mac receiver: 216,243-byte image received
    216,243 bytes with `role=macServer`.
  - Swift Mac sender → Android app sequential: `893662_893662.pdf` 58,843 B
    then `N.SKYHandMadeDoors2024_page-0048_…webp` 381,912 B both saved,
    recorded completed, and visible in Transfer UI.
- Bumped 1.1.16 build 18 → **1.1.17 build 19** / Android versionName 1.1.17
  versionCode 19; fp `63689acca38803571315`:
  - `dist/Sethu-1.1.17-unsigned.dmg` — 2,608,053 bytes, SHA-256
    `599332820be175ebac983e887061c0bfd64c494dd4da22ce992efe1822938083`
  - `dist/Sethu-1.1.17-android.apk` — 953,755 bytes, SHA-256
    `7721f95adda0aae33b84acf0fbf2d9c274351687b78f2eddfcd96597fa93595f`

| Check | Fixture | Result |
|---|---|---|
| macOS tests | `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` | **PASS** — 177/177 |
| Android tests | via `./scripts/build-android.sh 1.1.17` | **PASS** — 53/53 |
| Android→Mac E2E | Android app picker → Swift Mac receiver | **PASS** — 216,243 bytes, role=macServer |
| Mac→Android sequential | two files exact names 58,843 + 381,912 B | **PASS** — both files/prefs/UI |
| Artifacts | checksum/DMG/aapt2 | **PASS** — v1.1.17 build 19/code 19, fp `63689acca38803571315` |

## v1.1.18 release — Android in-app updater cache/no phantom update (2026-12-24)

- Android updater: caches `Sethu-update.apk` with version/url/SHA-256 prefs;
  valid cache changes button to "Install Update" and launches installer without
  download; up-to-date checks remove stale cache; permission-return path calls
  cache-aware startPendingUpdate. UpdateChecker ignores empty local
  fingerprint (local/debug build relies on version/versionCode).
- Updated UpdateCheckerTest empty-fingerprint expectation to UP_TO_DATE.
- Emulator update-flow checks:
  - debug 1.1.17 empty fingerprint → Check for Updates: "You're up to date (v1.1.17)."
  - debug 1.1.16 build 18 oldfp → Update Now downloads 1.1.17 once (953755 bytes,
    cache metadata version/url/sha256), opens package installer.
  - relaunch → Check shows "Update v1.1.17 is already downloaded — ready to install."
    + Install Update; tapping opens installer with cache mtime unchanged.
- Bumped 1.1.17 build 19 → **1.1.18 build 20** / Android versionName 1.1.18
  versionCode 20; fp `ea3c7de38a16ad0fbec0`:
  - `dist/Sethu-1.1.18-unsigned.dmg` — 2,608,044 bytes, SHA-256
    `0b2e385005938e4d3b4f272c879e270207d771d651b269e2632b15e1592851ca`
  - `dist/Sethu-1.1.18-android.apk` — 954,371 bytes, SHA-256
    `bf80058324eec8f95aa76da9ebc4ca58bbac8694f0f6e5e3e3b50605a7d0c157`

| Check | Fixture | Result |
|---|---|---|
| macOS tests | `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` | **PASS** — 177/177 |
| Android tests | via `./scripts/build-android.sh 1.1.18` | **PASS** — 53/53 |
| Android updater cache | emulator debug old→new then relaunch | **PASS** — one download, cached Install Update, installer opened |
| Android empty fingerprint | emulator debug 1.1.17 | **PASS** — up to date, no update offered |
| Artifacts | checksum/DMG/aapt2 | **PASS** — v1.1.18 build 20/code 20, fp `ea3c7de38a16ad0fbec0` |

## v1.1.18 refresh — in-app update checker selects newest stable release (2026-12-27)

- Bug: in-app update check on Windows, macOS and Android could offer `0.1.2`
  when `0.1.3` also existed because each client queried GitHub
  `releases/latest` (most recent by `created_at`, not highest version).
- Fix (`f22cb11`): all three clients now fetch `releases?per_page=100`, filter
  out drafts/prereleases, parse every valid tag version, and select the highest
  stable version before comparing with the installed version. Windows reads
  the installed version from the running assembly (`1.1.18`) instead of a
  hardcoded constant; Android response limit raised to 8 MB for release lists.
- Added regression tests for 0.1.2 / 0.1.3 / 0.1.4-prerelease in both list
  orders, draft filtering, HTTP endpoint/headers and no-downgrade decisions.

| Check | Fixture | Result |
|---|---|---|
| Windows Core tests | `dotnet test tests/Sethu.Windows.Core.Tests/...` | **PASS** — 39/39 |
| Windows live GitHub API | `WindowsUpdateChecker.FetchLatestAsync()` | **PASS** — selected v1.1.18 + installer asset; 1.1.17 update, 1.1.18/1.1.19 no update |
| Windows version display | loaded built `Sethu.dll` | **PASS** — `CurrentVersion` = 1.1.18 from informational version |
| macOS tests | `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` | **PASS** — 216/216 |
| Android pure JVM tests | standalone `javac` + JUnit 4 `UpdateCheckerTest` (Temurin 17, org.json) | **PASS** — 9/9 |
| Android live GitHub API | `UpdateChecker.checkForUpdate(...)` from 1.1.17 / 1.1.18 | **PASS** — selected v1.1.18 + APK; 1.1.17 update available, 1.1.18 up to date |
| CI push run | [52107593573](https://github.com/maker224/sethu/actions/runs/52107593573) on f22cb11 | **PASS** — macOS build/tests, Android `build-android.sh` (unit tests + APK), windows-latest 39 tests + installer silent install/uninstall |
| Release artifact jobs | [52107612471](https://github.com/maker224/sethu/actions/runs/52107612471) android/windows jobs | **PASS** — APK + Windows preview/installer artifacts built from f22cb11 with fp `1fd2a156f965ff157502` |
| macOS DMG package | local `package-release.sh 1.1.18` from clean f22cb11 | **PASS** — mounted, Info.plist 1.1.18 build 20, fp `1fd2a156f965ff157502`, codesign OK |
| Refreshed assets | checksum verify | **PASS** — DMG 3,342,960 B `9e41e854…c645568`; APK 1,035,835 B `a11f1f2d…57dec`; preview 45,308,887 B `2b91026f…3f94`; setup 40,528,872 B `637d0fd3…d241` |

## Sethu Handoff — local-first unified inbox across macOS + Android (2026-12-28)

- Added `sethu.handoff.item` / `.ack` / `.sync`, advertised in post-TLS
  identity capabilities on both platforms. Unified `HandoffItem` schema covers
  file/screenshot/link/text, optional OCR text, attachment SHA-256 + CRC32 +
  payload transfer info, and queued/transferring/delivered/consumed/failed
  states.
- Persistent offline FIFO queue: macOS
  `~/Library/Application Support/Sethu/handoff-queue.json` (0600 file / 0700
  dir), Android internal `handoff-queue.json`. Disconnect reverts in-flight
  items to queued; reconnect flushes FIFO; `delivered` only after explicit
  `sethu.handoff.ack`; receivers dedupe by id and re-ack duplicates; crash
  reload requeues transferring items. Tailscale `100.64.0.0/10` peer endpoints
  reuse the existing manual-IP/reconnect path.
- macOS: menu-bar Handoff Shelf dropzone (files/folders/images/URLs), Cmd+V
  paste, Handoff Inbox timeline (newest first) with thumbnails, Copy, Open,
  Reveal in Finder, Dismiss, Copy Text (OCR), Send to Flowlist; Settings →
  Handoff opt-in auto-screenshot FSEvents watcher; Vision
  `VNRecognizeTextRequest` OCR for incoming/outgoing images; Flowlist exporter
  tries URL template → installed Flowlist CLI (`add --stdin`) → JSONL hook →
  clipboard-formatted task.
- Android: exported translucent `HandoffShareActivity` labeled **Send to Sethu
  Handoff** for `ACTION_SEND` / `ACTION_SEND_MULTIPLE` text, URLs, screenshots,
  photos and files; copies file streams into private outbox, queues offline,
  posts `Queued for Mac` / `Sent to Mac`; Drop-tab **Handoff Inbox** with inline
  image/link previews and Copy, Copy OCR Text, Open, Share; MAC OCR returned in
  acks populates Android OCR text.

| Check | Fixture | Result |
|---|---|---|
| macOS full suite | `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` | **PASS** — 236/236 incl. 20 HandoffTests |
| macOS Handoff core | schema/capability/queue/FIFO/ack/dedupe/file payload/checksum/ack binding/corrupt backup/thumbnails/localized screenshots/off-main Flowlist | **PASS** — 20/20 |
| macOS Vision OCR | rendered image text extraction + collate confidence filter | **PASS** — recognized `HANDOFF OCR 2026` |
| macOS FSEvents | temp screenshot dir watcher + screenshot-only filter | **PASS** — new screenshot detected, photo/notes ignored |
| Flowlist exporter | text/link/OCR, URL template encoding, CLI args/stdin, JSONL hook, clipboard fallback | **PASS** |
| Android full JVM suite | `:app:testReleaseUnitTest` / `scripts/build-android.sh 1.1.18` | **PASS** — 90/90 incl. 6 HandoffSupportTest + 3 ThemeSupportTest |
| Android Handoff core | wire schema, crash-reload requeue, FIFO/ack/dedupe, capability gating, ACTION_SEND text/URL/single/multiple + 20-item cap, corrupt queue backup, checksums | **PASS** — 6/6 |
| Windows Core regression | `dotnet test tests/Sethu.Windows.Core.Tests` | **PASS** — 39/39 |
| Android release APK | `scripts/build-android.sh 1.1.18` (JDK 17 + SDK 35) | **PASS** — built/signed/verified versionName 1.1.18 versionCode 20 |
| Hardening & performance | ack/source binding, size caps, corrupt queue backup, single-pass checksum + concurrent OCR, cached thumbnails, Android unchanged-list rebuild skips, compact queue JSON | **PASS** — covered by Swift 236/236 + Android 87/87; macOS Release build OK |
| Audit bug fixes | Android share URI grant lifetime, DISPLAY_NAME filenames/kinds, localized screenshot names, async Flowlist CLI, async Android text send, accurate Sent/Queued toast, Copy OCR Text label | **PASS** — Swift 236/236 + Android 87/87, release APK verified versionName 1.1.18 versionCode 20; Android share target code paths compile/static-audited (no emulator image on host) |

## v1.1.18 all-downloads refresh — commit 548a10e (2026-12-28)

- Rebuilt every download from clean main `548a10e`; source fingerprint
  `0c1b7c1dd8d3bf8100d1`; version/build unchanged 1.1.18 / 20.
- Local builds: macOS `scripts/package-release.sh 1.1.18`; Android
  `scripts/build-android.sh 1.1.18`; Windows preview + Inno Setup installer from
  GitHub Actions CI run 52240050291 (windows job SUCCESS at 548a10e, silent
  install/uninstall smoke passed).
- Verification:
  - DMG mounted read-only; Info.plist 1.1.18 build 20, fingerprint
    `0c1b7c1dd8d3bf8100d1`; codesign valid.
  - APK `aapt2 dump badging`: versionName 1.1.18 versionCode 20; dex contains
    fingerprint `0c1b7c1dd8d3bf8100d1`.
  - Windows preview/installer checksums verified; combined SHA256SUMS verifies
    all four files.
- Uploaded to GitHub release v1.1.18 with refreshed release notes:
  - DMG — 3,563,502 B — `cc7bdeb354e035370a4f9be4ada00a3d62c622d3e91e48834be7f314c005c07f`
  - APK — 1,056,279 B — `e273e4f69a50a5bbc2807167a2aa7b73f61e05d075eeb5bc7b38f86618614f10`
  - Windows preview — 45,308,887 B — `ef32f1a32842bb5f38b9935ccd6d582b14b37a38d59479106a7b1d6d624750bf`
  - Setup — 40,529,362 B — `1ff63f67dea8e3d68e3a2240e8bbd51e1f5d0c71dafd0cb520544ca149fb3e30`

## Developer themes refresh — Catppuccin, Nord, Gruvbox, Everforest, Tokyo Night, Rose Pine (2026-12-28)

- Replaced every previous theme with six official dark developer palettes:
  - Catppuccin (Mocha), Nord (Polar Night/Frost), Gruvbox (Dark Medium),
    Everforest (Dark Medium), Tokyo Night (Night), Rose Pine (main dark).
- macOS: `AppearanceMode` now has the six cases with schema v4 preferences;
  legacy saved names map to closest new theme (`glass/system/light/dark/midnight`
  → Catppuccin, `ocean` → Nord, `sunset` → Gruvbox, `forest` → Everforest,
  `aurora` → Tokyo Night, `rose` → Rose Pine); `AppTheme` palette/backdrop/card
  colors updated; Settings Appearance grid shows six swatch cards; all six use
  dark appearance/backdrops.
- Android: new pure-Java `ThemeSupport` catalog/palettes + legacy key
  normalization; `MainActivity` delegates theme keys/names/swatches/palettes to
  it; Help/Settings theme list updated; all six palettes are dark with distinct
  backgrounds/accents and readable contrast.
- Windows: `UserPreferences.Themes` / `ThemeManager` palettes updated to the six
  themes; legacy prefs normalized on load; default Catppuccin; settings theme
  chips and summary updated.
- Verification:

| Check | Fixture | Result |
|---|---|---|
| macOS full suite | `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` | **PASS** — 236/236 (preferences new themes + legacy decode + existing tests) |
| macOS Release build | `xcodebuild -configuration Release` | **PASS** |
| Android full suite | `:app:testReleaseUnitTest :app:assembleRelease` | **PASS** — 90/90 incl. ThemeSupportTest 3/3 |
| Android theme palettes | `ThemeSupportTest` | **PASS** — six keys/names unique, legacy mappings, dark luminance + contrast (text ≥7, muted/primary/green ≥4.5, red ≥3.0), distinct palettes |
| Windows app build | `dotnet build src/Sethu.Windows.App` | **PASS** — 0 errors |
| Windows Core tests | `dotnet test tests/Sethu.Windows.Core.Tests` | **PASS** — 39/39 |
| Windows theme catalog | reflection check of built Sethu.dll | **PASS** — six themes, six palettes, legacy mapping (rose→Rose Pine, ocean→Nord, etc.) |

## Final v1.1.18 Liquid Glass + themes + Relay + native trailing refresh & all-downloads sync — commit 73c2db0 (2026-12-29)

- Source fingerprint `55ac2e2bc9ba599a52d8`; version/build remains 1.1.18 / 20.
- Local builds: macOS `scripts/package-release.sh 1.1.18`; Android
  `scripts/build-android.sh 1.1.18`; Windows preview + installer from CI run
  52454133870 windows job SUCCESS at 73c2db0 (silent install/uninstall smoke).
- Verification: DMG mount/Info.plist 1.1.18 build 20/fingerprint/codesign OK;
  APK `aapt2` versionName 1.1.18 versionCode 20 + dex fingerprint/liquidGlass OK;
  all four remote downloads re-fetched and verified against `SHA256SUMS.txt` and
  `SHA256SUMS-windows-preview.txt`; release marker updated.
- Final assets uploaded to GitHub release v1.1.18:
  - DMG 3,688,730 B `dbff12116b2768dd092b18154bf7f6bb5966443fd3340fe72a1a10229750b252`
  - APK 1,065,099 B `906d88235362dc5d357419cf7cc01f3f0187ed56e5b113c2ba1067492664d955`
  - Windows preview 45,308,889 B `d34a2920b537651e1fa5436f633ffe2b6cb301b826704769d0817b20d4e35c61`
  - Setup 40,530,004 B `2132958153753032e8b3954ade3c521cff95c266a003a30d9a774b1490fa2317`

## White accent default (2026-12-28)

- Added **White** accent on macOS and Windows (9 accents total, White first)
  and made it the default for new/reset preferences.
- macOS `AppPreferences.currentSchemaVersion = 5`: existing files with the old
  default Blue accent migrate to White; explicit non-blue accents are preserved.
  White swatch checkmark uses dark contrast; accent picker shows 9 circles.
- Windows preferences save `version: 2`: legacy files with default Blue migrate
  to White; v2 files preserve explicit Blue and other colors; theme summary
  defaults to `Theme Catppuccin · White accent`.
- Verification: macOS `236/236` XCTest (default White, white round-trip, v4
  Blue→White, v4 Purple preserved); Windows app Debug build + Core `39/39` +
  reflection/load-save check (accents list starts White, default White, legacy
  Blue→White, explicit v2 Blue preserved, White round-trip); Android unchanged
  `90/90` (no Android accent selector).

## Header refresh in trailing titlebar toolbar (2026-12-28)

- macOS ContentView: removed the floating `.overlay(alignment: .topTrailing)` refresh button from the content pane and attached Refresh to the detail column's `.toolbar` so it renders in the window title bar at the trailing (right) edge. Uses `ToolbarSpacer(.flexible)` + `ToolbarItem(placement: .primaryAction)` on macOS 26+ (`.secondaryAction` trailing fallback on macOS 14–15).
- Native chrome fix: removed the custom `HeaderRefreshButton` custom circle (fixed frame, `.ultraThinMaterial` background, stroke overlay, hover scale, custom `ButtonStyle`) that caused a double-ring/oval look inside the system toolbar capsule. The toolbar item is now a plain `Button` using `Label("Refresh", systemImage: "arrow.clockwise")` with `.help("Refresh")`, letting macOS render native toolbar button chrome. No custom background/overlay/clip shape/fixed frame/padding/button style remains.
- Verified via rebuilt local `/Applications/Sethu.app` (fingerprint `55ac2e2bc9ba599a52d8`) screenshot: single native glass circle at far right of title bar, vertically aligned with the sidebar toggle/traffic lights, no double-ring, no card overlap; 236/236 macOS tests pass.
- Android header already lays out History then Refresh as rightmost controls.

## Liquid Glass flagship theme verification (2026-12-28)

| Check | Method | Result |
|---|---|---|
| macOS theme enum/serialization | `PersistenceTests` (XCTest) | **PASS** — 7 themes with "Liquid Glass" / "Frosted prism & deep translucency"; normalize `liquidGlass`/`liquid glass`/`LIQUID_GLASS`; PreferencesStore round-trip + persisted JSON decode; legacy `glass` still Catppuccin; 236/236 total |
| macOS Liquid Glass UI | rebuilt `/Applications/Sethu.app` (Release, fingerprint `55ac2e2bc9ba599a52d8`) screenshots | **PASS** — behind-window desktop blur visible through sidebar/canvas; glass cards/sidebar with directional rims; Settings theme picker shows Liquid Glass card with prism swatch, gloss, cyan dot, luminous cyan-white selected border/glow + cyan filled check; Pasteboard/Bridge screens readable |
| macOS release build | `scripts/package-release.sh 1.1.18` | **PASS** — DMG 3,688,730 B, codesign OK |
| Android theme tokens/catalogue | `ThemeSupportTest` (4 tests) | **PASS** — 7 keys/names/subtitles/swatches; legacy + Liquid Glass aliases; exact tokens (#0A0F1A, #14FFFFFF 8% white, #47FFFFFF, #F8FAFC/#CBD5E1/#94A3B8, #38BDF8, #6366F1); translucent header alpha; glass-card composite AA contrast; 91/91 tests |
| Android release build | `scripts/build-android.sh 1.1.18` | **PASS** — APK 1,065,099 B, versionName 1.1.18 versionCode 20, dex fingerprint + `liquidGlass` strings verified |
| Android Liquid Glass UI | static audit/build (no AVD/emulator on host) | **PASS (build/static)** — backdrop radial midnight + cyan/indigo glows with RenderEffect blur API 31+, glass header/cards/bottom bar/Remote surfaces, custom Liquid Glass swatch + selected glow card; runtime emulator screenshot not available |
| Windows preview | CI run 52454133870 windows job | **PASS** — unchanged six themes; silent install/uninstall smoke; Windows Core 39/39 |

## Cross-network Relay sync verification (2026-12-29)

| Check | Method | Result |
|---|---|---|
| Relay TCP splicer | `python3 scripts/sethu-relay.py --host 127.0.0.1 --port 19443` + two Python clients with matching pair key (`initiator`/`acceptor`) | **PASS** — logs `Paired room …`; clients exchanged both byte streams symmetrically |
| macOS relay protocol/prefs | `PersistenceTests.testRelayProtocolAndPreferenceRoundTrip` | **PASS** — endpoint parsing/normalization, pair key symmetric + 64 hex, role deterministic, `SETHU-RELAY 1 <key> initiator\n` preamble, relayEndpoint round-trip; 237/237 total |
| Android relay protocol | `RelaySupportTest` (2 tests) | **PASS** — endpoint parse/reject, pair key symmetric + 64 hex, deterministic roles, preamble wire format; 93/93 total |
| macOS Relay UI/build | Release build + Settings → Remote Sync field | **PASS** — release DMG builds; field persists `relayEndpoint` in preferences and updates DeviceManager |
| Android Relay UI/build | `scripts/build-android.sh 1.1.18` | **PASS** — Settings → Remote Sync card saves to `sethu_ui.relay_endpoint`; APK builds/verifies with `SETHU-RELAY` strings + fingerprint `55ac2e2bc9ba599a52d8` |
| End-to-end cross-network | deployment required | **PENDING INFRA** — relay must be reachable on a public TCP port; pair once on same Wi-Fi/Tailscale then enter same relay `host:port` on both devices |

## Connection stability fix (2026-12-29)

| Check | Method | Result |
|---|---|---|
| Root cause | live macOS unified logs + `lsof` while both devices active | **FOUND** — repeated `Connected → Disconnected tlsReadFailed(-50)` every 0.4–1 s with incoming/outgoing simultaneous connections; both sides auto-dialed and cross-closed each other's live TLS socket |
| macOS fix | deterministic `shouldAutoInitiate` in DeviceManager + preferred-link replacement in `adopt` + `finishConnect` guard + `TransportLink.writeLock` | **PASS** — 237/237 XCTest (including reconnect tests) |
| Android fix | `tickTask` only auto-dials when local device ID is smaller; `registerConnection` keeps deterministic preferred link on duplicate race | **PASS** — 93/93 JVM tests + release APK build |
| Updated downloads | DMG/APK/Windows assets refreshed from commit `73c2db0` fingerprint `55ac2e2bc9ba599a52d8` | **PASS** — remote SHA256SUMS verified |

## v1.1.19 release — visible version bump (2026-12-29)

- macOS 1.1.18 build 20 -> 1.1.19 build 21; Android 1.1.18 versionCode 20 -> 1.1.19 versionCode 21; Windows assembly/installer -> 1.1.19.21 / 1.1.19.
- `scripts/bump-version.sh` extended to update Windows csproj/manifest/installer/fallback metadata; commit 5dfc517.
- Source fingerprint `9e6069786ffb5bd428cd`; macOS 237/237, Android 93/93 (Gradle release unit tests + APK), Windows Core 39/39 via CI run 52461461481 windows job SUCCESS.
- Assets built/verified: DMG 3,688,739 B `3cd62a1a4e29f247aa34fe707b86e910b16d6b827a46b3801995237522c261e8`, APK 1,065,099 B `53ff715fe4b62bfa0f77873e3d6bbe3c95ac93c3ce720c4de6f1d54e3994e1dc`, Windows preview 45,308,889 B `f546c4a964ee46223533ec00745e1460a7a00b449d63870d76ab45a62d10c0de`, setup 40,529,854 B `fa0ebb352c6c5275993840c6752e15b563ad1f16fb5a3c116f15931bbe4e19f5`.

## v1.1.20 release — Android clipboard/status fixes (2026-12-29)

- Android clipboard preview: `ClipboardPreviewSupportTest` (2 tests) verifies URL host-only formatting, query removal, newline flattening, 160-char ellipsis cap, empty state; Android full suite 95/95.
- Android Bridge/status: `updateBridgeUi` falls back to live paired `snapshot.devices` when legacy bridge state lags; waiting copy neutral. macOS AppModel refreshes snapshot on connect/disconnect; macOS 237/237.
- Version 1.1.20 build 22 / Android versionCode 22 / Windows 1.1.20; fingerprint `b4aedd752afa5c1f7104`; Windows CI run 52473097383 windows SUCCESS; assets built/verified.

## v1.1.21 release — audit remediation, UI smoothness & signed Android release (2026-12-29)

- **Version:** 1.1.21 build 23 / Android versionCode 23 / Windows 1.1.21.23.
- **Source fingerprint:** `66b44da7a68e494b43e9` (includes merged PR #1 macOS Settings window changes).
- **Automated tests:** macOS 240/240 XCTest; Android 99/99 JVM tests; `:app:lintRelease` 0 errors (155 warnings, mostly `SetTextI18n`/remaining draw allocations); macOS Release build zero code warnings.
- **Security/stability fixes:** OTP clipboard history exclusion; full Forget Device purge including in-memory `ManagedDevice.pluginState` + remote unpair plugin settings; self-pairing/timestamp-echo pairing hardening; safe auto-open defaults; Android Keystore-wrapped identity private key; updater fail-closed digest + HTTPS GitHub redirect allowlist; Android API 26–28 crash guards; notification post/remove serialization; Handoff retry/ack hardening; relay payload fast-fail caveat.
- **UI smoothness:** Android transfer cards reused in place; feed uses revision signature instead of full-text hashing on UI thread; expandable long notification bodies + horizontally scrolling action buttons; cached gradients/shaders/sparkline paths; widget text ≥11sp + string resources; accurate relay/Sethu-peer labels.
- **Android signing migration:** releases use a dedicated `Sethu Release` keystore configured in GitHub Actions secrets (`ANDROID_RELEASE_KEYSTORE_BASE64`, store/key passwords, alias); release APK verified signer `CN=Sethu Release`; existing debug-signed 1.1.20 installs require one-time uninstall/reinstall.
- **Local artifacts:** DMG 3,750,688 B SHA-256 `f902846e6f078ae4178c36b21c794a42a275dabaa4cbf91e56d17816ccb462da` (Info.plist 1.1.21 build 23, fingerprint `66b44da7a68e494b43e9`, codesign valid); APK 1,073,203 B SHA-256 `43ffad16d9ee9b4bf43a195d632134075760b72854901768c61c41c7d18374a0` (`versionName 1.1.21`, `versionCode 23`, fingerprint in dex, release signer verified).
- **GitHub release workflow:** tag `v1.1.21` at commit `cae8324` triggered Release run `52554791374`; Android job (release-signed, signer `CN=Sethu Release`) and Windows job (39/39 Core + installer silent install/uninstall smoke) succeeded, macOS job remained queued. Cancelled the queued run before publish so it could not overwrite the verified assets.
- **Published release:** manually created `v1.1.21` with local macOS DMG/APK (built from rebased main) + CI Windows preview/installer artifacts. Remote assets confirmed via GitHub API: DMG 3,750,688 B `f902846e…`, APK 1,073,203 B `43ffad16…`, Windows preview 45,308,888 B `1af9a898…`, setup 40,529,524 B `b42e4ec0…`; `SHA256SUMS.txt` and `SHA256SUMS-windows-preview.txt` uploaded. Release URL: https://github.com/maker224/sethu/releases/tag/v1.1.21


## v1.1.22 release — Android LAN outbound connection fallback (2026-12-29)

- **Diagnosis from live Mac logs:** Mac 1.1.21 had empty `paired-devices.json`; it discovered Android at `192.168.0.100:1716`, but every TCP connect stayed `SYN_SENT` (no SYN-ACK/host down). Android only auto-dialed already-paired devices and skipped its larger device ID (phone `f069…` > Mac `a1a5…`), so inbound-blocked phone networks (VPN/firewall/AP isolation/doze) could never connect or pair. Phone identity also changed after reinstall (new signing migration), so old trust was gone.
- **Fix:** Android `ConnectSupport` policy: preferred paired initiator dials immediately; non-preferred paired side falls back after 6s; discovered unpaired Macs get a 4s delayed outbound dial so fresh installs/reinstalls can pair even when Mac→phone TCP is blocked. Added `ConnectSupportTest` (3 cases).
- **Version:** macOS/Android/Windows 1.1.22 build 24 / Android versionCode 24; fingerprint `1753d28a814d9d95615f`.
- **Tests:** macOS 240/240; Android 102/102; `:app:lintRelease` 0 errors; Windows 39/39 via Release run 52566597484 (all jobs success, published).
- **Release v1.1.22 assets (GitHub Actions build):** DMG 3,806,332 B `d96ca4af…`, APK 1,073,599 B `59e00619…` (release-signed `CN=Sethu Release`), Windows preview 45,308,893 B `80c4b278…`, setup 40,528,976 B `52157798…`; SHA256SUMS remote checked.

## v1.1.27 release — connection flipping actual fix (2026-12-30)

- **Root cause confirmed:** macOS SecureTransport read callback called `recv` once and returned `errSecSuccess` with a short count when Wi-Fi split a TLS record across TCP segments (diagnostic trace `[r5>c5][r8216>c2891]`); `SSLRead` returned `errSecParam` (−50), closing the link 50–300 ms after connect. 1.1.26's 16,408-byte-record diagnosis was wrong: 1.1.26 logs showed 8,216-byte records (`17 03 03 20 18`) still failing with −50.
- **Fix:** `TLSSocketBox.readExact` loops blocking timed `recv` (1 s timeout, 10 s no-progress limit) until SecureTransport's exact requested header/record bytes arrive; never returns a short success. `readRaw` polls outside `ioLock`, holds it through record completion, restores non-blocking mode; handshake idle timeout still returns `errSSLWouldBlock`; `close()` shuts down socket first to wake blocked reads.
- **Regression tests (`FragmentedTLSReadTests`):** fragmenting TCP proxy forwards every read as 5-byte teaser + delay + chunks; 33 KB packet + 8-packet burst pass. Verified the old 1.1.26 callback fails this test (`tlsHandshakeTimedOut` / live test-host `tlsReadFailed(-50)`); fixed callback passes. Mid-record 2.5 s delay test completes and link remains usable; stalled-handshake timeout still passes.
- **Suites:** macOS **246/246** XCTest pass; Android **104/104** JVM tests pass; `:app:lintRelease` 0 errors.
- **Live verification:** debug build vs phone 1.1.26 — single `Connected to …`, 0 `Active link closed` over 2 m 37 s; installed Release `/Applications/Sethu.app` 1.1.27 (build 29) vs phone 1.1.26 — single `Connected to …`, 0 closes over 4 m 53 s, one ESTABLISHED TCP session.
- **Version:** macOS 1.1.27 build 29 / Android 1.1.27 versionCode 29 / Windows 1.1.27.29; source fingerprint `bfc820ea12ae135e9179`.
- **Assets / release v1.1.27:** DMG 3,785,431 B `2b0912ab3c91a7f781b5476e14ae7ab05d3b0b0866ca4d38c63a340cb74779fb`; APK 1,077,915 B `72c6d720a3eb2cf0073e84db1c7b85b82fbf93f572b211a81c14624294e14f8c` (release-signed); Windows preview 45,308,890 B `05a418da6f6a768688f0abea7cb5fbe3d8393783c64f92d630e72d6c461a2359`; setup 40,530,209 B `b2cb707750cdd3d97572c0ece385e10e57ffefee0da8432c67af73a5a25115bc` (CI run `52669689019`, windows job success, run cancelled before release job to preserve verified manual assets). Local `/Applications/Sethu.app` installed 1.1.27 (29), APK copied to `~/Downloads`/`~/Desktop`, served at `http://192.168.0.104:8000/Sethu-1.1.27-android.apk`.

## v1.1.28 release — notification sync reliability fix (2026-12-30)

- **Live diagnosis:** Mac `usernoted` logs at 09:58:25 showed Android reconnect resync sending each active notification twice; `usernoted` logged `Error Swift.CancellationError() in add pipeline` and `present: false`. Repeated notification updates with same ID/visible content also re-entered `UNUserNotificationCenter.add`, cancelling in-flight banners; a stale Focus summary banner remained after the last queued ID was removed.
- **Fixes:** macOS `NotificationPlugin` tracks visible-content presentation fingerprints per device+notification ID (duplicates with new `requestReplyId` update active reply state + Feed but skip duplicate presenter; genuine content changes still present; cancel/dismiss/suppression/deactivate clear fingerprint). Android `SethuCore.handleNotificationRequest` dedupes `statusBarKey` across `outgoingNotifications` and active-notification fallback per request. `AppModel.removeFeedNotification` clears `focusSummaryPending` when last queued ID is removed.
- **Regression test:** `NotificationTests.testDuplicateNotificationContentDoesNotPresentTwice` — duplicate resync with fresh reply ID presents once, updates active requestReplyId; new text presents again; cancel + redelivery presents again.
- **Suites:** macOS **247/247** XCTest pass; Android **104/104** JVM tests pass; `:app:lintRelease` 0 errors.
- **Live notification check:** installed `/Applications/Sethu.app` 1.1.28 (30) connected to phone; new WhatsApp notification (`Mouli: Hey 👋`) arrived at 10:07:41 and updated Focus Feed. App remained single TCP session.
- **Version:** macOS 1.1.28 build 30 / Android 1.1.28 versionCode 30 / Windows 1.1.28.30; fingerprint `9ebf8ac9eb9eec54cf2f`.
- **Assets / release v1.1.28:** DMG 3,789,728 B `85209702f1bcf2fc8f1d2a4b8b425539d1fa2a2895b8e9719c3083e535184cc3`; APK 1,079,959 B `91859284944511d3471d07bede0556f714a08cc175f210b23d17ba200f9adbbd` (release-signed); Windows preview 45,308,889 B `fa611d46b574b6cb0b678ab9ab768256e9881882bb9b8a79fdc2aec08405fd9d`; setup 40,529,694 B `fc1efae680ea0f68756dbc0f70387605e882384e5f4ff71b39a0b985fe277922` (CI run `52680393856` windows job success; run cancelled before release job; manual release published with verified assets). Local `/Applications/Sethu.app` 1.1.28 (30), APKs in `~/Downloads`/`~/Desktop`, served at `http://192.168.0.104:8000/Sethu-1.1.28-android.apk`.

## Windows 1.2.0 — Windows 11 Fluent UI overhaul (2026-12-30, Windows-only)

- **Design system:** Mica/Acrylic `TransparencyLevelHint`, `#0F141E`→`#161D2B` tinted backdrop, 5% white frosted cards + 10% specular borders, 24px bold title / 13px subtitle / 14px card title / 12px secondary type, Inter font, `tnum` tabular numerals, cyan `#38BDF8` → blue `#2563EB` primary gradient, cyan system accent for Fluent ToggleSwitch.
- **Sidebar:** brand mark + `Windows • v1.2.0`; This PC frosted card with hostname/LAN/battery/signal; icon navigation with active pill, left indicator + `Active` badge; paired device rows with `Phone • Online` / `Laptop • Connected` and battery %; pinned Add Device by IP input + gradient `+`; raw protocol/port text moved to Settings → Diagnostics.
- **Spatial Bridge hero:** PC + paired device silhouettes, animated cyan signal beam, live telemetry pill (`Connected • 2 ms latency • 480 Mbps` / fallback), 4 unified actions (Send File primary, Step Away, Ring Phone, Disconnect), live `Last sync … • Up to date` caption; contextual Pair/Accept/Reject row; Ping/Unpair in overflow menu.
- **Context Rules:** 2×2 frosted cards with circular icon badges, one-line descriptions and Fluent ToggleSwitch controls (`DndToggle`, `CallMuteToggle`, `StepAwayToggle`, `LanLockToggle`).
- **Services strip:** 6 compact icon tiles (Link & Presence, Device Vitals, Smart Clipboard, Secure Vault, Focus Feed, Remote Studio) with color-coded status pills (`Active`, `Syncing`, `Ready`, `Mirrored`, `Connected`).
- **Resize verification:** captured live Avalonia window at 1240×840 and 960×640 content (960×668 outer with titlebar) — no clipping, overlapping controls or page-level horizontal overflow; sidebar/scroll content scrolls and Add Device stays pinned.
- **Action wiring:** XAML handlers compile and existing methods retained: `OnPairClick`, `OnSendFileClick`, `OnStepAwayClick`, `OnFindPhoneClick`, `OnDisconnectClick`, toggles read by `HandlePacket`/`OnStepAwayClick`, `OnAddHostClick`; added `OnRefreshClick` (`BroadcastIdentityAsync`), `OnConnectNewClick` (focus Add Device), `OnHelpMenuClick`.
- **Tests:** Windows Core **40/40** xUnit pass (new `WindowsUpdateCheckerRecognizesWindowsOnlyReleaseTags` test covers `windows-v1.2.0` and `v1.2.0-windows`); `Windows/scripts/build-windows.sh 1.2.0` publishes preview exe.
- **CI/publish:** new `.github/workflows/windows-release.yml` triggered by tag `windows-v1.2.0`; run `52709607407` succeeded — tested Core, built preview exe + Inno Setup installer, silent install/uninstall smoke passed, published Windows-only release. Remote assets: preview 45,321,273 B SHA-256 `0fbaa3c65dbafee5368ee224740acfcddf87ff6a21adb0fd6dc913a116af9ec4`; setup 40,541,149 B SHA-256 `3ce947b0c36b6e9f51f43ea218bfb4e57fa0cb68e04a01c109a1cd5bdf9295ff`; downloaded to `dist/` and checksums verified OK.

## Windows 1.2.0 update-visibility fix — `vv1.2.0` tag (2026-12-30)

- **Reported:** installed Windows 1.1.28 → Settings → Check for Updates showed no update after the 1.2.0 UI release.
- **Root cause:** the shipped 1.1.28 Windows updater strips all leading `v`/`V` characters (`TrimStart('v','V')`), so release tag `windows-v1.2.0` parsed as invalid and was skipped. macOS/Android parsers strip only one leading `v`, so simply using `v1.2.0-windows`/`v1.2.0` would make them see a phantom 1.2.0 release without their assets.
- **Fix:** Windows-only release now uses tag `vv1.2.0`. Old 1.1.28 updater parses it as `1.2.0` (TrimStart all leading v's) and selects it over `v1.1.28`; macOS/Android strip one v → `v1.2.0` → invalid and ignore it. `WindowsUpdateChecker.NormalizeVersionTag` now trims all leading v/V and tests `vv1.2.0`, `windows-v1.2.0`, `v1.2.0-windows`; `windows-release.yml` triggers on `vv*` with validation `${TAG#vv}`.
- **Live API verification:** fetched `releases?per_page=100`; simulated old 1.1.28 parser selected `vv1.2.0` version `[1,2,0]`, setup `Sethu-Setup-1.2.0-win-x64.exe`, `update_available=True`; macOS/Android parser selected `v1.1.28` (ignored `vv1.2.0`).
- **New publish:** workflow run `52710896305` (tag `vv1.2.0`) success — tests 40/40, preview + installer built, silent install/uninstall smoke passed. Remote assets: preview 45,321,271 B SHA-256 `7aaca37e6d2bfad190242d6bf83b3c0554602e120a8a8a9e8ab41f00fabf13b6`; setup 40,541,294 B SHA-256 `2be187e6d76d2834e55ecb5ef01c41e570ce7dcf2e7884d1fdc3cc127f3c9594`; downloaded to dist, checksums OK.

## v1.2.1 release — true in-app self-updates + automatic old-version cleanup (2026-12-30)

- **Windows:** `InstallWindowsUpdateAsync` downloads setup exe internally to `%TEMP%\SethuUpdate`, verifies GitHub asset size + SHA-256 (fail-closed), spawns hidden PowerShell helper that waits for Sethu PID exit, runs silent Inno Setup replace over existing install, deletes temp installer, removes old `Sethu-Setup-*-win-x64.exe` / preview exe / DMG / APK files from Downloads+Desktop, and relaunches installed `Sethu.exe`; stale `%TEMP%\SethuUpdate` cleaned at launch. UI button is now `Update Now`; no browser/Downloads. `WindowsUpdateChecker` parses SetupDigest/SetupSize (test updated).
- **macOS:** `MacUpdateInstaller.cleanupStaleArtifacts()` cleans `.Sethu-update-*`/`.Sethu-backup-*` and stale temp dirs at launch, restores backup if target missing, deletes staged app on failed swap, and removes old Sethu downloadable artifacts from `~/Downloads`/`~/Desktop` after successful swap. New `InAppUpdaterCleanupTests`.
- **Android:** `UpdateCacheSupport` + `cleanupInstalledUpdateCache()` on create/resume deletes cached APK/.part/prefs once installed version >= cached version; UI copy clarifies in-place old-version replacement. New `UpdateCacheSupport` test.
- **Tests:** macOS **248/248** XCTest pass; Android **105/105** JVM pass + lint 0 errors; Windows Core **40/40** pass.
- **Live macOS self-update verified:** `/Applications/Sethu.app` 1.1.28 (build 30) → Settings → Check for Updates showed `Update available: Sethu 1.2.1` → clicked Update Now → in-app download/verify/swap completed; app relaunched as **1.2.1 (build 31)** fingerprint `2e74a262d0071842c536`; `/Applications` contains only `Sethu.app`; no `.Sethu-update-*`, `.Sethu-backup-*`, or temp update dirs remained. Old Sethu downloads previously accumulated from manual copies were cleaned from `~/Downloads`/`~/Desktop` (only 1.2.1 APK retained); future updates auto-remove them.
- **Release v1.2.1:** tag `v1.2.1`, Windows CI run `52713322286` windows job success (preview + setup + silent smoke). Assets: DMG 3,791,926 B `2847208746d55e32b76a5d77deb63361cc591f38108b55f93e1770a82b2c8e99`; APK 1,078,163 B `d2a947e1724e0dbf22fc049e6c03fd2df9155c7e7fd059ee594af88ba4a26341`; Windows preview 45,325,669 B `47508b530881dc49c54645410111cbc141703dbe774523b955f4d79371eeb634`; setup 40,545,193 B `4e2abf21ac458841204f0d6f11638bb6c8ca55b38c47a577fe2fa71e109ec747`. Assets downloaded to dist, `SHA256SUMS.txt` verified OK.
- **Migration note:** Windows 1.1.28/1.2.0 shipped binaries still open the browser for the one-time install of 1.2.1; from 1.2.1 onward updates are fully in-app. macOS/Android 1.1.28 already download in-app and update into 1.2.1.

## v1.2.2 release — full-width detail, dedupe, fallback-only Connection card, lock reliability, file confirmation ack, peer-aware Ring (2026-12-31)

- **Scope:** macOS + Android UI/session/transfer/lock fixes; Windows code unchanged except shared version metadata bump to 1.2.2.32.
- **macOS detail layout:** removed `maxWidth` caps in `DeviceDetailView` (Spatial Bridge/Context Rules/Quick Actions), `SupportViews` Transfers, `PasteboardViews` Pasteboard Timeline, `FocusFeedView`, `ContentView` Help; horizontal padding 20–24 px.
- **Sidebar dedupe:** `DeviceListDeduplicator` canonicalizes id, collapses normalized name/type duplicates, ranks connected > connecting > discovered > disconnected > failed; merges fields. `AppModel` dedupes snapshot/device updates; selection follows canonical connected replacement. Tests: `DevicePresentationTests` connected wins same/cross id, distinct types preserved.
- **Fallback-only Connection card:** `ConnectionCardPolicy.shouldShow` hidden for connected/connecting/discovered; shown for `.failed`, hard failure reasons or disconnected beyond 20 s fallback delay. Mac header ellipsis menu keeps Pair/Unpair/Refresh Peer State/Connect Now. Tests: hidden normal states, shown failure/timeout.
- **Sidebar safe area:** 42 px clear inset above sidebar `List` so `Devices` heading/top row stay clear of traffic lights/titlebar.
- **Lock reliability:** macOS `LockDevicePlugin` sentinel → `sethu.automation.event` (`rule: lock`) → `kdeconnect.lock.request` fallback; handles incoming legacy/automation lock; explicit legacy packet validation. Android handles sentinel/legacy/automation lock requests; `requestLocked`-only query does not lock; missing Device Admin replies `lockResult: false`, logs and posts permission notification; macOS AppModel surfaces `.lockResult` failure. Tests: `FindLockTests.testLockFallbackUsesAutomationAndLegacyChannels`, `ProtocolTests` legacy validation.
- **File received + delivery ack:** `PacketTypes.shareReceived = sethu.vault.share.received`, capability-negotiated ack with transfer id/filename/size; macOS `SharePlugin` ACK on verified incoming, `ShareTransfer.deliveredAt`, `FileReceivedConfirmation` + `FileReceivedGlassHUD` with Open/Reveal + system notification; AppModel handles `.shareTransferUpdated` and `.lockResult`. Android `SethuCore` verifies target size, records transfer with id, toast + `File received` notification with Open/Reveal, sends ack when peer supports, handles incoming ack with pending-ack race handling; `TransferUi.deliveryConfirmed` persisted. Tests: mac `PeerAwareRingAndFileConfirmationTests`; Android `RingAndFileSupportTest`.
- **Peer-aware Ring:** macOS `RingActionLabel` applied to DeviceDetail, Bridge, MenuBarPopover, DropShelf, ContentView context menu, SethuApp menu; `MenuBarDeviceProjection`/`MenuBarHeaderProjection` carry `deviceType`. Android `RingLabelSupport` applied to Bridge (`bridgeRingButton`), Remote quick actions (`remoteRingButton`), Quick Settings Tile (`ACTION_RING` + resource labels), widgets (`WIDGET_ACTION_RING`, small/wide layouts, dynamic `ringLabel`), `BridgeUi.peerType`, widget `deviceType`/`ringLabel`; new `ic_widget_ring` + `widget_action_ring` string. Tests: labels for Mac/PC/Phone/Tablet/unknown; tile/widget labels.
- **Test commands/results:** `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` → **256/256 PASS**. Android `./scripts/build-android.sh 1.2.2` (runs `testReleaseUnitTest` + `assembleRelease`; `testDebugUnitTest` also 107/107) → **107/107 PASS**, APK versionName 1.2.2 versionCode 32; `:app:lintRelease` → **0 errors** (168 warnings). Mac release `./scripts/package-release.sh 1.2.2` → DMG 3,880,266 B SHA-256 `2825afdf…`; Android APK 1,083,007 B SHA-256 `452fab7b…`; fingerprint `1e117a3a15bb7778323d`.
- **Windows CI:** workflow run `52884545140` windows job SUCCESS — Core 40/40, preview exe + Inno Setup installer built, PowerShell helper syntax + silent install/uninstall smoke passed. Artifacts: preview 45,325,661 B SHA-256 `ae94c999b329cf4c7365a97c7f08b52a47d691dc33ce306aa4468ce309fff4ea`; setup 40,546,128 B SHA-256 `2ce73be705fbd632b8d9f76a66d60bab47e60a9a2a5c1a0d47a79e84c06261ea`.

## v1.2.3 release — titlebar-safe layout, sidebar scroll stability and Lock Device permission handling (2026-12-31)

- **macOS titlebar/safe-area audit:** removed `MacWindowHeaderBackdrop` overlay (the only `.ignoresSafeArea(edges:.top)` above the split); remaining `.ignoresSafeArea()` uses are static `ThemeBackground` / `WindowVibrancyBackdrop` behind the split view only. Added `WindowChromeMetrics.titlebarHeight = 52` top spacer inside sidebar and detail columns and `.clipped()` on sidebar `List`, DeviceDetail/Transfers/FocusFeed/PasteboardTimeline/Help `ScrollView`s.
- **macOS UI verification (Debug app 1.2.3):** launched built app, selected CPH1933, scrolled detail to bottom — content clipped below toolbar/traffic lights; clicked Lock Device at button AX frame `(648,521,119x24)` via CGEvent, sidebar selection stayed CPH1933, scroll offset and sidebar layout unchanged, status/error updated in fixed footer slot. Screenshots inspected: top Devices row below traffic lights; no text behind refresh button.
- **Sidebar stability code:** `SidebarDeviceItem` projection includes only id/name/type/paired/state/battery (lock pluginState changes compare equal); `SidebarSelectionPolicy` keeps valid selection and never reselects after initial; fixed 30 pt status slot in sidebar prevents list height changes on quick-action messages. Tests in `DevicePresentationTests`: projection equality after `peerLocked`/`lastLockResult` changes, selection preservation/stale merge/one-time initial, titlebar 52 pt contract.
- **macOS Lock sender:** `LockDevicePlugin.lockPeer` tries `kdeconnect.lock.request` body `{"setLocked": true}` first, then `sethu.sentinel.lock.request`, then `sethu.automation.event` (rule lock) on unsupported/failed send; logs via `os.Logger`; no immediate `lockResult:true` on send. `FindLockTests`: exact legacy packet/body, fallback + all channel errors surfaced, permission-required response publishes `.lockPermissionRequired`/`.lockResult(false)`/`.lockStateUpdated`, `LockActionFeedback.permissionRequiredMessage("CPH1933") == "Enable Lock Screen permission on CPH1933"`. Mac Debug click against installed phone (old build) sent legacy and surfaced lock failure; new Android permission event verified by unit tests.
- **Android Lock receiver:** `NetworkPacket.parse` accepts only explicit `kdeconnect.lock[.request]`; `SethuLockAccessibilityService` (`GLOBAL_ACTION_LOCK_SCREEN`, API 28+, no window content access, manifest BIND_ACCESSIBILITY_SERVICE + `res/xml/lock_accessibility_service.xml`) with `DevicePolicyManager.lockNow()` fallback; `executeRemoteLock` emits `isLocked:true, lockResult:true` on success or `isLocked:current, lockResult:false, lockError:"permission_required"`, logs, toast + notification with Open Sethu/Accessibility actions; Settings adds accessibility button and admin fallback label; snapshot adds `lockAccessibilityEnabled`. Tests: `LockSupportTest` channel choice/permission prompt/messages; `ProtocolUnitTest` legacy lock parse accept/reject.
- **Commands/results:** `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` → **263/263 PASS**; Android `:app:testDebugUnitTest` → **110/110 PASS**, `:app:lintRelease` → **0 errors** (170 warnings). Android device/emulator/ADB unavailable on host (`adb devices` empty; wireless connect refused), so live CPH1933 APK install/lock check not run.
- **Version:** macOS/Android/Windows 1.2.3 build 33 / versionCode 33; fingerprint `a7fbce94f6f3492a2281`.
- **Release workflow run `52888229814`:** all jobs (macOS, Android, Windows, publish) SUCCESS; Windows Core 40/40, preview + setup built, silent install/uninstall smoke passed; published release `v1.2.3`. Published assets: DMG 3,939,401 B SHA-256 `de30d3aa30135d970d4881e98399c38f81f8e5bbc96194947bd0556d69092d41`; APK 1,086,519 B SHA-256 `39a498907208ca83a939edff877a3a081b82b289362536e70ce7779e2d6c0ada`; preview 45,325,669 B SHA-256 `4734598c90033f1061b70592c1634af3b1ae2b89ee3826ae0e0e4d821e0cd73e`; setup 40,545,349 B SHA-256 `3ee16878135c8f4bc3a28e00d62a6bacc78339cd4053ac69e35c66244f27571d`.
- **Local release builds:** `./scripts/package-release.sh 1.2.3` DMG 3,876,844 B SHA-256 `9b98ef4e8eec71b03d3458c49c6c1c34fd466c2d2d1e98ab90c6f464111a0784`; `./scripts/build-android.sh 1.2.3` APK 1,086,519 B SHA-256 `5ae9c21840830a56976102e0d0259fb4c6e8137ddf67657ad55ab526fa637eda`; both version/build/fingerprint verified (`1.2.3`, 33, `a7fbce94f6f3492a2281`). Local `/Applications/Sethu.app` installed 1.2.3 (33); APK 1.2.3 copied to Downloads/Desktop and served on port 8000.

## v1.2.4 follow-up — Lock Device response-timeout fallback & isolated sidebar rendering (2026-12-31)

- **Live diagnosis:** current CPH1933 was offline/unreachable (`nc` 192.168.0.100:1716 timed out; `adb devices` empty; wireless ADB 5555 refused); Mac log after 1.2.3 had no successful lock response. Code audit found 1.2.3 returned as soon as `kdeconnect.lock.request` TLS write succeeded; older Android builds silently ignore that legacy packet and never received sentinel fallback, while old `lockResult:false` replies had no `lockError` so Mac showed only the generic error. `ContentView` also still observed full `model.devices` through detail/selection/status code, re-evaluating `NavigationSplitView` on lock updates.
- **Fix:** `LockDevicePlugin` waits up to `lockResponseTimeout` (default 1.5 s) for response counter increment before falling back legacy → sentinel → automation; timeout/all-channel failure and generic false reply map to exact `Enable Lock Screen permission on <device>` via `LockActionFeedback`. `AppModel.sidebarDevices` stored projection updated only on sidebar-visible changes; `ContentView` no longer reads `model.devices`; new `DetailRouterView` + `SidebarFooter` isolate detail/footer invalidation from the sidebar `List`; selection policy uses stored sidebar projection. 52 pt top band + `.clipped()` retained; no scroll container uses `.ignoresSafeArea`.
- **Tests:** `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` → **267/267 PASS** (new `testLockPeerWaitsForPeerResponseInsteadOfReturningEarly`, `testLockPeerFallsBackToSentinelWhenLegacyIsSilentlyIgnored`, `testLockPeerSurfacesNoResponseAfterAllFallbacks`, `testGenericLegacyFailureResponsePublishesPermissionMessage`). Android `:app:testDebugUnitTest` → **110/110 PASS**, `:app:lintRelease` → **0 errors**.
- **Version:** macOS 1.2.4 build 34 / Android 1.2.4 versionCode 34 / Windows 1.2.4.34; fingerprint `313083df49f912fa6dfd`.
- **Release workflow run `52907418178`:** all jobs (macOS, Android, Windows, publish) SUCCESS; Windows Core 40/40 + silent install/uninstall smoke passed; published `v1.2.4`. Published assets: DMG 3,936,375 B SHA-256 `1cbf913d183572e99bba6353c6a5ae3ed817d51d010b14d20a3b40210bff5e51`; APK 1,086,527 B SHA-256 `aea28eae54286dbbd492b96952f235e6157a80665fd405e7e993e792dc38990f`; preview 45,325,659 B SHA-256 `c55e9d93ae597c045168129f2361fdec4be5568cb9eeecf8242bec20431af3fe`; setup 40,545,508 B SHA-256 `acc575e9802ea63afccd3faa287cf94b3bcfcfbb2ee1ac09082e8ab3682b2f0a`.
- **Local builds:** `./scripts/package-release.sh 1.2.4` DMG 3,885,580 B SHA-256 `ec56753cfce813d3bde8e93ae98ca472df9d29b5dcb76b3e0a696807593e4c06`; `./scripts/build-android.sh 1.2.4` APK 1,086,527 B SHA-256 `fd00e2a9dd88c3d25e8c8b28c2e5fe2641fc412b6acba94c1fbb07e1336f892c`; fingerprint `313083df49f912fa6dfd`. Local `/Applications/Sethu.app` 1.2.4 (34); APK copied to Downloads/Desktop and served on :8000.

## v1.2.5 — compact native-safe macOS sidebar flow (2026-12-31)

- **macOS sidebar:** removed manual 52 pt `Color.clear` top spacer above `Devices`; `NavigationSplitView` native titlebar safe area now clears traffic lights/sidebar toggle (verified via Debug screenshot). Moved `Add device by IP`, `Manual endpoints`, status and discovery errors from fixed footer into scrollable sidebar `List` after `Shortcuts` as compact `SidebarAddDeviceSection` (5 pt internal spacing); removed Divider/fixed footer/blank status stack so manual endpoints are fully visible and scrollable with no bottom gap/clipping. Detail 52 pt titlebar guard unchanged; sidebar isolation/selection architecture retained.
- **Tests/build:** macOS **267/267** XCTest PASS; Android **110/110** JVM tests PASS (no Android source change), `lintRelease` 0 errors; Debug UI screenshot confirmed top/bottom flow.
- **Version:** macOS 1.2.5 build 35 / Android 1.2.5 versionCode 35 / Windows 1.2.5.35; fingerprint `d699c679b5a4ab2936ac`.
- **Release workflow run `52912331001`:** macOS, Android, Windows, publish jobs all SUCCESS; Windows Core 40/40 + silent installer smoke; published `v1.2.5`. Published assets: DMG 3,934,583 B SHA-256 `cd32a33ff3875a31bef24055a3ab6420bddc61ad1e0cbe7b96fbbc6056062c1b`; APK 1,086,507 B SHA-256 `8f3bf0767ec636818de832011134993307e46ab7877555293d0df44e48860980`; preview 45,325,661 B SHA-256 `225a42005aef7686bb6fc2cc379fa59303c0486871468dde5bb33c7e284577ce`; setup 40,546,465 B SHA-256 `6a92bab9857d3420c6c097f9ba58b21ca02e80d4f80e09bdf8724df8e9a61c15`.
- **Local builds:** DMG 3,884,662 B SHA-256 `462e06a80b7b0837c4fda6784e4ab77455d1d90cce7a0282392075346e31c648`; APK 1,086,507 B SHA-256 `ea919cc3ab7dff171fdeb3f8623103c931df81e5be4455df9c38771715f5d625`; fingerprint `d699c679b5a4ab2936ac`; local `/Applications/Sethu.app` 1.2.5 (35); APK copied/served.

## v1.2.6 — shortcuts moved to Help, sidebar flow tightened (2026-12-31)

- **macOS:** removed sidebar `Shortcuts` section and unused `shortcutRow` helper; Help → Shortcuts now owns Settings (⌘,), Refresh devices (⇧⌘R), Ping selected device (⇧⌘P), Ring/Lock quick-action and Send file/text shortcut guidance with icons. Sidebar goes Devices → Library → compact Add device by IP/Manual endpoints flow; native titlebar safe area retained.
- **Tests/build:** macOS **267/267** XCTest PASS; Android **110/110** JVM tests PASS (no Android source change), lintRelease 0 errors.
- **Version:** macOS 1.2.6 build 36 / Android 1.2.6 versionCode 36 / Windows 1.2.6.36; fingerprint `a7a165d52d38079ffb98`.
- **Release workflow run `52914040269`:** macOS, Android, Windows and publish jobs all SUCCESS; published `v1.2.6`. Published assets: DMG 3,927,580 B `b9668fe118b6ac2a96f29eea9992ef68d3574c1179349b06daadb050a00ed582`; APK 1,086,515 B `cd34e87c2291e09915ce01c3b3b72cbec7c2ce7d182feed6adfb3143a23d1849`; preview 45,325,660 B `d8cd8ba8a63ed6cf16468b832c4fd8c1dc9afc578e300b90ed4b0365cf2fe384`; setup 40,545,918 B `94b145796afaf4250c40c36a7ab318cac6c0efc13fdda6a8ed9b8db3cfefc5b1`. Local builds: DMG 3,882,922 B `26c58f5e88014d14af7dd5083b81207bc125cffea2188c713b0efc38dc900ced`; APK 1,086,515 B `98b5528fef20477c3d900e56b55f41534fab145b682a8d482e69a8b25a16880f`; fingerprint `a7a165d52d38079ffb98`; `/Applications/Sethu.app` 1.2.6 (36); APK copied/served.

## v1.3.0 — Android UI redesign from scratch (2026-12-31)

- **Android redesign:** new top app bar (brand mark, icon History/Refresh), 5-item icon bottom nav with active capsule + page transitions, theme-driven ink backdrop with accent glows, modern surfaces/radii/typography, hero page headers, gradient hero cards for Bridge/Send/Remote, restyled service tiles, switches, inputs and buttons. Added vector drawables ic_history, ic_refresh, ic_nav_bridge/drop/remote/feed/settings.
- **Verification:** Android Studio 2026.2 installed; built via project Gradle wrapper. `:app:testDebugUnitTest` **110/110 PASS**; `:app:lintDebug` **0 errors** (172 warnings); debug/release compile clean; APK versionName 1.3.0 versionCode 37. No emulator/ADB/device available on host for live screenshots.
- **Version:** macOS 1.3.0 build 37 / Android 1.3.0 versionCode 37 / Windows 1.3.0.37; fingerprint `cea0baf262fdd24270ca`.
- **Release workflow run `52916259431`:** macOS, Android, Windows, publish all SUCCESS; published `v1.3.0`. Published assets: DMG 3,927,579 B `128f133b1ccd95563b14e2cbc884399366456ec514136b1c50fb5f3e03224a1a`; APK 1,092,199 B `0b7dd11410589088a094e5c95e6a54bbb547c969c7bd3fc6ceca55c9771ac9b1`; preview 45,325,664 B `4ab4f3eea1ae78e15e574fc97fdef8b0be299f4ff46ee6e9be51675dac89d677`; setup 40,545,399 B `070da6a4c5d61e53bd3beabbb98c6b16a040497614acf3baff83ca4d75e1daac`. Local builds: DMG 3,882,931 B `a13ce420934fe72905a48c761bdf13ab5c87442876b85886eeafbf3cd635ded5`; APK 1,092,199 B `8bae9ffbe8be2208a56499431f7b042319145b7507edcbc33a4aa3f08a63e2a1`; fingerprint `cea0baf262fdd24270ca`; local app 1.3.0 (37).

## v1.3.1 — Android Light theme (2026-12-31)

- **Android:** added 8th theme `Light` / "Clean daylight clarity" palette (`#F4F6FB` bg, `#FFFFFF` card, `#D8E0EE` border, `#101828` text, `#5B677A` muted, `#2563EB` blue, `#DBEAFE` blueSoft, `#047857` green, `#DC2626` red, `#FEE2E2` redSoft, `#475467` secondary, `#4F46E5` accent2). `ThemeSupport.isLight`, `light`/`daylight` normalization; MainActivity sets light status/nav bar icons and daylight backdrop glows; theme swatch bordered.
- **Tests:** Android **110/110** JVM PASS (ThemeSupportTest updated to 8 themes, light contrast, light/daylight mapping), lint 0 errors; macOS 267/267 XCTest retained.
- **Version:** 1.3.1 build 38 / versionCode 38 / Windows 1.3.1.38; fingerprint `a05643fa2b614f8ec4c6`.
- **Release workflow run `52919770792`:** first Windows job hit flaky `NodeTests.ManualDiscoveryAutoConnectPairThenReconnectWithPin` failure; rerun `--failed` succeeded; macOS/Android/Windows/publish all SUCCESS and published `v1.3.1`. Assets: DMG 3,927,596 B `a4affb242586d9e33849d5715a54e005592af37bc302cb5b4c4dc8126b6fe07c`; APK 1,092,859 B `b106f32b07d3ef3f4113692d0857248e03fdadd2d8b8d3e5d58495eb7c455246`; preview 45,325,664 B `829c3b72cc825ff9e20ecc29b1ff4f1c5ac998d9ae81620ccfe4955036e05c37`; setup 40,545,400 B `81f886533bb1838e9866de182a6cd21bc87e890c5bfcfe16fd644a475a5bd768`. Local builds: DMG 3,882,918 B `491b44ffab4846633858847299f6d61b324ffd10b1ecca3b3264b4c4aa4c9f43`; APK 1,092,859 B `0018993c7ef072b8a6f7a340bc436e0ed76616f2e4f8799feca902841146f460`; fingerprint `a05643fa2b614f8ec4c6`; local app 1.3.1 (38).

## v1.3.2 — Light theme across macOS, Android and Windows (2026-12-31)

- **macOS Light:** added `AppearanceMode.light` ("Clean daylight clarity") to 8-theme catalogue; palette F4F6FB bg/FFFFFF surface/D8E0EE overlay/101828 text/5B677A muted/2563EB accent; colorScheme .light drives Aqua NSApp appearance; daylight backdrop gradient, white cards, light border/shadow, white-accent fallback to blue, light-aware sidebar/services/drop borders; normalize light/daylight -> .light.
- **Windows Light:** added Light to UserPreferences.Themes + normalize aliases; ThemeManager returns light resource set (WindowBg #F4F6FB, SidebarBg white 86%, CardBg white 90%, InsetBg #EEF2F8, Text #101828/#5B677A, borders #D8E0EE/#C3CEDF, blue accent/brand, light Fluent controls, BackdropGradient/Beam dynamic) and sets Avalonia ThemeVariant.Light; MainWindow root backdrop uses DynamicResource BackdropGradient; sidebar border/highlight text dynamic resources. App project `dotnet build` succeeded (0 errors, 1 existing warning).
- **Android:** keeps 1.3.1 Light theme; 110/110 JVM tests pass.
- **macOS tests:** 267/267 XCTest PASS including PersistenceTests Light assertions and normalization; Android lint 0 errors.
- **Version:** 1.3.2 build 39 / versionCode 39 / Windows 1.3.2.39; fingerprint `db1d213cb412dda84f1a`.
- **macOS live UI check:** temporarily selected Light in preferences on installed 1.3.2, captured `/tmp/sethu-mac-light.png` — white cards, ink text, `#2563EB` accents, daylight backdrop and readable switches verified; preferences restored afterward.
- **Windows tests:** local `dotnet test Sethu.Windows.Core.Tests` 40/40 PASS; App project built cleanly.
- **Release workflow run `52923143574`:** macOS, Android, Windows and publish all SUCCESS; published `v1.3.2`. Assets: DMG 3,928,531 B `1b00cf89fa1659ebccb4fd69325cb1ca4f01f538136b048b785439c38104f52e`; APK 1,092,863 B `acdc24cba47e0b32fccf3a98db50dea7032d0c14b6c4d3989b7429ddb3c5100e`; preview 45,325,662 B `3a56257d116826c2c74c899cc6216781bd8f14e215ac1ab84e00020de50210d8`; setup 40,545,299 B `a6ef8715213244664869876c08d852ebf27eda6d986503c153e2e1f54a50496a`. Local builds: DMG 3,883,634 B `1658e0075f7af3fa825f3204e6d9a3eb3bc06287c48adc61c65f4004459c880e`; APK 1,092,863 B `32e4246b67c72e7928e94d52cc76058dd7afddd41791c179fbae99ea836d5f14`; fingerprint `db1d213cb412dda84f1a`; local app 1.3.2 (39).

## v1.3.3 — Android UI polish: uniform buttons, permission toggles, trimmed copy, bottom bar (2026-12-31)

- **System Surfaces:** 2x2 grid fixed 48dp height/equal width/14dp radius; short labels via SystemSurfacesSupport.tileActionGridLabel (Push Clipboard, Step Away / Lock, Ring Mac, Open File Drop); selected gradient vs soft bordered tile; subtitle "Single-tap Quick Settings tile action."
- **Buttons/relay/drop:** button() default minHeight 48dp, padding 16/10, smooth corner 14dp; Drop Send text/link full width + Choose file/Send clipboard equal row; relay input LayoutParams(0,48dp,1f)+8dp margin, Save relay wrap-content minWidth 104dp. Verified compile/lint.
- **Permissions:** 8 switch rows with hairline dividers and exact requested titles/subtitles; styledSwitch tint; bindPermissionSwitch launches runtime permission/settings intents and refresh on ON_RESUME; refresh block updates checked=live snapshot state under updatingPermissionSwitches guard.
- **Copy:** Remote Sync single 2-line description; Help Remote Sync Relay card contains scripts/sethu-relay.py self-host guidance; Handoff/Pasteboard/Received copy trimmed; Received "Saved to Sethu Downloads" replaces raw path.
- **Bottom nav:** 72dp height, 8dp vertical padding, bottomMargin + navigationBars insets listener; Show Bottom Bar Labels toggle persisted in sethu_ui/show_bottom_bar_labels default true; applyBottomBarLabels hides labels and centers icons when off; Settings → Navigation card added.
- **Tests/build:** Android 111/111 JVM PASS (new quickSettingsGridLabelsAreUniformAndShort), lintDebug/lintRelease 0 errors (158 warnings); release APK versionName 1.3.3 versionCode 40; macOS 267/267, Windows 40/40 retained. No emulator/ADB available; compact/standard layout verified by fixed dimensions/weights + lint/build, not live screenshots.
- **Version:** 1.3.3 build 40 / versionCode 40 / Windows 1.3.3.40; fingerprint `5b2e30f56cc352760069`.
- **Release workflow run `52926910415`:** macOS, Android, Windows and publish all SUCCESS; published `v1.3.3`. Assets: DMG 3,929,396 B `503aac7eca67f752742bb3d28b683d396fd8cc22ce2bc0e6f96159e20fe8f8b2`; APK 1,095,043 B `80546eda9a1bf0f353b6f63ee3978eaac1ffc20aeef7ba7ad8eea355ba869438`; preview 45,325,659 B `8b20e17313bec4a4ac04a1308a194b7d46afcbaa8247ef46989f8da7deb2ca3f`; setup 40,545,844 B `a6f30751fdaff498c22dbfc8048edff06daaaf82b4edb02bba3465b60cc09c36`. Local builds: DMG 3,883,605 B `e2c193a0d4082315646680bc4f1d3afb6a16ac28ab5f1bb16c0a31647293ca20`; APK 1,095,043 B `0aff805aee07bd3ce896de33c5616b71ddd57078e3d75c974c9950472ef13635`; fingerprint `5b2e30f56cc352760069`; local app 1.3.3 (40).
