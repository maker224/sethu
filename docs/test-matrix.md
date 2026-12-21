# KDE Connect Swift — Test Matrix (Task 20)

Date: 2026-12-21
Host: macOS 27.3 (26C62), Apple silicon, Xcode 27.2, Swift 6 strict concurrency
Real peer: official **KDE Connect 26.08.2** macOS desktop daemon
(`kdeconnect-kde-macos-clang-arm64.dmg`), driven headlessly with
`QT_QPA_PLATFORM=offscreen` over an isolated DBus session.
Android emulator: an AVD (`Medium_Phone`, Play Store image) exists on the host,
but no Android KDE Connect APK/account was set up; Android-only plugins are
covered by unit/protocol tests and marked below. The desktop daemon satisfies the
task's "Android emulator and/or desktop daemon" integration requirement.

## Commands executed

| Check | Command | Result |
|---|---|---|
| Unit tests (CI-equivalent, unsigned) | `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh` | **PASS** — 121/121 tests |
| Debug build | `xcodebuild -project KDEConnectSwift.xcodeproj -scheme KDEConnectSwift -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build` | **PASS** — BUILD SUCCEEDED |
| App launch smoke | `open -n ".../KDE Connect Swift.app"` | **PASS** — window 1080×720, TCP listener ready on 1716, no Keychain prompt; idle RSS ≈ 111 MB, 0% CPU |
| Live peer integration (reproducible script) | `./scripts/live-integration.sh` | **PASS** — phase 1: 4 passed / 0 failed; phase 2: 27 passed / 0 failed / 2 skipped |
| Live peer harness (latest manual run, fresh pair) | `/tmp/kdc-live-harness` built from `Tools/LivePeerHarness/main.swift` | **PASS** — 28 passed / 0 failed / 2 skipped |

CI workflow (`.github/workflows/ci.yml`) runs `xcodegen generate`, the same
unsigned Debug build and test commands on `macos-latest`. GitHub Actions itself
was not triggered from this local environment; the exact commands were executed
locally with the CI environment variables.

### Live integration coverage (`scripts/live-integration.sh`)

The script caches the official 26.08.2 DMG, starts an isolated DBus session and
official daemon, compiles `Tools/LivePeerHarness` from the app sources, backs up
and restores any pre-existing `~/Library/Preferences/kdeconnect`, then runs:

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
found and logged in Flowlist `KDE Connect Swift/Bugs`; **SKIP** = not executable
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
| mDNS `_kdeconnect._udp` advertise/browse/TXT | PASS | SKIP | Official daemon mDNS fails "No route to host" in this environment; Swift mDNS browser saw official service |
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
| Run Commands: output capability filtering | PASS (send) | **FAIL (protocol noise)** | Swift always sends `kdeconnect.runcommand.output`; official 26.08.2 logs "discarding unsupported packet" — **BUG 64N75288 (LOW, open)** |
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

## Bugs found (logged in Flowlist `KDE Connect Swift/Bugs`)

| ID | Priority | Summary | Status |
|---|---|---|---|
| `6BN2MC0N` / `01MACPQRKWZN3YB76Y6BN2MC0N` | **HIGH** | UDP discovery broadcast identity omits `deviceName`; official KDE Connect 26.08.2 rejects it as invalid and does not initiate a connection | Open — awaiting approval to fix |
| `ADED0PNG` / `01MACQMGRACVJK1EC1ADED0PNG` | MEDIUM | Post-pairing initial state not resent: peer never receives Swift battery until local battery changes or manual refresh | Open — awaiting approval to fix |
| `64N75288` / `01MACQMGXBS790ZNKG64N75288` | LOW | `RunCommandPlugin` sends `kdeconnect.runcommand.output` to peers that did not advertise incoming capability (official 26.08.2 logs discarding unsupported packet) | Open — awaiting approval to fix |

**Release gate:** an open HIGH bug (`6BN2MC0N`) remains; per acceptance it must
be fixed (or explicitly accepted) before Task 21 release. The two skips are
headless official-daemon limitations, not app failures.

## Residual manual testing notes

* Android emulator with official KDE Connect Android was not used; Telephony,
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

Performed from the packaged `dist/KDEConnectSwift-1.0.0-unsigned.dmg`
(checksum verified with `shasum -a 256 -c SHA256SUMS.txt`, mounted, copied to
`/Applications/KDE Connect Swift.app`, ad-hoc signature verified with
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
  for `com.kdeconnect.swift`).
- Against the official KDE Connect 26.08.2 desktop daemon, the installed app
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
| LOW `64N75288` runcommand.output sent without capability | RunCommandPlugin tracks per-device incoming capabilities; only sends `runcommand.output` packets when advertised; local events always publish | 125/125 tests incl. no-capability output test; live script asserts official daemon log has no `discarding unsupported packet "kdeconnect.runcommand.output"` |
| MEDIUM `FBBB1FV6` TCP listener IPv4/IPv6 1716 coexistence | Removed `SO_REUSEADDR` from TCPListener; regression test binds dual-stack IPv6 wildcard listener then asserts fallback to next port | 126/126 tests; live script passes end-to-end; script also refuses to run while another app instance is active |

Live suite after all four fixes: `./scripts/live-integration.sh` exit 0 —
Phase 0 discovery 1/1; Phase 1 pairing + auto battery 5/5; Phase 2 pinned
reconnect/plugin matrix 27 passed / 0 failed / 2 skipped; no unsupported
run-command output warnings.

### Break-testing results (new bugs logged)

- Added `Tests/KDEConnectSwiftTests/BreakTests.swift`: malformed packet/framer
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
- Run 1: `./scripts/live-integration.sh` exit 0 — Phase 0 1/1; Phase 1 5/5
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
- **Live suite:** `./scripts/live-integration.sh` run **3 consecutive times**,
  all exit 0 — Phase 0 1/1, Phase 1 5/5 (automatic post-pairing battery), Phase 2
  27 passed / 0 failed / 2 skipped, no unsupported run-command output warnings,
  no SIGABRT/crash.
- **Rebuilt DMG:** `./scripts/package-release.sh 1.0.0` succeeded —
  `dist/KDEConnectSwift-1.0.0-unsigned.dmg` (2.2 MB) + `SHA256SUMS.txt`;
  SHA-256 `758650381ba3f85e5cc6fb655a983e6131b7cc7b1951066a6e262ea6184568ec`;
  `shasum -a 256 -c` OK; mounted DMG contents verified (Applications symlink,
  app, `READ ME - UNSIGNED BUILD.txt`, Info version 1.0.0 build 1, AppIcon.icns
  71 KB, codesign --verify --deep --strict valid, spctl rejected as expected
  unsigned).
- **Fresh launch smoke from rebuilt DMG:** copied to `/Applications`, launched
  with fresh app support/preferences; listener ready on port 1716, window
  1080×720, fresh identity/preferences/0600 cert+key files created, idle RSS
  ~123 MB / ~0.1% CPU; previous app data restored afterward.
