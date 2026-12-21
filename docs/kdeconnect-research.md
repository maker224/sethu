# KDE Connect Research — Protocol, Features, and macOS Swift Plan

Research date: 2026-12-21. Sources: KDE Connect UserBase wiki, KDE Community wiki,
`kdeconnect-meta` protocol reference (protocol v8), `kdeconnect-kde` plugin sources and
plugin metadata, `kdeconnect-ios` README, and `kdeconnect-android` network packet notes.

## 1. What KDE Connect is

- Open-source multi-platform device integration project (since 2013): phones, tablets,
  and computers talk peer-to-peer over the local network (LAN), Bluetooth (Android/C++
  only), or loopback.
- Official implementations:
  - Desktop: `kdeconnect-kde` (C++/Qt, Linux/Windows; macOS build possible via Craft).
  - Android: `kdeconnect-android` (Kotlin/Java).
  - Apple: `kdeconnect-ios` (Swift + ObjC, iOS 14+ / macOS 13+).
  - Independent: GSConnect (GNOME Shell), Valent (GNOME), `kdeconnect-proto` (Rust),
    and other third-party clients.
- Architecture in official desktop app: UI-agnostic core library exposing DBus
  interfaces; four blocks: **LinkProviders** (discovery + transport), **Devices**
  (abstraction over a link), **NetworkPackets** (JSON messages), **Plugins** (features
  exchanging packets).
- Everything is sent over TLS. Plugins can be enabled/disabled per device.

## 2. Protocol fundamentals (version 8)

### 2.1 Packets

- Newline-delimited UTF-8 JSON strings, sent sequentially on one TCP stream.
- Shape:

```json
{
  "id": 0,
  "type": "kdeconnect.<plugin>.<action>",
  "body": { },
  "payloadSize": 882,
  "payloadTransferInfo": { "port": 1739 }
}
```

- `id` is deprecated (populate with 0, do not rely on it).
- `type` pattern: `kdeconnect.<plugin>` or `kdeconnect.<plugin>.<action>`.
- `body`: plugin-defined object; packet handling must be idempotent (no delivery
  guarantees).
- Binary payloads: presence of `payloadSize` (bytes; `-1` = indefinite stream, unused)
  and `payloadTransferInfo` (LAN link: `{"port": <tcp port>}` for a separate payload
  socket). File transfers use a side-channel TCP socket advertised in
  `payloadTransferInfo.port` (range 1739-1764 by convention).

### 2.2 Discovery

- **UDP broadcast** on port 1716. Identity broadcast packet contains `deviceId`,
  `protocolVersion` (8), `tcpPort` (usually 1716). On receipt, connect via TCP to sender
  IP at `tcpPort`.
- **mDNS/Bonjour**: advertise `_kdeconnect._udp` service named after device ID, TXT
  records `id=<deviceId>` and `protocol=8`; browse the same service type. For
  compatibility with v7 peers, many implementations send a UDP trigger rather than
  connecting directly from mDNS.
- **Bluetooth** (not planned for this macOS app): RFCOMM with service UUID
  `185f3df4-3268-4e3f-9fca-d4d5059915bd`; Bluetooth-paired devices then show up as
  KDE Connect devices.
- **Manual add by IP** supported (`customDevices` config / "Add devices by IP" on
  Android) for VPNs or networks blocking broadcasts.
- Ports: dynamic range 1714-1764 for TCP and UDP; 1716 is the standard default.

### 2.3 Connection and TLS upgrade

1. Device A discovers B and opens an unencrypted TCP connection to B's `tcpPort`.
2. A sends `kdeconnect.identity` with its own `deviceId` + `protocolVersion` and
   `targetDeviceId` + `targetProtocolVersion` referring to B.
3. B verifies the target fields match itself, else aborts.
4. Both ends upgrade to TLS; **B acts as TLS client, A as TLS server** (the device that
   accepted the TCP connection is the TLS server). Certificates are self-signed X.509
   with CN = deviceId. If already paired, only accept the stored certificate (pinning);
   if not paired, accept any certificate (TOFU).
5. Over TLS both send `kdeconnect.identity` with `deviceName`, `deviceType`
   (`desktop|laptop|phone|tablet|tv`), `incomingCapabilities`, `outgoingCapabilities`,
   `protocolVersion`. If deviceId/protocolVersion differs from pre-TLS identity, abort.
6. After that packets flow; for unpaired devices, every packet except
   `kdeconnect.pair` must be discarded.

Identity constraints: deviceId 32-38 chars (`[A-Za-z0-9_-]`, generate UUIDv4 without
hyphens), deviceName 1-32 chars without punctuation `"',;:.!?()[]<>`, protocolVersion 8.

### 2.4 Pairing

- Either device sends `kdeconnect.pair` `{ "pair": true, "timestamp": <unix seconds> }`.
- Receiver discards if timestamp differs by more than 30 minutes (30 min per protocol
  reference; some implementations use shorter request timeouts, convention 30 s).
- Receiver prompts user to accept/reject; replies `{ "pair": true }` or
  `{ "pair": false }`.
- Verification code (protocol v8, confirmed from official Android `PairingHandler.kt`
  and desktop `pairinghandler.cpp`): take both certificates' public keys as DER
  SubjectPublicKeyInfo (`PublicKey.getEncoded()` / `publicKey().toDer()`), sort them by
  unsigned byte comparison **larger first** (`if a < b swap`), append the pairing
  timestamp as decimal ASCII, SHA-256 the result, take the first 8 hex characters and
  uppercase them. v7 compatibility omits the timestamp. Shown on both devices for
  out-of-band comparison.
- On accept both sides store the peer TLS certificate; unpair = send `pair: false`.
- Certificate pinning on every later connection detects MITM.

## 3. Feature / plugin catalogue

All plugin packet types and fields from the `kdeconnect-meta` protocol reference and
`kdeconnect-kde` plugin metadata. "Mac side" = what a native macOS Swift app can
realistically implement (see section 4 for constraints).

### 3.1 Core / system features

| Feature | Plugin / packet types | Behaviour | Mac side |
|---|---|---|---|
| Identity + pairing | `kdeconnect.identity`, `kdeconnect.pair` | Discovery, TLS, pairing, verification code, unpair | Full |
| Device list | — | Show discovered/paired devices, name, type, online state | Full |
| Battery monitor | `kdeconnect.battery`, `kdeconnect.battery.request` (`currentCharge`, `isCharging`, `thresholdEvent`) | Share/show battery status and charging state | Full (phone battery on Mac; Mac battery reported to peers) |
| Connectivity report | `kdeconnect.connectivity_report`, `kdeconnect.connectivity_report.request` (`signalStrengths`: networkType, signalStrength, name, slot) | Show phone signal/carrier strength | Full (display) |
| Clipboard sync | `kdeconnect.clipboard`, `kdeconnect.clipboard.connect` (`content`, `timestamp`) | Text clipboard sharing both ways (no images) | Full (NSPasteboard polling) |
| Share & receive | `kdeconnect.share.request` (`filename`, `text`, `url`, `creationTime`, `lastModified`, `open`, `numberOfFiles`, `totalPayloadSize`), `kdeconnect.share.request.update` | Send/receive files (payload side channel), URLs, plain text; progress updates | Full |
| Notifications | `kdeconnect.notification` (`id`, `isCancel`, `isClearable`, `onlyOnce`, `silent`, `time`, `appName`, `ticker`, `title`, `text`, `groupName`, `payloadHash`, `conversation`, `actions`, `requestReplyId`), `kdeconnect.notification.action`, `kdeconnect.notification.reply`, `kdeconnect.notification.request` (`request`, `cancel`) | Mirror phone notifications to Mac, dismiss/cancel, reply inline, request notification list | Full receive/reply; send Mac notifications via UserNotifications/NSUserNotification bridge (needs helper or Notification Center interception; limited) |
| Ping | `kdeconnect.ping` (`message`) | Send ping -> notification on peer; customizable message | Full |
| Find my phone | `kdeconnect.findmyphone.request` | Make phone ring at max volume | Full (send request) |
| Find this device | `kdeconnect.findthisdevice` | Peer makes this Mac ring/play alarm | Full (play sound/alert) |
| Run commands (remote) | `kdeconnect.runcommand` (`commandList` JSON), `kdeconnect.runcommand.request` (`key`, `requestCommandList`), `kdeconnect.runcommand.output` (`id`, `command`, `stdout`, `stderr`, `exitCode`, `success`) | Peer triggers predefined commands on this device; here commands defined locally with explicit allowlist | Full with local allowlist |
| Remote commands (send) | `kdeconnect.remotecommands` | Send trigger to run a command predefined on the remote | Full |
| System volume (receive) | `kdeconnect.systemvolume`, `kdeconnect.systemvolume.request` (`sinkList`, `name`, `enabled`, `muted`, `volume`, `maxVolume`) | Control this Mac's volume/mute from phone | Full via CoreAudio |
| Remote volume (send) | `kdeconnect.remotesystemvolume` | Control peer's volume from Mac | Full |
| MPRIS control receiver | `kdeconnect.mpris`, `kdeconnect.mpris.request` (`playerList`, `player`, `canPause/Play/Stop/GoNext/GoPrevious/FastForward/Rewind/Seek`, `isPlaying`, `loopStatus`, `shuffle`, `pos`, `volume`, `albumArtUrl`, actions) | Remote control this Mac's media players from phone | Partial/full via MediaRemote private framework or AppleScript bridges (Music/Spotify); `nowplaying` via MediaRemote |
| MPRIS remote | `kdeconnect.mpris.request` | Mac controls peer media player, shows now playing + album art | Full (send requests) |
| Pause media during calls | `kdeconnect.pausemusic` | Pause local media when phone rings/in call | Full via telephony events + media pause |
| Remote input / Mousepad | `kdeconnect.mousepad.request`, `kdeconnect.mousepad.echo`, `kdeconnect.mousepad.keyboardstate` (`dx`, `dy`, `singleclick`, `doubleclick`, `middleclick`, `rightclick`, `singlehold`, `singlerelease`, `key`, `specialKey`, modifiers) | Phone as touchpad + keyboard for Mac | Full via CGEvent (Accessibility permission) |
| Remote keyboard (send) | `kdeconnect.remotekeyboard` | Mac keyboard controls peer | Full (send key events) |
| Remote mouse (send) | `kdeconnect.remotecontrol` | Mac mouse controls peer | Full |
| Presenter | `kdeconnect.presenter` (`dx`, `dy`, `stop`) | Phone as laser pointer / slide remote | Full (overlay pointer + arrow keys) |
| Digitizer / drawing tablet | `kdeconnect.digitizer.session`, `kdeconnect.digitizer` (`active`, `touching`, `tool`, `x`, `y`, `pressure`, width/height/resolution) | Phone/tablet as pressure-sensitive drawing tablet | Optional (CGEvent mouse events with pressure ignored; low priority) |
| Telephony | `kdeconnect.telephony` (`event`: ringing/missedCall/talking, `contactName`, `phoneNumber`, `phoneThumbnail`, `isCancel`), `kdeconnect.telephony.request_mute` | Incoming/missed call notifications, mute ring | Full notification display; mute request optional |
| SMS | `kdeconnect.sms.messages`, `kdeconnect.sms.request`, `kdeconnect.sms.request_conversation`, `kdeconnect.sms.request_conversations`, `kdeconnect.sms.request_attachment`, `kdeconnect.sms.attachment_file` | Read/send SMS/MMS conversations via phone | Possible as a messaging UI over phone bridge; no local SMS on Mac. Implement conversations UI (medium priority) |
| Contacts | `kdeconnect.contacts.request_all_uids_timestamps`, `kdeconnect.contacts.request_vcards_by_uid`, `kdeconnect.contacts.response_uids_timestamps`, `kdeconnect.contacts.response_vcards` (vCard payloads) | Sync contacts from phone, resolve caller/message names | Full (store locally, map phone numbers) |
| SFTP file browser | `kdeconnect.sftp`, `kdeconnect.sftp.request` (`ip`, `port`, `user`, `password`, `path`, `multiPaths`, `pathNames`, `errorMessage`) | Browse phone filesystem over SFTP | Full: open `sftp://` URL in Finder/FileZilla or implement minimal SFTP client; at minimum reveal credentials/launch external client |
| Lock device | `kdeconnect.lock`, `kdeconnect.lock.request` (`requestLocked`, `setLocked`, `isLocked`) | Lock/unlock peer, report lock state | Full (send lock; local lock via CGEvent/lock screen) |
| Screensaver inhibit | plugin (no packet types in schema) | Keep Mac awake while phone connected | Full via IOPM/NSProcessInfo activity |
| Share input devices | `shareinputdevices` / `shareinputdevicesremote` | Share mouse/keyboard across devices (barrier-like) | Out of scope/low priority for v1 |
| Virtual monitor | `kdeconnect.virtualmonitor` | Use tablet as virtual display | Out of scope (macOS virtual display APIs complex) |
| ModemManager telephony | `mmtelephony` | Linux ModemManager calls | Not applicable to Mac |

### 3.2 Platform limitations to document in-app

- **iOS**: cannot read other apps' notifications, no background daemon, SMS not
  available; some plugins one-way only.
- **macOS**: sandboxed App Store apps have limited notification-center access; the app
  will be distributed directly (DMG) to allow Accessibility (remote input), Apple Events
  (media control), and local network permissions. Notification sending from Mac may use
  a small helper or poll Notification Center DB with Full Disk Access as optional
  enhancement; receiving/mirroring phone notifications is fully supported.
- **Android 10+**: clipboard reads restricted (user-triggered sync); Android 15+ hides
  sensitive notification content unless permission granted.

## 4. Proposed Swift architecture

- **App shell**: SwiftUI multiplatform target (macOS 14+ first) with `MenuBarExtra` +
  main window; AppKit bridges for NSStatusItem, NSPasteboard, NSWorkspace, window
  management, CGEvent, CoreAudio, IOKit power assertions.
- **Modules (SwiftPM local packages or groups):**
  - `KDCProtocol`: packet codec (Codable + raw body), types, capabilities, constants.
  - `KDCCrypto`: device identity (UUID deviceId), self-signed X.509 cert generation (CN =
    deviceId) via Security/OpenSSL-free APIs, pairing verification hash, certificate
    pinning store.
  - `KDCTransport`: `NWListener`/`NWConnection` TLS with custom cert verification
    (SecTrustEvaluate + pin check), newline frame reader/writer, payload side-channel
    TCP server/client with progress.
  - `KDCDiscovery`: UDP broadcast/listener (Network framework or BSD sockets with
    broadcast), mDNS `NWBrowser`/`NWListener` with `_kdeconnect._udp` service + TXT
    records, manual IP list.
  - `KDCDevice`: device registry, link state machine (discovered → connecting →
    connected → paired), reconnect/backoff, capability negotiation, unpair.
  - `KDCPlugins`: plugin protocol (`incomingPacketTypes`, `outgoingPacketTypes`,
    `handlePacket`, `onDeviceConnected`), registry, per-device enable/disable config.
    Plugins: Ping, Battery, Clipboard, Connectivity, Share, Notifications, FindMyPhone,
    FindThisDevice, RunCommand, RemoteCommands, SystemVolume, RemoteSystemVolume,
    MprisControl, MprisRemote, PauseMusic, Mousepad, RemoteKeyboard, RemoteControl,
    Presenter, Digitizer, Telephony, Sms, Contacts, Sftp, Lock, ScreensaverInhibit.
  - `KDCUI`: device list, pairing flow (verification code comparison, accept/reject),
    device detail panels per plugin, transfers view, notifications view, command editor,
    settings.
- **Persistence**: JSON config in `~/Library/Application Support/KDE Connect Swift/`
  (devices, trusted certs base64, plugin settings, commands allowlist, download dir);
  certificates private key in Keychain or file with 0600 permissions.
- **Task 4 implementation notes (`Sources/KDCDiscovery`)**: BSD UDP socket on 1716
  (SO_REUSEADDR + SO_REUSEPORT + SO_BROADCAST) broadcasts to 255.255.255.255 and every
  IPv4 interface's directed broadcast address; listens for identity datagrams and
  ignores own deviceId. DNS-SD via `dns_sd` C API registers `_kdeconnect._udp` with
  service name = deviceId and length-prefixed TXT `id=...`, `protocol=8`, and browses
  the same service type (mDNS find triggers a UDP broadcast for v7 compatibility).
  `NWListener` binds TCP 1716 with fallback through 1764; `NWPathMonitor` triggers
  re-broadcast on network changes; manual add-by-IP parses IPv4/IPv6/host[:port],
  sends a unicast UDP identity trigger and probes TCP reachability; stale devices are
  pruned after 180 s. Discovery events are exposed as an `AsyncStream`.
- **Task 21 implementation notes (packaging & release)**:
  - App icon finalized: `scripts/make-app-icon.py` generates a 2048 px master
    (gradient squircle + white phone/signal arcs) downsampled to all macOS
    AppIcon slots in `Resources/Assets.xcassets/AppIcon.appiconset`
    (`16x16`–`512x512@2x`, 10 PNGs + `Contents.json`).
  - Versioning/metadata: `project.yml`/`Info.plist` now version `1.0.0` (build 1)
    using `$(MARKETING_VERSION)`/`$(CURRENT_PROJECT_VERSION)`, plus
    `NSHumanReadableCopyright`, `NSAppleEventsUsageDescription` (Music/Spotify),
    and `NSDownloadsFolderUsageDescription` (incoming files). Verified built app
    Info.plist + compiled `AppIcon.icns`/`Assets.car`.
  - Packaging: `scripts/package-release.sh` regenerates the project, builds
    Release with `MARKETING_VERSION`, verifies version, signs with Developer ID +
    hardened runtime if `SIGN_IDENTITY`/`TEAM_ID` are available (otherwise
    ad-hoc signs for local execution), stages app + `/Applications` symlink,
    adds a clearly labeled `READ ME - UNSIGNED BUILD.txt`, creates UDZO DMG
    (`KDEConnectSwift-1.0.0-unsigned.dmg` when no Developer ID), signs/notarizes/
    staples when `NOTARY_PROFILE` is set, and writes `dist/SHA256SUMS.txt`.
  - GitHub automation: `.github/workflows/release.yml` triggers on `v*` tags (or
    manual dispatch); imports optional Developer ID cert/notary secrets, calls
    the package script, uploads `dist/*` artifact, and creates/updates the GitHub
    Release via `gh`. No remote exists in this checkout, so no push/tag/public
    release was performed (needs maintainer-confirmed remote + bug gate).
  - Docs: rewrote `README.md` (features, requirements, install, unsigned
    Gatekeeper instructions, permissions, pairing/use, platform/plugin notes,
    known issues, build/test/package commands, release workflow secrets, layout),
    added `CHANGELOG.md` and `docs/release-notes.md`; appended fresh-install
    verification to `docs/test-matrix.md`. Local unsigned artifact:
    `dist/KDEConnectSwift-1.0.0-unsigned.dmg` (2.2 MB, SHA-256
    `294cac107b9a201cb762aeff9b93126da9858ca647299d070e88fe61e42ad4b8`).
  - Fresh-install test from DMG: checksum verified, mounted, copied to
    `/Applications/KDE Connect Swift.app`, `codesign --verify --deep --strict`
    passed (`spctl` rejected as expected unsigned/not notarized). With fresh app
    support/preferences, app generated identity/cert/preferences, showed
    Onboarding (Local Network running on 1717, Accessibility required, Notification
    permission Not requested, LAN IP + device ID), clicking Request Permission
    produced the macOS notification permission prompt. Against official KDE
    Connect 26.08.2 desktop daemon, the installed app discovered/connected,
    showed pairing sheet code `63AD C09C` matching official verificationKey,
    accepted via Return, became Paired, official `isPaired=true`, paired store
    written, battery 98% shown. Encountered TCP listener IPv4/IPv6 coexistence
    race (logged as Medium bug FBBB1FV6); second launch picked 1717. App support/
    prefs restored afterward. 121/121 unit tests still pass; Debug build OK.
  - Open bugs after Task 21: HIGH 6BN2MC0N (UDP broadcast missing deviceName;
    blocks official-initiated discovery/public release gate), MEDIUM ADED0PNG
    (post-pairing initial state/battery resend), LOW 64N75288 (runcommand.output
    capability), MEDIUM FBBB1FV6 (TCP listener IPv4 1716 coexistence).
- **Task 20 implementation notes (thorough testing)**:
  - Live integration harness `Tools/LivePeerHarness/main.swift` + reproducible
    `scripts/live-integration.sh` (downloads/caches official KDE Connect 26.08.2
    macOS DMG, starts isolated DBus session + headless official daemon with
    `QT_QPA_PLATFORM=offscreen`, compiles harness against app sources, backs up
    and restores `~/Library/Preferences/kdeconnect`, runs fresh-pairing and
    pinned-reconnect phases, cleans temp/download artifacts). Phase 1: 4/4
    passed; phase 2: 27 passed / 0 failed / 2 skipped (official headless DBus
    clipboard and offscreen QClipboard limitations). Manual matrix:
    `docs/test-matrix.md`. Unit tests: 121/121 pass locally with CI-equivalent
    `CODE_SIGNING_ALLOWED=NO ./scripts/test.sh`.
  - Protocol finding confirmed live: official KDE Connect 26.08.2
    `core/deviceinfo.h isValidIdentityPacket` requires a non-empty filtered
    `deviceName` in `kdeconnect.identity` packets, including UDP broadcasts;
    the protocol reference's minimal broadcast example (deviceId,
    protocolVersion, tcpPort) is rejected by current Qt desktop as "Invalid
    identity packet received" unless `deviceName` is present. Our own decoder
    ignores extra fields, so official broadcasts are accepted, but Swift's
    broadcast needs deviceName/deviceType to be discoverable by official peers
    (bug 6BN2MC0N). Also confirmed live: official desktop `runcommand` plugin
    executes commands via `/bin/sh -c` but does not stream `runcommand.output`
    packets back and discards them if received; official `remotecommands`
    consumes Swift's command list and `triggerCommand` works; official macOS
    headless clipboard DBus is broken/offscreen and not usable for automated
    clipboard interop.
  - Live tests found three bugs logged in Flowlist `KDE Connect Swift/Bugs`:
    HIGH 6BN2MC0N (UDP broadcast missing deviceName), MEDIUM ADED0PNG
    (post-pairing initial plugin state not resent; battery stays -1 on peer
    until forced refresh), LOW 64N75288 (runcommand.output sent to peers that
    did not advertise capability). Not fixed in Task 20 per workflow rules.
  - App smoke: build succeeds; window 1080×720, TCP listener ready no Keychain
    prompt; idle RSS ~111 MB, 0% CPU. Android emulator not used; desktop daemon
    interop covered ping, battery, share (file/text/URL), run commands,
    notifications, MPRIS, system volume, remote keyboard, pairing/pinned
    reconnect/unpair.
- **Task 19 implementation notes (persistence & preferences)**: new
  `Sources/KDCAppSupport/ConfigSupport.swift` (`KDCAppSupport` source path in
  `project.yml`) provides:
  - `KeychainSecretStore` (generic-password items, service
    `com.kdeconnect.swift.identity`, non-interactive Keychain access),
    `FileSecretStore` (0600 files under Application Support, 0700 dir),
    `UnavailableSecretStore`, and `BoundedSecretStore` (runs Keychain operations
    on a serial background queue with a 0.75 s deadline so a locked/wedged
    Keychain or ad-hoc signed dev build never blocks app startup; timeout falls
    back to files).
  - Versioned `PreferencesStore` (`preferences.json`, `schemaVersion: 1`,
    0600/0700) with `AppPreferences` (download folder, appearance
    system/light/dark), migration from pre-versioned JSON and legacy
    `UserDefaults` key `kdc.downloadDirectory`, and corrupt-file preservation
    (`*.corrupt-<timestamp>-<token>` backup, safe defaults).
  - `LaunchAtLoginManager` + `LaunchAtLoginBackend` with
    `SMAppServiceBackend` (`SMAppService.mainApp.register()/unregister()/status`)
    and injectable mock backend for tests.
  `CertificateStore` now stores the device certificate/private key in Keychain
  first (0600 file fallback), migrates legacy `device-cert.der`/`device-key.der`
  files to Keychain (or fallback), validates CN/key-SPKI match, regenerates
  expired certificates, and supports delete. It never logs key material.
  `IdentityStore`, `PairedDeviceStore`, `PluginSettingsStore`, `RunCommandStore`
  and `ContactsStore` recover from corrupt JSON by moving the damaged file to a
  `.corrupt-*` backup and continuing with safe defaults; stores gained
  `removeAll()` and manager/plugins gained `unpairAll()`, `updateLocalIdentity`,
  `RunCommandPlugin.clearLocalCommands()`, `ContactsPlugin.clearContacts()`.
  Settings UI now edits this Mac's device name/type (persisted via
  `IdentityStore` + `DeviceManager.updateLocalIdentity`), appearance (applied via
  `.preferredColorScheme`), incoming folder, launch at login, storage summary,
  and danger zone (Unpair All / Reset All Data with confirmation dialogs).
  `AppModel` loads/saves `preferences.json` at startup and wires settings actions;
  reset clears paired trust, plugin settings, command allowlist, contacts, SMS
  attachments, preferences, and legacy download-folder defaults. Tests:
  `PersistenceTests` (preferences round-trip/migration/corrupt recovery, 0600
  file secret store, Keychain primary/fallback/legacy migration, corrupt-file
  recovery across stores, simulated restart preserving identity/trust/pinned
  certs/plugin settings/commands/download folder/contacts, bounded Keychain
  timeout fallback, launch-at-login toggle/persistence/failure via mock backend);
  121/121 tests pass.
- **Task 18 implementation notes (SwiftUI UI)**: `ContentView` uses
  NavigationSplitView with a sidebar of managed devices (icon/type, paired lock,
  connection state, battery), Library entries (Transfers, Settings, Permissions &
  Onboarding, Help), and manual add-by-IP at the bottom; a `.sheet(item:)`
  `PairingSheet` shows the verification code with Accept/Reject (incoming) or
  Cancel (outgoing). `DeviceDetailView` shows the device header (id, address, state,
  battery, connectivity, lock, call state), Connection buttons (Connect/Pair/Unpair/
  refresh peer state), Quick Actions (ping message field + Ping ⇧⌘P, Find Phone, Lock
  Device, Mute Ringer, Send Test Notification), per-device plugin toggles (with
  unsupported indicators), and panels: Share (text/URL/file picker, transfer rows
  with progress/cancel/open/reveal), Notifications (feed, actions, inline reply,
  dismiss, test notification), Remote Media (player list, now playing, transport,
  volume), Remote Volume (sink sliders/mute), SMS (conversation list, thread,
  attachments download, compose), Contacts, Run Commands (local allowlist editor +
  remote command runner + output), SFTP (request/open/path buttons/error), Remote
  Input (Accessibility status, presenter/digitizer/keyboard/ring indicators).
  `TransfersView`, `SettingsView` (incoming file folder chooser persisted in
  UserDefaults → SharePlugin.setDestinationDirectory; launch at login via
  SMAppService; device info/service status), `OnboardingView` (Local Network,
  Accessibility, Notifications status/buttons, LAN IP helper), `HelpView`, and a
  rich `MenuBarExtra` (device submenus with Ping/Find Phone/Pair/Unpair + battery).
  `AppModel` wraps all manager/plugin actions asynchronously and tracks pairing,
  plugin settings, local commands, permissions, and settings. SwiftUI preview with
  mock devices included. Build succeeds, app launches/renders main window;
  deterministic unit tests still 114/114.
- **Task 17 implementation notes (`ScreensaverInhibitPlugin.swift`) + evaluation**:
  `SystemPowerAssertionManager` acquires an IOPMAssertion `NoDisplaySleep`
  (`kIOPMAssertionTypeNoDisplaySleep`) and falls back to ProcessInfo activity
  (`idleDisplaySleepDisabled`/`idleSystemSleepDisabled`) if assertion creation fails;
  acquire/release are idempotent/thread-safe. `ScreensaverInhibitPlugin` is a
  local-only plugin (empty packet capability descriptor, so it never claims wire
  capabilities): it acquires a single assertion when the first device connects and
  releases it when the last device disconnects or the plugin deactivates; AppModel
  registers it. **Evaluation decisions**: (1) Share input devices
  (`shareinputdevices`/`shareinputdevicesremote`): official desktop plugin is
  experimental/disabled by default and the protocol reference has no packet schema;
  true cross-device input sharing requires cursor handoff/capture state machines,
  Accessibility grants on both ends and a new protocol; deferred/out of scope for v1,
  no capabilities advertised. (2) Virtual monitor (`virtualmonitor`): macOS has no
  public API to create a virtual display (CGVirtualDisplay/CoreDisplay are private
  and unstable; ScreenCaptureKit does not create displays); unsupported/out of scope,
  no capability advertised. (3) ModemManager telephony (`mmtelephony`): Linux
  ModemManager-specific, not applicable on macOS; no capability advertised.
  Capability audit: every registered wire plugin advertises only packet types it
  actually handles/sends; ScreensaverInhibitPlugin advertises none.
- **Task 16 implementation notes (`SFTPPlugin.swift`)**: `SFTPConnectionInfo` parses
  `kdeconnect.sftp` details (ip, port, user, password, path, multiPaths, pathNames,
  errorMessage) and builds a percent-encoded `sftp://` URL. `SFTPPlugin` sends
  `kdeconnect.sftp.request {startBrowsing:true}` on connect when supported, keeps
  one-time credentials in memory only (never persisted/logged; cleared on disconnect
  and deactivate), publishes non-credential availability/error events
  (`sftpConnectionUpdated`, `pluginError`) and state (`sftpAvailable`,
  `sftpErrorMessage`), and opens the URL via an injectable `SFTPOpening`
  (`SystemSFTPOpener` uses `NSWorkspace.shared.open`, delegating to the default SFTP
  handler such as FileZilla/Cyberduck; failure shows guidance). Evaluation: macOS has
  no public SFTP client API and Finder does not natively mount sftp:// (SMB/AFP/NFS/
  WebDAV only), so an in-app SFTP browser is deferred (would need libssh2 or a
  third-party package); UI can also show the connection details from the plugin.
  AppModel registers the plugin.
- **Task 15 implementation notes (`TelephonyPlugin.swift`, `SMSPlugin.swift`,
  `ContactsPlugin.swift`)**: `TelephonyEvent` parses `kdeconnect.telephony` events;
  `TelephonyPlugin` publishes `telephonyEventReceived`, presents incoming/missed/
  talking/sms call notifications via the injectable presenter, dismisses active call
  notifications on `isCancel`, and sends `telephony.request_mute` (PauseMusicPlugin
  separately receives the same telephony packets via routing). SMS models cover
  addresses, attachments, messages (packetBody round-trip) and conversations grouped
  by thread sorted by latest message; `SMSPlugin` handles `sms.messages` merging,
  request_conversations/request_conversation/request_attachment, `sms.request`
  sending (addresses, messageBody, subID, version, attachments with
  `base64EncodedFile`), and `sms.attachment_file` payload downloads with sanitized
  filenames/atomic writes. `VCardContact` parses vCards (CRLF/folding, FN/N fallback,
  TEL, EMAIL, UID, X-KDECONNECT-TIMESTAMP, escaped chars) with normalized phone
  matching; `ContactsStore` persists `contacts.json` (0600/0700); `ContactsPlugin`
  requests UID/timestamp lists, diffs against cached timestamps, requests only
  changed/new vCards, caches and resolves contact names, and reports a clear
  `pluginError` event when the peer lacks capability/permission. AppModel registers
  all three plugins.
- **Task 14 implementation notes (`RemoteInputModels.swift`, `MousepadPlugin.swift`,
  `PresenterPlugin.swift`, `DigitizerPlugin.swift`)**: injectable
  `RemoteInputInjecting` abstraction (`SystemRemoteInputInjector` uses CGEvent + 
  AXIsProcessTrusted: relative pointer moves, scroll, left/right/middle clicks with
  double-click state, primary hold/release, unicode key typing via
  `keyboardSetUnicodeString`, protocol specialKey 1...32 -> macOS virtual keycodes
  including arrows/PageUp/PageDown/F5/Escape for presenter slides, digitizer
  absolute mapping with down/drag/up and a click-through transparent NSWindow laser
  dot overlay). `MousepadPlugin` handles `mousepad.request` (clamped/scaled deltas,
  click/hold flags, key/specialKey with modifiers, `mousepad.echo {isAck:true}` when
  sendAck, `mousepad.keyboardstate`) and exposes outgoing remote keyboard/mouse
  helpers. `PresenterPlugin` maps `kdeconnect.presenter` dx/dy to normalized 0...1
  position (clamped, reset to 0.5/0.5 after stop), hides overlay on stop/disconnect/
  deactivate and exposes remote pointer helpers. `DigitizerPlugin` tracks
  `digitizer.session` start/end and maps `digitizer` x/y/pressure/touching into
  normalized pointer events. Input without Accessibility permission is a safe no-op
  and publishes `remoteInputPermissionRequired` for guidance. AppModel registers all
  three plugins sharing one injector.
- **Task 13 implementation notes (`MPRISPlugin.swift`, `SystemVolumePlugin.swift`)**:
  `MPRISPlugin` handles `kdeconnect.mpris` (playerList/fallbackPlayer/
  supportAlbumArtPayload and incremental player state merging) and
  `kdeconnect.mpris.request` (player list, Play/Pause/PlayPause/Stop/Next/Previous
  actions, Seek in microseconds, SetPosition ms, setVolume, setShuffle,
  setLoopStatus, requestNowPlaying/requestVolume). macOS has no MPRIS, so
  `SystemMediaController` injectable adapter controls Music/Spotify via system media
  keys (NSEvent/CGEvent) and AppleScript for now-playing metadata/seek/position/volume/
  shuffle/loop, advertising honest capabilities (no album art payload, no stop). It
  also exposes remote player lists/states and remote-control request helpers. The
  `PauseMusicPlugin` listens to telephony ringing/talking packets, pauses local media
  once per call and resumes when `isCancel` arrives (configurable pauseOnlyWhenTalking/
  autoResume; events/state `callMediaPaused`). `SystemVolumePlugin` implements
  `kdeconnect.systemvolume`/`systemvolume.request` over an injectable
  `AudioControlling` (`SystemAudioController` uses CoreAudio default output device,
  volume 0...100 with maxVolume 100, mute, default-device switching, sinkList +
  single-stream merges, broadcasts updated sinkList after changes) and remote
  sink/volume/mute/default request helpers. AppModel registers all three plugins.
- **Task 12 implementation notes (`RunCommandPlugin.swift`)**: `RunCommandStore` persists
  the local allowlist (`run-commands.json`, 0600/0700, validates non-empty id/name/
  command). `SystemCommandExecutor` runs user-approved commands via `/bin/sh -c` with
  separate stdout/stderr pipes, emits line chunks (50 lines/packet) and returns the exit
  code. `RunCommandPlugin` broadcasts the local command list as
  `kdeconnect.runcommand {commandList: JSON string}` on connect and whenever the list
  changes; receives `kdeconnect.runcommand.request {key}` and executes only a key found
  in the store (unknown keys are rejected with a `runCommandRejected` event and never
  executed), streaming `kdeconnect.runcommand.output` commandStarted /
  commandOutput(stdout, stderr) / commandFinished(success, exitCode) with a per-command
  numeric id. It also parses remote command lists, requests them when supported,
  triggers remote commands, and parses remote output packets; DeviceManager merges
  output state into `DevicePluginState.remoteCommands`/`runCommandOutputs`. AppModel
  registers the plugin.
- **Task 11 implementation notes (`FindMyPhonePlugin.swift`, `LockDevicePlugin.swift`)**:
  Find My Phone / Find This Device share `kdeconnect.findmyphone.request` (both
  directions). Sending rings the peer; receiving plays a looping alarm through an
  injectable `AlarmPlaying` (`SystemAlarmPlayer` loops an NSSound) with a safety
  timeout, stops on a second request (protocol cancel convention), device disconnect,
  deactivation, or `stopRinging()`; events/state expose `ringingDeviceId`. Lock Device
  implements `kdeconnect.lock` (isLocked/lockResult) and `kdeconnect.lock.request`
  (requestLocked/setLocked): on connect reports local state and requests peer state;
  incoming setLocked true calls injectable `ScreenLocking` (`SystemScreenLocker` reads
  `CGSessionCopyCurrentDictionary`, locking is opt-in via `allowLock` and requires
  Accessibility because it posts Cmd+Ctrl+Q; remote unlock is unsupported and reported
  as lockResult false); events/state track `peerLocked`/`lastLockResult`. AppModel
  registers both plugins.
- **Task 10 implementation notes (`Sources/KDCPlugins/NotificationPlugin.swift`)**:
  `DeviceNotification` parses/encodes `kdeconnect.notification` bodies (id, appName,
  title, text, ticker, time ms string, isClearable, silent, onlyOnce, groupName,
  payloadHash, conversation messages, actions, requestReplyId). The plugin maintains
  active notifications per device, presents them through injectable
  `NotificationPresenting` (`SystemNotificationPresenter` uses UserNotifications with
  reply text-input action and action categories; delegate routes reply/action taps),
  handles isCancel and `notification.request` cancel, sends
  `kdeconnect.notification.reply` and `notification.action`, dismisses locally while
  sending `notification.request {cancel}`, requests notification sync on connect when
  supported, and publishes `PluginEvent`s updating `DevicePluginState.notifications`.
  `sendLocalNotification(...)` broadcasts local/test notifications as
  `kdeconnect.notification`. Automatic capture of other macOS apps' notifications is
  limited (no public API; needs a helper or Notification Center DB with Full Disk
  Access), so the plugin exposes manual/test sends and a presenter/hook for a future
  bridge. AppModel registers the plugin with the system presenter.
- **Task 9 implementation notes (`Sources/KDCPlugins/SharePlugin.swift`)**: Share &
  Receive plugin handles `kdeconnect.share.request` for files, text and URLs and
  `kdeconnect.share.request.update` batch metadata. Filenames go through
  `ShareFilenameSanitizer` (strips path separators/traversal, control chars, leading
  dots, truncates preserving extension) and `uniqueURL` collision naming. Incoming
  files are size-limited (`maxFileSize`), written atomically into Downloads (or a
  configured directory), with progress events and optional open/reveal; URLs only
  open http/https via injectable `ShareURLOpening`; text goes to the clipboard and an
  event. Outgoing single/multi-file sends use the TLS payload side channel
  (`PluginContext.sendPayloadPacket`), send `share.request.update` first for
  multi-file with numberOfFiles/totalPayloadSize, support cancellation
  (`shouldCancel` -> `TransportError.payloadCancelled`), and serialize transfer event
  publishing so progress updates precede terminal states; DeviceManager also ignores
  late progress updates for terminal transfers. Verified live against official KDE
  Connect 26.08.2 daemon: 500 KB official->Swift file hash-matched, 300 KB
  Swift->official file saved in official Downloads and hash-matched, shared text and
  URL received.
- **Task 8 implementation notes (`Sources/KDCPlugins` + plugin framework)**: plugins
  conform to `PacketPlugin` with lifecycle hooks `activate(context:)`, `deactivate()`,
  `deviceConnected(deviceId:peerCapabilities:)`, `deviceDisconnected(deviceId:)`,
  `handlePacket(_:from:)`. `PluginContext` gives plugins `sendPacket` (routed through
  DeviceManager) and `publish(PluginEvent)`; manager stores typed `DevicePluginState`
  (battery, connectivity, clipboardLastReceived, lastPing) on `ManagedDevice` and emits
  `DeviceManagerEvent.pluginEvent`. Basic plugins: **Ping** (send/receive
  `kdeconnect.ping`, local UserNotifications notifier injectable for tests);
  **Battery** (`kdeconnect.battery` + legacy `battery.request`, IOKit power source
  provider injectable, periodic poll + change-only send, peer state publish);
  **Clipboard** (NSPasteboard access injectable, poll changeCount, sends
  `kdeconnect.clipboard`, `clipboard.connect` timestamp comparison on connect, echo
  prevention, ignores empty payloads); **Connectivity report** (requests
  `connectivity_report.request` when peer can provide reports, parses
  `signalStrengths` map sorted by slot/id, replies empty report to requests because
  macOS has no cellular modem). AppModel registers all four plugins at startup.
- **Task 7 implementation notes (`Sources/KDCDeviceManager`)**: `DeviceManager` is a
  Swift actor and single source of truth for UI state (`ManagedDevice`,
  `DeviceManagerSnapshot`, `DeviceManagerEvent` AsyncStream). It consumes discovery
  events, accepts incoming TCP connections (handshaking on detached tasks), opens
  outgoing links to discovered devices (autoConnect), tracks
  discovered -> connecting -> connected -> disconnected/failed transitions, closes
  duplicate links (preferred-link rule: existing connected link wins), and
  automatically reconnects paired devices with exponential backoff
  (`ReconnectBackoff`, configurable base/multiplier/max). It creates a `PairingSession`
  per link and exposes request/accept/reject/unpair plus `send`. Capability
  negotiation: `localCapabilities` is the union of registered plugin descriptors'
  packet types (advertised in identity), and `availablePlugins` filters registered
  plugins by peer incoming/outgoing capabilities and per-device enablement.
  `PluginSettingsStore` persists `plugin-settings.json` (0600/0700); toggling via
  `setPluginEnabled` updates routing immediately (checked per packet) and refreshes
  availability. `PacketPlugin`/`PluginDescriptor` are the routing hooks Task 8 builds
  real plugins on. Sleep/wake: `handleWake()` reconnects paired devices and triggers
  discovery broadcast; AppModel observes `NSWorkspace.didWakeNotification`. AppModel and
  placeholder UI now use `DeviceManager` instead of discovery directly.
- **Task 6 implementation notes (`Sources/KDCPairing`)**: `PairedDevice` stores
  deviceId/name/type/protocol/capabilities + pinned certificate DER and SPKI;
  `PairedDeviceStore` persists `paired-devices.json` (ISO-8601 dates, 0600 file,
  0700 dir) and exposes `trustPolicy(for:)` (pinned when paired, TOFU otherwise).
  `PairingSession` implements the state machine (idle -> requesting / incomingRequest
  -> paired / rejected / timedOut): request sends `pair:true` + timestamp and emits an
  8-char code computed from both links' TLS SPKI keys and that timestamp; incoming
  requests with timestamp off by >30 min are discarded; accept replies `pair:true`,
  pins and stores the peer certificate, sets `link.isPaired`; reject replies
  `pair:false`; a 30 s timeout sends `pair:false` and emits timedOut; unpair sends
  `pair:false`, removes local trust and makes the link drop/refuse protected packets;
  receiving `pair:false` removes trust and marks unpaired. Events are exposed via
  `AsyncStream<PairingEvent>` for UI prompts. Verified against official KDE Connect
  26.08.2 desktop daemon: official initiated pairing, Swift session accepted, both
  sides stored the pinned certificate, and Swift unpair reduced the official
  `trusted_devices` file back to 0 bytes.
- **Task 5 implementation notes (`Sources/KDCTransport`, `KDCCrypto/TLSIdentity`)**:
  KDE Connect performs a StartTLS upgrade on an existing plaintext TCP socket, which
  Network.framework cannot do; the transport therefore uses BSD sockets plus
  SecureTransport (deprecated but still the only system API supporting in-place TLS,
  TLS 1.2). Confirmed role mapping from Android/iOS/Qt: **TCP initiator = TLS server**
  (presents server cert, verifies client cert), **TCP acceptor = TLS client** (presents
  client cert, verifies server cert). The pre-TLS targeted identity includes the full
  identity fields (deviceName, deviceType, capabilities) because Qt 26.08.2 validates
  `deviceName` on the connection packet; peer device names are sanitized on receive
  because official Qt sends an unfiltered hostname with dots/>32 chars. After the TLS
  handshake both sides exchange a post-TLS identity and reject deviceId/protocolVersion
  changes. Verification accepts only CN == expected deviceId; paired devices require
  byte-identical pinned cert DER; unpaired is TOFU and returns the peer cert for
  pairing. Unpaired links drop/block all non-pair packets. Payload side-channel is also
  TLS (sender = TLS server on 1739-1764 or ephemeral, receiver = TLS client), pinned to
  the peer's link certificate, with exact payloadSize validation. Runtime SecIdentity is
  built from the persisted RSA cert/key via a temporary keychain (cleaned up on stop).
  Verified against official KDE Connect 26.08.2 desktop daemon on macOS: handshake +
  post-TLS identity exchange succeeded (EC peer cert, protocol 8, 24/27 capabilities).
- **Task 3 implementation choice**: no external packages. Packets/identity live in
  `Sources/KDCProtocol`; RSA-2048 keys + X.509 v3 certificate DER are built with
  Security.framework (`SecKeyCreateRandomKey`/`SecKeyCreateSignature`) plus a small DER
  encoder (`Sources/KDCCrypto/DER.swift`). Certificate has CN = deviceId,
  sha256WithRSAEncryption, basicConstraints CA:FALSE, keyUsage digitalSignature +
  keyEncipherment, extKeyUsage serverAuth + clientAuth, 10-year validity. Verified with
  OpenSSL and `SecCertificateCreateWithData`.
- **Concurrency**: Swift actors for device/link state; AsyncStream for incoming packets;
  strict concurrency clean under Swift 6.
- **Permissions/entitlements**: local network usage description, incoming/outgoing
  connections (non-sandboxed for CGEvent/Accessibility + Apple Events), Accessibility
  prompt for remote input, notifications permission for alerts.
- **App identity**: bundle `com.kdeconnect.swift` (or similar), display name "KDE Connect
  Swift", new app icon, DMG + optional notarization via GitHub Actions.

## 5. Milestones and Flowlist task estimates

| # | Task | Estimate |
|---|---|---|
| 1 | Research protocol/plugins/macOS feasibility + research doc | 1h30m |
| 2 | Scaffold SwiftUI app project (XcodeGen, bundle, entitlements, CI) | 1h |
| 3 | Packet model + identity + certificate generation | 2h |
| 4 | LAN discovery (UDP, mDNS, TCP listener, manual IP) | 3h |
| 5 | TLS transport + certificate pinning + post-TLS identity handshake | 4h |
| 6 | Pairing flow + verification code + persistence + unpair | 3h |
| 7 | Device/link manager, reconnect, capabilities, plugin settings | 3h |
| 8 | Plugin framework + Ping, Battery, Clipboard, Connectivity | 2h30m |
| 9 | Share & Receive plugin (files/URLs/text + payload transfer) | 4h |
| 10 | Notification sync (receive/reply/dismiss, send Mac notifications) | 4h |
| 11 | Find My Phone / Find This Device / Lock Device | 1h30m |
| 12 | Run Commands (remotecommands/runcommand) with allowlist | 2h |
| 13 | Media control (MPRIS, pause during calls) + remote volume | 3h |
| 14 | Remote input: Mousepad, Remote Keyboard, Presenter, Digitizer | 3h |
| 15 | Telephony, SMS, Contacts | 2h30m |
| 16 | SFTP file browser integration | 2h |
| 17 | Evaluate/implement remaining plugins (screensaver inhibit, share input, virtual monitor) | 1h30m |
| 18 | Native SwiftUI UI (menu bar, devices, pairing, plugin panels, transfers, settings) | 6h |
| 19 | Persistence & preferences (Keychain, download dir, launch at login) | 2h |
| 20 | Testing: unit + integration with real KDE Connect peer + manual matrix | 5h |
| 21 | Packaging & release: icon, DMG, notarization, GitHub release, docs | 2h30m |

Total estimated effort: ~59 hours.

## 6. Key risks and open questions

- **X.509 generation in Swift**: Security.framework does not expose certificate creation
  directly; options: `SecKeyCreateRandomKey` + `SecCertificateCreateWithData` with DER
  built in Swift, or OpenSSL via system library, or swift-certificates package
  (Apple open source) for X.509 building. Evaluate in Task 3.
- **TLS mutual auth / pinning**: KDE Connect uses self-signed certs with CN=deviceId and
  pins after pairing. Network.framework `NWProtocolTLS` with custom `sec_protocol_verify`
  block + identity import (PKCS#12) is the likely path; must verify TLS role direction
  (acceptor = TLS server, initiator = TLS client) against a real Android peer.
- **Payload transfer**: check whether payload socket is plain TCP or TLS depending on
  peer; verify against Android implementation during Task 9.
- **Notifications sending from Mac**: sandboxed Notification Center API only sends app's
  own notifications; capturing other apps' notifications needs a helper/DB access or
  stays out of v1 with clear note.
- **MPRIS on macOS**: no MPRIS; map to MediaRemote (now playing) and AppleScript for
  Music/Spotify; mark capabilities accordingly.
- **App Store**: non-sandboxed DMG distribution chosen due to Accessibility/CGEvent and
  Apple Events requirements.

## 7. References

- KDE UserBase: https://userbase.kde.org/KDEConnect
- KDE Community wiki: https://community.kde.org/KDEConnect
- Protocol reference (v8): https://invent.kde.org/network/kdeconnect-meta/-/blob/master/protocol.md
- Desktop source: https://invent.kde.org/network/kdeconnect-kde
- Android source: https://invent.kde.org/network/kdeconnect-android
- Apple source: https://invent.kde.org/network/kdeconnect-ios
- Plugin metadata/packet types: `kdeconnect-kde/plugins/*/kdeconnect_*.json`
