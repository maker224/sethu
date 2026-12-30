# AGENTS.md — Native Sethu app in Swift

This file is the durable operating agreement for any AI agent (or human) working on this
project. Re-read it at the start of every session and after any context compaction.

## Project

- **Goal:** Build a native Sethu-compatible app in Swift (macOS first, SwiftUI +
  AppKit; iOS companion possible later) that interoperates with the official Sethu
  clients (Android, desktop/Linux/Windows, iOS) over the Sethu protocol v8.
- **Workspace:** `$SETHU_REPO_ROOT` (git repo, app renamed locally
  to **Sethu**; the old `/Volumes/mydisk/sethu` project folder is untouched).
- **Research:** `docs/sethu-protocol.md` — protocol, discovery, pairing, TLS,
  plugin catalogue, packet types, macOS feasibility and architecture.
- **Previous project (Sethu):** discarded on 2026-12-21. Do not resume Sethu work or
  modify `/Volumes/mydisk/sethu`.

## Non-negotiable working rules

1. **Track everything in Flowlist.** All research, implementation, testing, bugs and
   release work lives in Flowlist under the folder `Sethu` and project
   `Sethu` (sequential). Never keep a task only in chat or memory.
2. **One task at a time.** Work on exactly one Flowlist task, in the project's sequential
   order. Do not start task N+1 until the user explicitly approves.
3. **Ask approval after every task.** When a task is finished: update its Flowlist
   checklist/notes, mark it complete, report what was done (summary, files, tests,
   blockers), then **stop and ask the user for approval to proceed to the next task**.
   Wait for an explicit yes/approve/proceed before touching the next task.
4. **Every task has an estimate.** Every Flowlist task carries an `estimate` (e.g.
   `1h30m`) in addition to priority (`low`/`medium`/`high`), tags and a rich note.
5. **Rich notes with headings and bullets.** Every task/project/bug note uses short
   UPPERCASE section headings followed by bullet points, for example:
   - `WHAT` / `WHY` / `SCOPE`
   - `ACCEPTANCE` / `CHECKLIST`
   - `TECHNICAL NOTES` / `RISKS`
   - `VERIFIED` / `STATUS`
6. **Use Flowlist's features.** Projects (sequential), folder, tags, priorities,
   estimates, checklists (acceptance criteria), attachments/links, flagged milestones,
   review intervals, saved perspectives and project notes. Keep the library tidy.
7. **Bugs are documented immediately.** When testing breaks something, add a bug task to
   `Sethu/Bugs` with priority, estimate, rich notes (WHAT HAPPENED / HOW TO
   REPRODUCE / EXPECTED / WHY / FIX / VERIFIED / STATUS), and stop for approval before
   fixing unless the current approved task is explicitly to fix it.
8. **Record test results.** Add testing records to `Sethu/Testing` with
   commands, environment, results and PASS/FAIL notes.
9. **Keep the research doc current.** If protocol details are discovered during
   implementation, update `docs/sethu-protocol.md`.
10. **Session start checklist.** Read this file, read the Flowlist project state
    (`/Applications/Flowlist.app/Contents/MacOS/flowlist list --json` or MCP), find the
    single available task, and confirm with the user that it is the approved task before
    starting work.

## Flowlist quick reference

- CLI: `/Applications/Flowlist.app/Contents/MacOS/flowlist`
- Data file: `~/Library/Application Support/Flowlist/data.json`
- Restart the Flowlist GUI after CLI writes if you need the UI to reload:
  `osascript -e 'tell application "Flowlist" to quit'; sleep 3; open -a Flowlist`
- MCP tools are available as `tools.flowlist.*` (search/list/update/complete).
- CLI `search` is fuzzy; use full task IDs from `export --format json --json`.
- Rich note example:
  `flowlist edit <ID> --notes "WHAT
  • ...
  • ...

  ACCEPTANCE
  • ..."`
- Project path `Sethu` lives in folder `Sethu`.
- Saved perspective `Sethu — Next Task` shows available tasks grouped by
  project (the sequential project exposes only the current task).

## Engineering conventions

- **Language/UI:** Swift 6, SwiftUI + AppKit bridges, macOS 14+ target (Xcode 27 on this
  machine). Project generated with XcodeGen (`project.yml`).
- **No unnecessary dependencies:** prefer Apple frameworks (Network, Security,
  CryptoKit, UserNotifications, SwiftUI, AppKit, Combine/AsyncSequence). Add a package
  only with a note in the task explaining why.
- **Protocol:** Sethu protocol version 8. JSON packets newline-delimited over TLS.
  TLS on TCP 1716 (range 1714-1764), UDP discovery on 1716, mDNS `_sethu._udp`.
  Certificate CN = device ID (32-38 chars), pin peer certificate after pairing, pair
  verification code = first 8 hex chars of SHA-256(public keys sorted alphabetically +
  timestamp string). Only `sethu.identity` and `sethu.pair` may be exchanged
  with unpaired devices.
- **Safety:** Never run arbitrary shell commands from remote devices without an explicit
  local allowlist. Validate all incoming packet fields and payload sizes. Never send
  files outside user-approved download directories. Keep secrets/certificates in
  Keychain or `~/Library/Application Support/<App>` with restrictive permissions.
- **Testing:** Unit tests for packet codec, crypto, pairing hash, discovery parsing;
  integration tests against a real Sethu peer (Android emulator/desktop) where
  possible; keep a manual test matrix.
- **Build commands (expected once scaffolded):**
  - `xcodegen generate`
  - `xcodebuild -scheme Sethu -configuration Debug build`
  - `xcodebuild -scheme Sethu test`
- **Code style:** small focused types, protocol/plugin registry pattern, no force
  unwraps in network code, structured logging via `os.Logger`, clear doc comments on
  protocol types.

## Current state

- Task 1 (research + research doc + Flowlist plan) is complete.
- Task 2 (SwiftUI/XcodeGen scaffold, Info.plist, entitlements, placeholder UI + icon,
  build/test scripts, CI workflow) is complete.
- Task 3 (KDCProtocol packet codec/framer/identity/pair models + KDCrypto RSA-2048
  self-signed cert, certificate/identity stores, pairing verification code) is complete.
- Task 4 (KDCDiscovery: UDP 1716 broadcast/listen, mDNS _sethu._udp advertise/browse,
  TCP listener 1716-1764, manual add-by-IP, staleness pruning, AppModel device list) is
  complete.
- Task 5 (KDCTransport: BSD sockets + SecureTransport StartTLS, cert pinning/TOFU,
  post-TLS identity exchange, unpaired packet filtering, TLS payload side channel;
  verified against official Sethu 26.08.2) is complete.
- Task 6 (KDCPairing: PairedDevice model + store, PairingSession state machine with
  verification code, ±30 min timestamp check, 30 s timeout, accept/reject, unpair,
  pinned-cert reconnect; real-peer pairing verified against official Sethu
  26.08.2) is complete.
- Task 7 (KDCDeviceManager: DeviceManager actor as UI source of truth, auto-connect,
  auto-reconnect with backoff, preferred-link dedupe, capability negotiation,
  per-device plugin settings with immediate routing toggle, packet routing hooks,
  wake handling; AppModel wired to manager) is complete.
- Task 8 (plugin framework lifecycle/context/events + DevicePluginState; Ping,
  Battery, Clipboard, Connectivity Report plugins; registered in AppModel; live-tested
  against official Sethu 26.08.2 for pairing, ping both ways, battery) is
  complete.
- Task 9 (Share & Receive plugin: files/text/URLs, multi-file update packets, safe
  filenames/destination, size limits, progress events, cancellation; payload context
  closures; live-tested official<->Swift file hashes/text/URL against official Sethu
  Connect 26.08.2) is complete.
- Task 10 (Notification sync plugin: DeviceNotification model, receive/present,
  cancel/dismiss, reply/action packets, notification.request sync, sendLocalNotification
  manual/test send, injectable system presenter; macOS auto-capture limitation
  documented; manager integration + 73/73 tests) is complete.
- Task 11 (FindMyPhonePlugin + FindThisDevice alarm with stop/timeout; LockDevicePlugin
  with lock/lock.request, injectable screen locker, opt-in Cmd+Ctrl+Q lock, unlock
  unsupported; registered in AppModel; 80/80 tests) is complete.
- Task 12 (RunCommandPlugin + RunCommandStore allowlist + SystemCommandExecutor;
  command list broadcast/parse, allowlisted execution with started/output/finished
  packets, unknown-key rejection, remote command list/output state merge; registered
  in AppModel; 87/87 tests) is complete.
- Task 13 (MPRISPlugin with local control/remote state/requests, SystemMediaController
  media keys + AppleScript, PauseMusicPlugin telephony pause/resume, SystemVolumePlugin
  + CoreAudio SystemAudioController; registered in AppModel; 93/93 tests) is complete.
- Task 14 (RemoteInputInjecting + SystemRemoteInputInjector CGEvent/presenter overlay;
  MousepadPlugin with remote keyboard/mouse helpers and echo/keyboardstate;
  PresenterPlugin normalized laser pointer; DigitizerPlugin sessions/pointer mapping;
  Accessibility-denied safe no-op + guidance event; registered in AppModel; 102/102
  tests) is complete.
- Task 15 (TelephonyPlugin call notifications/mute; SMSPlugin conversation models/
  requests/send/attachments; ContactsPlugin + vCard parser + ContactsStore sync/cache;
  pluginError for missing capabilities; registered in AppModel; 108/108 tests) is
  complete.
- Task 16 (SFTPPlugin: startBrowsing request, in-memory credentials cleared on
  disconnect/deactivate, sftp URL builder, injected opener/default handler with
  guidance, error events/state; AppModel registers; 110/110 tests) is complete.
- Task 17 (ScreensaverInhibitPlugin + SystemPowerAssertionManager; evaluation
  decisions for share-input-devices/virtual-monitor/ModemManager documented;
  capability honesty verified; AppModel registers plugin; 114/114 tests) is complete.
- Task 18 (native SwiftUI UI: NavigationSplitView sidebar, device detail with all
  plugin panels, pairing sheet, transfers, settings/onboarding/help, MenuBarExtra,
  AppModel action wrappers, previews; build+launch verified; 114/114 tests) is
  complete.
- Task 19 (persistence & preferences: versioned preferences.json with migration and
  corrupt-file recovery, Keychain-first certificate store with 0600 file fallback,
  bounded non-interactive Keychain timeout, device identity/appearance/download
  folder/launch-at-login settings UI, Unpair All/Reset All Data, store recovery and
  removeAll helpers; 121/121 tests, app launch verified) is complete.
- Task 20 (thorough testing: 121/121 unit tests, app smoke, reproducible live
  integration harness + script against official Sethu 26.08.2 desktop
  daemon [fresh pairing 4/4, pinned reconnect + plugin matrix 27 passed/0
  failed/2 skipped], docs/test-matrix.md manual matrix, adversarial coverage,
  Flowlist Testing record; 3 bugs logged and not fixed per workflow: HIGH
  6BN2MC0N UDP broadcast missing deviceName, MEDIUM ADED0PNG post-pairing
  initial state not resent [battery], LOW 64N75288 runcommand.output sent
  without peer capability) is complete.
- Task 21 (packaging & release: finalized 10-size app icon via
  scripts/make-app-icon.py; version 1.0.0/build 1 + permission usage strings;
  scripts/package-release.sh unsigned/Developer ID + optional notarization DMG
  with drag-to-Applications layout, unsigned readme label and SHA256SUMS;
  .github/workflows/release.yml tag workflow with optional signing/notary
  secrets; README/CHANGELOG/docs/release-notes; fresh-install from DMG verified
  [onboarding permissions incl. notification prompt, discovery + pairing code
  match with official 26.08.2 daemon, paired + battery]; local unsigned artifact
  dist/Sethu-1.0.0-unsigned.dmg verified) is complete locally.
  Encountered/logged MEDIUM bug FBBB1FV6 (TCP listener IPv4/IPv6 1716
  coexistence race). Open bugs: HIGH 6BN2MC0N, MEDIUM ADED0PNG, LOW 64N75288,
  MEDIUM FBBB1FV6.
- Post-Task-21 bug-fix round (explicitly approved by user): fixed and live-verified
  HIGH 6BN2MC0N (UDP broadcast deviceName/deviceType/capabilities; official
  discovers Swift and initiates connection), MEDIUM ADED0PNG (devicePaired hook
  resends initial state; official battery auto-updates after first pairing), LOW
  64N75288 (runcommand.output capability gating; official no longer logs
  unsupported output packets), MEDIUM FBBB1FV6 (TCPListener SO_REUSEADDR
  removed; IPv6 wildcard fallback regression test; live script guards running
  apps). Unit tests 134/134 pass (added BreakTests + fix regression tests); live
  integration script passes Phase 0 1/1, Phase 1 5/5, Phase 2 27 passed/0
  failed/2 skipped.
- Break-testing after fixes found 4 NEW open HIGH bugs (logged in Flowlist Bugs,
  NOT fixed pending approval; Bugs project reactivated):
  - TD8ABE5W: JSONValue.intValue traps on large integers (Int64.max / 2^63) from
    malformed LAN/peer packet JSON (standalone SIGTRAP confirmed).
  - 3ZHT9YBA: PairRequest.isFresh timestamp subtraction overflows on Int64.min
    pair packet from unpaired peer (SIGTRAP confirmed).
  - APJ5HCT8: SMS attachment no size limit + TransportLink.receivePayloadSync
    reserves peer payloadSize upfront -> OOM/crash (reserveCapacity(Int.max)
    SIGTRAP confirmed).
  - J7GE5PMW: SystemCommandExecutor intermittently hangs in
    Process.waitUntilExit (stress test >15 min hang; same cause as earlier
    intermittent live run-command timeouts).
  Additional break results PASS: corrupt persisted files launch recovery,
  malformed UDP/TCP probes, port exhaustion graceful failure, BreakTests fuzz.
  README/CHANGELOG/release-notes/test-matrix updated accordingly.
- Bug-fix round 2 (approved by user): fixed and tested the four break-testing
  HIGH bugs — TD8ABE5W (JSONValue safe finite/exclusive int bounds; live UDP
  Int64.max probe alive), 3ZHT9YBA (overflow-safe PairRequest.isFresh),
  APJ5HCT8 (SMS attachment max 100 MB + payload reserveCapacity cap 16 MB),
  J7GE5PMW (SystemCommandExecutor terminationHandler continuation; stress test
  25 seq + 10 concurrent + streamed output passes in 0.06 s). Unit tests
  138/138 pass. Live suite run 1 exit 0 (Phase 0 1/1, Phase 1 5/5, Phase 2 27
  passed/0 failed/2 skipped).
- Final live verification run 2 crashed Swift harness with SIGABRT in
  TLSChannel.readRaw -> SSLRead -> SSLRecordServiceWriteQueueInternal (malloc
  pointer being freed was not allocated) during reconnect/plugin initial-state
  traffic. Logged as NEW open HIGH bug 4T21WAJ2 (concurrent SSLRead/SSLWrite
  on non-thread-safe SecureTransport SSLContext; separate writeLock only
  protects writes; readRaw recursive retry also needs loop). Not fixed pending
  approval. Flowlist Bugs active 1/9 (only 4T21WAJ2 open).
- Final bug-fix round (approved by user): fixed HIGH 4T21WAJ2 — TLSChannel now
  serializes all SecureTransport calls with one ioLock, post-handshake TLS is
  non-blocking with poll waits outside the lock, readRaw/writeRaw are iterative,
  and close shuts down before cleanup. Added concurrent TLS read/write stress
  test (3 rounds x 3 writers x 80 pings each way). Unit tests 139/139 pass; live
  integration passed 3 consecutive runs (Phase 0 1/1, Phase 1 5/5, Phase 2 27
  passed/0 failed/2 skipped, no unsupported run-command output). Flowlist Bugs
  9/9 done; no open HIGH bugs from test rounds.
- Rebuilt and verified unsigned DMG: dist/Sethu-1.0.0-unsigned.dmg,
  SHA-256 3643eb4cdfb766f4e1de1118a3b6a4a7dc6a55fcc04bac1a0bf343d9443de87e;
  checksum OK, codesign verify valid (ad-hoc, spctl rejected expected), version
  1.0.0 build 1, AppIcon.icns present, unsigned README; fresh launch smoke from
  DMG passed (listener 1716, window 1080x720, fresh identity/prefs/cert created),
  prior app data restored. /Applications/Sethu.app replaced with the
  rebuilt build.
- GitHub: old `maker224/sethu` repo was deleted by the user; new public repository
  `maker224/sethu` created (https://github.com/maker224/sethu), local `origin`
  configured and `main` pushed. Remaining release actions (blocked on
  user/maintainer): create/push tag v1.0.0 to trigger release workflow/publish the
  unsigned DMG (or configure Developer ID/notary secrets for signed/notarized).
  No tag/public Release has been created yet; dist/ is gitignored and not pushed.
- Update this section after each task completes, and always mark tasks done in Flowlist
  first (Flowlist is the source of truth for task state).

- Local rename to Sethu completed (2026-12-22): product/project/target/scheme/test
  target `Sethu`/`SethuTests`, app display name Sethu, bundle id
  `com.maker224.sethu`, app icon kept, Info.plist/docs/scripts/workflows/DMG
  names updated, KDC* internal source folders/type prefixes and Sethu
  protocol/official-peer references kept for compatibility. 139/139 tests pass;
  live integration passes; unsigned DMG rebuilt as
  `dist/Sethu-1.0.0-unsigned.dmg` (SHA-256
  `3643eb4cdfb766f4e1de1118a3b6a4a7dc6a55fcc04bac1a0bf343d9443de87e`), installed
  to `/Applications/Sethu.app` and launch-verified. Old `/Volumes/mydisk/sethu`
  untouched; old `~/Library/Application Support/Sethu Swift` preserved;
  existing `~/Library/Application Support/Sethu` already existed (old Sethu app
  data) so new app files coexist there. GitHub `maker224/sethu` was deleted and
  recreated fresh public; `origin` configured and `main` pushed (commit 574d49d
  plus docs update); old Flowlist folder renamed `Sethu (old)`, current
  folder/project renamed `Sethu`.

- Android companion app (added 2026-12-22, task 01MAD2C8HWMN0P77H8G6SGBRYP /
  Testing record 01MAD3ZRQXF8AQHSP0K20EYZY2 complete): native Java Android app
  in `Android/` (package `com.maker224.sethu`, version 1.0.0, AGP 8.9.2 /
  Gradle 8.11.1 wrapper, minSdk 26, targetSdk 35) implementing Sethu
  protocol v8: UDP discovery + manual hosts, TCP listener 1716–1764, TLS mutual
  auth with on-device RSA-2048 cert (`CN=deviceId`), pairing
  verification-code/accept/reject/timeout/unpair, SPKI pinning + auto-reconnect,
  foreground service, and Ping/Battery/Clipboard/Notifications/Find My Phone.
  Android JVM unit tests 8/8 pass; `Sethu Android peer integration` passes 25/25
  checks on a fresh install of `dist/Sethu-1.0.0-android.apk` against official
  Sethu 26.08.2 daemon; inbound Swift KDC harness and Python test peer
  checks passed; APK Signature Scheme v2 verified with Android debug key.
  APK SHA-256 `02c9d62e93a061777c34d5a4d49904dd6d9550a20a5df0bc9695e08cd6eaaac9`
  published to GitHub release `v1.0.0` with combined `SHA256SUMS.txt` (CI DMG
  `1f1447fe...` + APK); README/CHANGELOG/release notes/test matrix/CI+release
  workflows updated; commit pushed to `main`. Old `/Volumes/mydisk/sethu`
  untouched.

- UI tweak (2026-12-22, Flowlist task 01MAD497BQGX33WPYSG9PT1GRT): Permissions
  & Onboarding page (`OnboardingView` in `Sources/App/SupportViews.swift`)
  removed the Accessibility **Re-check** button and the Notifications
  **Request Permission** button; Notifications now shows a green ready signal
  with permission status caption, keeping **Open Notification Settings**.
  139/139 unit tests pass; Release app rebuilt and installed to
  `/Applications/Sethu.app` locally (GitHub release assets not re-uploaded).

- Branding cleanup (2026-12-22, Flowlist task 01MAD4FWWSNCAK3GF7Z52JKX65):
  replaced remaining user-visible "Sethu" text in macOS UI
  (`ContentView.swift`, `SupportViews.swift`) and Android UI
  (`MainActivity.java`) with Sethu; protocol identifiers (`sethu.*`) and
  docs compatibility references kept. 139/139 macOS tests pass; Release app
  rebuilt/installed to `/Applications/Sethu.app`; Android 8/8 unit tests and
  release APK build verified in a temp dist dir (GitHub release artifacts not
  re-uploaded).

- In-app update checker (2026-12-22, Flowlist task 01MAD508MDXKEY7WWDQPGM1Q2H):
  Settings now has an **Updates** section (`UpdateChecker.swift`,
  `AppModel.checkForUpdates`, `SettingsView` in `SupportViews.swift`) showing
  current Sethu version/build and checking GitHub `releases/latest`; states for
  checking, up-to-date, update available (Download Update/Release Notes links),
  and friendly network/API errors. Numeric version comparison + signed/unsigned
  DMG asset selection; 10 new `UpdateCheckerTests`, 149/149 macOS tests pass;
  Release app rebuilt/installed to `/Applications/Sethu.app`; CHANGELOG/README/
  test matrix updated (GitHub release assets not re-uploaded).

- Release refresh (2026-12-22, Flowlist task 01MAD5BA4KVA5MBAGMN2905B1Y): pushed
  latest UI/branding/update-checker commits, rebuilt macOS DMG
  (`dist/Sethu-1.0.0-unsigned.dmg`, SHA-256
  `efa8c46a1aed1f4b2bb8deda2eea4d91a345e25a3f8250c149a8806ee7e5ba0a`) and
  Android APK (`dist/Sethu-1.0.0-android.apk`, SHA-256
  `f2374887fb6f98fad9eec39df441a0dc24907efd22005e5539b0e860c51087ef`), verified
  checksums/signatures/DMG mount+launch, uploaded both + combined
  `SHA256SUMS.txt` to GitHub release `v1.0.0`, updated release notes body, and
  updated README/CHANGELOG/release-notes/test-matrix checksums.

- Incoming/missed call sync (2026-12-22, Flowlist task 01MAD63RCHTH267CXE8B4J8HGZ):
  Android `CallStateTracker` + telephony listener (`TelephonyCallback` API 31+ /
  `PhoneStateListener` fallback) sends `sethu.people.telephony`
  ringing/missedCall/talking + isCancel cleanup; missed-call number resolved from
  CallLog; `telephony.request_mute` mutes/restores ring volume/mode; manifest/UI
  add READ_PHONE_STATE, READ_CALL_LOG, MODIFY_AUDIO_SETTINGS and **Enable call
  sync** button; capabilities now advertise telephony + telephony.request_mute.
  Mac DeviceManager clears `lastTelephonyEvent` on cancel and DeviceDetailView
  shows incoming/missed/call-in-progress status (existing TelephonyPlugin handles
  notifications + Mute Ringer; PauseMusic resumes on cancel). Android unit tests
  13/13; macOS 149/149; emulator + TLS test-peer verified incoming/missed/
  answered/hangup, missed number, ringer mute + restore; `android-live-test.sh`
  passes 25/25 on the call-sync APK; local Release app installed to
  `/Applications/Sethu.app`; release artifacts not refreshed yet.

- Release refresh 2 (2026-12-22, Flowlist task 01MADT9Z33DH487FEJM6WPQNGQ):
  rebuilt and uploaded call-sync artifacts to GitHub release `v1.0.0`:
  `dist/Sethu-1.0.0-unsigned.dmg` (2,355,095 bytes, SHA-256
  `9c0c5d7b1f785322953591ee074e1a1ee3b4ce1e77da882c1ba46cb0f7ce3e3e`) and
  `dist/Sethu-1.0.0-android.apk` (116,432 bytes, SHA-256
  `2ab0eb5af55bed904ed50f3f66139f654de01f4904273608af25d842588d5a6d`); verified
  checksums, DMG mount/signature/launch, APK v2 signature (13/13 tests; exact
  APK passed 25/25 live regression + call-sync emulator peer test), downloaded
  release assets checksum OK; updated README/CHANGELOG/release-notes/test-matrix
  and GitHub release body.

- UX/caller-ID/lock/plugin audit pass (2026-12-22, Flowlist task
  01MAE731V39ERABANEA9NSVBTY): first-launch onboarding sheet + live permission refresh; selected
  device row white on blue; sequential right-aligned plugin toggles (unsupported
  disabled); duplicate test notification removed; Quick Actions capability
  gating + error feedback; unsupported plugin panels show capability notice;
  SMS thread fetch + contacts search; DeviceManager identity/packet/failure
  logs; Android legacy PhoneStateListener caller number + PhoneLookup
  contactName + READ_CONTACTS; Android Device Admin force-lock plugin and lock
  UI button; verified macOS 149/149, Android 13/13, live 25/25, emulator caller
  number `5551234` + device-admin lock; `/Applications/Sethu.app` rebuilt and
  installed. Remaining Sethu Android plugin parity (MPRIS, system volume, SMS,
  contacts, run commands, SFTP, remote input) still not implemented on Android;
  Mac now surfaces capability gaps clearly instead of dead controls. Release
  artifacts not refreshed.

- Android plugin parity + final release refresh (2026-12-22): implemented Android
  System Volume, Contacts vCard sync, SMS threads/send, MPRIS media session
  control, Run Commands built-ins, Remote Input touchpad/keyboard, Share
  text/URLs; caller ID uses legacy PhoneStateListener + PhoneLookup contact
  names; Device Admin lock verified. Android tests 17/17; live regression 25/25;
  macOS 149/149. Final v1.0.0 release assets: DMG `2b7d4306d2bccb0232b176539fa8b91c367f11fbb8e9f599791396a87794bb71`
  (2,416,722 bytes), APK `a21e563f6c7d234b02e32967127971e7d0d6620c31aa428aee7316d6bc806902`
  (135,008 bytes); uploaded/verified; release body/docs updated. Remaining
  parity gaps: file payload share, SMS attachments, SFTP server, full
  digitizer/presenter parity.

- Android parity phase 2 + final release refresh (2026-12-22): file payload share
  both directions via TLS side channel, SMS/MMS attachment send + MMS metadata,
  Presenter pointer pad/stop, Digitizer session/stylus pad, explicit SFTP
  not-available error; Android tests 26/26, build/signature verified; APK
  `b07a1de52c389a2b7f03078201c30051e085b90e5e1b230b5a94efb3f11ed1e4` uploaded
  to v1.0.0 with DMG `2b7d4306...`; release body/docs updated. True SFTP server
  remains a dependency decision.

- Android parity phase 3 + final release refresh (2026-12-22): real SFTP server
  (MINA SSHD 2.21.0, random credentials, rooted app Downloads, host key,
  30-min cleanup) + MPRIS protocol/shuffle-loop/albumArtUrl; Android 35/35 tests,
  emulator SFTP smoke PASS, release APK 922,399 bytes SHA-256
  `879ca4fd371ebab628b3fa46e7e59cc0a4ccd3d1f38699af803da34d5b6b2553` uploaded to
  v1.0.0 with DMG `2b7d4306...`; release body/docs updated. Remaining album-art
  payload unsupported; shuffle/loop depend on media-app extras/custom actions.

- Android connectivity report + final release refresh (2026-12-22): added
  TelephonyManager cellular signal report packets (pair-connect/request/60s),
  ConnectivityReportSupport + 2 tests -> Android 37/37 tests; rebuilt APK
  923,471 bytes SHA-256 a1566b253621441d340e8e8d0cd186c278b38fad650c0cbce00b51798fd6b35a
  uploaded to v1.0.0 with DMG 2b7d4306...; docs/release body updated.

- Final live regression (2026-12-22): `APK=dist/Sethu-1.0.0-android.apk ./Sethu Android peer integration`
  -> 25/25 passed; improved UI helper scrolling for tall parity device page.

- Phase 4 (2026-12-22): Android in-app update checker, full-storage SFTP option
  (MANAGE_EXTERNAL_STORAGE + legacy perms + settings UI), MPRIS album-art payload
  (Android sender + Swift receiver/UI, 2/5 MiB guards); macOS 153/153 tests,
  Android 47/47 tests; release workflow dispatch verified Android job success
  (macOS job queued at check); local package release verified. Final v1.0.0
  assets: DMG 2,399,994 bytes c3c35a42ef06005d2287b5b406351e75a6f6004056659ad57b4cc3cd3e34edaa,
  APK 932,323 bytes a2ecf4b4960689934798efc7a73ea81f6bb6fd2e31a61041fa12943162bc713c;
  docs/release body updated. Developer ID signing/notarization remains blocked on
  repository secrets.

- Appearance settings (2026-12-22): Settings → Appearance now has Theme
  (System/Light/Dark) + Accent color (Blue/Purple/Pink/Orange/Green/Graphite),
  AppPreferences schema v2 migration, immediate NSApp.appearance + root tint;
  macOS 153/153 tests; DMG `443e505c...` (2,416,224 bytes) refreshed to v1.0.0
  with APK `a2ecf4b4...`.

- Theme gallery + Glass design (2026-12-22): added 8 selectable themes
  (System/Light/Dark/Glass/Midnight/Ocean/Sunset/Forest) with glassy
  ultraThinMaterial panels + blurred gradient backdrop, 8 accent colors, theme
  cards/swatches in Settings → Appearance, 153/153 macOS tests; Release app
  rebuilt/codesign/installed/launched at /Applications/Sethu.app (local only;
  release artifacts not refreshed).

- Theme fixes (2026-12-22): System theme reliably resets NSApp/window appearance
  to follow macOS; Glass maps default blue accent to white for readable controls;
  local Release app rebuilt/installed/launched; macOS 153/153 tests.

- Versioned v1.1.0 release (2026-12-22): bumped macOS 1.1.0 build 2, Android
  1.1.0 versionCode 2; new release v1.1.0 with DMG 2,465,029 bytes
  67a00b86ec7d7bc96087fb9c45cb0a16124070ccb97b4a208de5171c6ee2bba5 and APK
  932,323 bytes 06808b486acaa241dd9664efe7c9648cb9b51eef72cf928deaf20c5efedaba6e;
  v1.0.0 left untouched. Release workflow dispatch run 51002101786 completed
  success both jobs.

- Adversarial testing & bug-fix round (2026-12-22): tested/audited macOS +
  Android and logged 7 bugs in Flowlist Bugs (now 16/16 done), fixed priority-wise:
  HIGH Swift TLS handshake deadline/timeout (stalled peers no longer hang),
  MEDIUM macOS offline unpair (store cleanup without active session), MEDIUM
  filename sanitizer UTF-8 byte cap + oversized extension (Swift + Android),
  MEDIUM Android MPRIS pos/length milliseconds (was x1000), MEDIUM macOS
  streamed file payload send (no 2 GiB RAM load), LOW empty text/url share
  fields blocking files, LOW Reset All Data reapplying System appearance.
  macOS 157/157 tests, Android 48/48 tests, release APK builds v2-signed, local
  Release app rebuilt/installed/launched at `/Applications/Sethu.app` (1.1.0
  build 2); v1.1.0 downloadable assets not refreshed for this round.

- Versioning/update-checker fix + v1.1.1 release (2026-12-22): added
  scripts/bump-version.sh (syncs project.yml version/build + Android
  versionName/versionCode); package-release.sh/build-android.sh validate source
  versions, pass/verify build + versionCode, write combined SHA256SUMS;
  release workflow rejects tag/source mismatches. macOS update parser rejects
  non-version tags and AppModel reports comparison errors instead of bogus
  updates. Released v1.1.1: DMG 2,476,045 bytes SHA-256
  93d35c60eb121f431085a8a502751396ca3584d79093ede240d8055fd471d10e (1.1.1
  build 3), APK 932,375 bytes SHA-256
  ee81744803270ff26a248a4a4ee0e6ebea5c47d0ac404709acc049060d4f9418 (1.1.1
  versionCode 3, same debug key); v1.1.0/v1.0.0 untouched; downloaded assets
  checksum OK; macOS 158/158 tests, Android 48/48 tests; live in-app update
  checker verified (1.1.0 -> update available, 1.1.1 -> up to date) on both
  platforms; /Applications/Sethu.app updated to 1.1.1 build 3; tag release
  workflow canceled after manual verified upload.

- Thorough app + UI testing round (2026-12-23): tested macOS 1.1.1 build 3
  (live Accessibility/screenshots + code audit) and Android 1.1.1 versionCode 3
  on Medium_Phone emulator, including live Mac↔Android relay pairing, themes,
  onboarding/help/settings/updates, connected/paired plugin panels, notifications,
  battery, SFTP, remote volume/commands, update check UI and unpair. Automated
  suites PASS: macOS 158/158, Android 48/48. Logged 11 open bugs priority-wise in
  Flowlist Sethu/Bugs with detailed bullet notes and NOT fixed (pending user
  approval): HIGH 01MAG808KCJ71WV42SH6PDR39G (Add device by IP creates invalid
  synthetic manual device and fails); MEDIUM 01MAG808TJCE1CC2P7WVZHDN2X (Glass
  theme bordered buttons white-on-light low contrast), MEDIUM
  01MAG8090Y4DSFXHC00CJDP0HP (stale global SMS packetNotAllowedWhileUnpaired error
  banner after pairing); LOW 01MAG80978Z56CTZTY39WMMCH8 (outgoing Reveal no-op),
  01MAG809DP3GE817C05E3X4AF3 (Android device name field stale/unsanitized after
  Save), 01MAG809KZZABTXWBG9V2NV9RX (Help says 6-char pairing code vs 8),
  01MAG809T380AEKBW2N6TTD4MX (ping shortcut inconsistencies), 01MAG80A0DKAM2SNVDTYNSMDCH
  (UNKNOWN UNKNOWN 0/4 connectivity label), 01MAG80A6MZG4C2VKRV487C1WZ (SFTP
  panel stale connection info), 01MAG80ACYEY2VXWQ8CW8ADRAJ (offline Connect
  no-op / Pair offered disconnected), 01MAG80AK8XGKCK9NF8AVGJ84A (Android manual
  hosts cannot be removed/invalid input silent). Testing record
  added in Flowlist Testing; test environment cleaned up/unpaired.

- Refreshed-downloadable update-check fix (2026-12-23, Flowlist task
  01MAGAQMGCVWBBSJHZWB4YBEWH): in-app update checks now compare version, then
  published build (`CFBundleVersion` / Android `versionCode`), then an embedded
  source fingerprint. `scripts/release_metadata.py` computes the deterministic
  fingerprint (b991f3f7484e13b0b369 at verification) and writes/merges a hidden
  `<!-- sethu-release: {...} -->` release-notes marker;
  `package-release.sh`/`build-android.sh` embed it (`SethuBuildFingerprint` in
  project.yml info.properties + `BuildConfig.SETHU_BUILD_FINGERPRINT`),
  write `dist/release-metadata-<platform>.json`, and update
  `docs/release-notes.md` for default dist; `release.yml` merges both metadata
  files and runs `gh release edit` when refreshing an existing tag. Parsers
  fall back to the human-readable `macOS X (build N)` / `Android X (versionCode N)`
  line in older releases such as v1.1.1. macOS 165/165 and Android 50/50 tests
  pass; temp Release DMG/APK builds verified fingerprint/metadata/checksums/
  codesign/aapt2; live GitHub v1.1.1 checks verified 1.1.0 update available,
  1.1.1 same fingerprint up to date, refreshed fingerprint/build 4 update
  available; live Release app Settings -> Updates -> Check for Updates shows
  “Sethu 1.1.1 (3) is up to date.” Logged fixed bugs in Flowlist Sethu/Bugs:
  HIGH 01MAGAQMPGY59DVRZ1JJ166HT1 (stale update result for refreshed
  downloadables), MEDIUM 01MAGAQMVJ9TD39080P15X9T7Q (xcodegen erased
  SethuBuildFingerprint from Info.plist), MEDIUM 01MAGAQN0P5DWVHTEJZ66JTGME
  (release workflow skipped gh release edit on existing tags / dropped Android
  metadata artifact). Testing task 01MAGAR0C7R4HKARSQA6HSG9V1 in
  Sethu/Testing. Local Release app (1.1.1 build 3, fingerprint
  b991f3f7484e13b0b369) installed at /Applications/Sethu.app; dist/ release
  artifacts and GitHub release not republished; temp test app/process cleaned
  up.

- Version display cleanup + mandatory version bump (2026-12-23, Flowlist task
  01MAGC6RCBKBFTWQAPGQSNEMJ1): removed internal build counts from all
  user-facing version/update strings on macOS and Android (Settings shows
  “Sethu 1.1.1”, status “Sethu 1.1.1 is up to date.”, update “Update available:
  Sethu 1.2.0.” / Android “Update available: v1.1.1 (current: v1.1.1)”);
  build/versionCode and fingerprint comparison remain internal for refreshed
  downloadable detection. `bump-version.sh` rejects same-or-lower marketing
  versions so updated downloadables visibly change the app version. macOS
  166/166, Android 50/50 tests pass; temp Release DMG (2,486,780 bytes SHA-256
  518cea9163c82cf4cea1d12c8cfb0ef0cd241cf0e3f7956466973bba02453be4) and APK
  (933,063 bytes SHA-256
  1b0caf1fb99e8f8ad5c9561de2ca1ae1328f12142eaec1e913a0473b720ddd57) both
  fingerprint 6a2a2158e73a4feb5751; local `/Applications/Sethu.app` updated and
  live UI check shows “Sethu 1.1.1 is up to date.” with no `(3)`/build suffix.
  Logged fixed UI bug in Flowlist Sethu/Bugs:
  MEDIUM 01MAGC6RJ6NPHAF033651T21HF (update UI exposed build counts).

- v1.1.2 release (2026-12-23, Flowlist task 01MAGCETNGNDFSHHW0RDBK7JFE): bumped
  1.1.1 build 3 -> 1.1.2 build 4 / Android versionName 1.1.2 versionCode 4;
  built refreshed downloadables in dist/ with source fingerprint
  1297153575a474087e76: `Sethu-1.1.2-unsigned.dmg` 2,486,806 bytes SHA-256
  b52809e58410f27f01a8b045a31a2c9ce2a80dae21362cb30b1dbb20090a697e and
  `Sethu-1.1.2-android.apk` 933,067 bytes SHA-256
  43c3f1a00ef50478aaddc93c18867382d75f741d73a78d960875bf209857b5ec plus
  combined SHA256SUMS.txt and release-metadata markers. macOS 166/166, Android
  50/50 tests; DMG mount/codesign/Info.plist 1.1.2 build 4, APK aapt2
  versionName 1.1.2 versionCode 4, BuildConfig fingerprint and checksums
  verified; docs/release-notes.md updated for 1.1.2; local Release app installed
  at /Applications/Sethu.app (1.1.2 build 4). Main branch pushed and GitHub
  release v1.1.2 published with refreshed DMG/APK/SHA256SUMS.txt.

- v1.1.3 release + marker parser fix (2026-12-23, Flowlist task
  01MAGCQK30Z5PFJJXWY0JBJKZ9; bug 01MAGCQJXVBSZ94ZBV26SVZ3ZN): live v1.1.2
  verification found release-note prose contained an example
  `<!-- sethu-release: {...} -->` before the real marker, so parsers stopped
  early and returned no fingerprint. Fixed Swift/Android marker parsing to scan
  all occurrences until valid target metadata decodes; added regression tests
  (macOS 167/167, Android 51/51 tests). Bumped 1.1.2 build 4 -> 1.1.3 build 5 /
  Android versionName 1.1.3 versionCode 5; built refreshed dist artifacts with
  fingerprint 285c2479df518d5d6a07: Sethu-1.1.3-unsigned.dmg 2,486,496 bytes
  SHA-256 5dd6bab63d8494f1b06c53c23d2dfd5780b9ae09e9d59a4239e083be82b2b3b4 and
  Sethu-1.1.3-android.apk 933,231 bytes SHA-256
  240242f4516a6096b27efd8bf06a40c76853ec01526de378847748ffdba190d0 plus
  combined SHA256SUMS.txt and release metadata markers; DMG/APK/codesign/aapt2
  verified; docs/release-notes.md/README/CHANGELOG updated for 1.1.3; local
  Release app installed at /Applications/Sethu.app (1.1.3 build 5). Main branch
  pushed and GitHub release v1.1.3 published with refreshed DMG/APK/SHA256SUMS;
  v1.1.2 superseded/archived. Tag-triggered duplicate release workflow canceled
  to preserve manually verified assets; live latest release/body marker and
  in-app checks verified.

- In-app updates release v1.1.4 (2026-12-23): implemented in-app updater on
  macOS (`Sources/App/InAppUpdater.swift` + AppModel/Settings Update Now,
  download DMG, GitHub digest check, mount/verify version-build-fingerprint/
  codesign, stage and helper swap+relaunch) and Android (MainActivity Update
  Now download APK with progress, SHA-256 digest check, `ApkFileProvider`
  content URI + system installer, `REQUEST_INSTALL_PACKAGES`). Bumped 1.1.3
  build 5 -> 1.1.4 build 6 / Android versionCode 6; dist artifacts fingerprint
  3252d241859871399c6b: DMG 2,515,274 bytes SHA-256
  fdf5a9a6d1dd8ec499935239185dcc5f32c74fa09d6c7be5c72273e0415c74e4, APK
  937,023 bytes SHA-256
  27279f2b8236c86c76f977256c7c4c36737f0960f54c31060d8614d12ed19690.
  macOS 169/169, Android 52/52 tests; macOS updater harness passed real
  download/digest/mount/validate/swap flow; docs release notes/README/
  CHANGELOG/test-matrix updated.

- In-app updater release v1.1.5 (2026-12-23, Flowlist task
  01MAGET2WQKHMGV319HBVE9KNP): refreshed release (macOS 1.1.5 build 7 / Android
  1.1.5 versionCode 7, fingerprint 986932b11d39c06b8841) so the v1.1.4 build
  with the in-app updater can upgrade entirely in-app. Artifacts in dist/:
  Sethu-1.1.5-unsigned.dmg 2,515,282 bytes SHA-256
  997e4a9983a5380a83f42ffe21002009c003fc3facd6b9669c6029193857f049 and
  Sethu-1.1.5-android.apk 937,027 bytes SHA-256
  9eb72b17e664228ad0ac008c29b9e5d27821436297dec43330bc9bd821c1fcbc plus
  combined SHA256SUMS.txt and release metadata markers. Verified macOS
  169/169, Android 52/52 tests; DMG mount/codesign/Info.plist 1.1.5 build 7,
  APK aapt2 versionName 1.1.5 versionCode 7, digest/size parsing from live
  GitHub release (sha256:997e4a99…, 2515282) and live decision 1.1.4 -> update
  available / 1.1.5 -> up to date. Main commit b471663 pushed; GitHub releases
  v1.1.4 (commit 2a795b5) and v1.1.5 published with refreshed assets; duplicate
  tag release workflow runs canceled. Full UI in-app update verified on a
  temporary v1.1.4 app copy: Settings -> Check for Updates showed “Update
  available: Sethu 1.1.5.”, clicking Update Now showed “Downloading and
  preparing Sethu 1.1.5…”, swapped the temp bundle to 1.1.5 build 7 fingerprint
  986932b11d39c06b8841 and relaunched automatically. Local /Applications/Sethu.app
  intentionally left at v1.1.4 (build 6) showing Update available 1.1.5 for the
  user to trigger in-app; temp copy/process removed.

- v1.1.6 bug-fix round (2026-12-23): fixed all 11 Flowlist Sethu/Bugs items:
  HIGH manual add-by-IP synthetic device (separate manual endpoints + remove UI
  + no manual: ID, real identity registers device); MEDIUM Glass button contrast
  (custom readable glass button style + picker contrast), stale plugin error
  (device-scoped errors, clear on connect/pair/disconnect/selection, SMS panel
  gated on paired+connected+supported); LOW outgoing Reveal sourceURL, Android
  name field sanitized sync, Help 8-character copy, Ping Selected Device
  shortcut ⇧⌘P with selected-connected target + disconnected Pair disabled, UNKNOWN
  connectivity label formatter/filter, SFTP live connection info via
  PluginEvent/DevicePluginState, offline Connect/Pair gating + missingEndpoint
  guidance, Android manual host validation/remove/inline error. macOS 173/173,
  Android 53/53 tests; temp v1.1.6 UI verified Help/menu copy and Glass
  screenshot contrast. Bumped 1.1.5 build 7 -> 1.1.6 build 8 / Android
  versionName 1.1.6 versionCode 8; dist artifacts fingerprint
  dccd66d6c75d78d4d9ad: DMG 2,565,636 bytes SHA-256
  ecc72923ffaccd0de84480ba72bafa788d63fd4b1696c72da25623cc5fa6cadc, APK
  938,295 bytes SHA-256
  a8429906b9566f5c599acb81ca2fdc7beff6395112793de36f8294c5ef35cfad.
  docs/release-notes.md/README/CHANGELOG/test-matrix updated; dist verified.
  Flowlist bug-fix task 01MAGNF2XGYPSYCA63R0P9BWS0 and testing task
  01MAGNF32ZN5YNPMZ56SN8W3GS completed; all 11 Flowlist Sethu/Bugs tasks
  completed with resolution notes. GitHub release v1.1.6 published and
  tag-triggered duplicate release workflow canceled.

- v1.1.7 release (2026-12-24): Android redesign (Android MainActivity) with
  frosted-glass header (blurred gradient blobs, 60% glass tint, light border,
  shadow, opaque title/connection/History/Refresh pill buttons), smooth gradient
  ripple pill buttons/elevated cards, bottom nav Devices/Transfer/Settings/Help,
  dedicated Transfer page (text/link/file/clipboard + target status + received
  folder + recent transfer activity), selectable Light/Dark/Ocean/Sunset/Forest
  themes persisted in sethu_ui, History dialog, Help page. Android contacts
  permission flow in SethuCore: foreground prompt or high-priority notification,
  notification deep-link extra request_contacts_permission, auto-resend UID
  list on grant, Settings Allow contacts sync button. macOS: Glass button style
  upgraded smooth rounded gradient/outline/shadow/press scale, root
  buttonBorderShape rounded 10, DeviceDetailView sections full-width aligned;
  Keychain prompts eliminated (CertificateStore.defaultStore file-only 0600,
  KeychainPromptGuard disableForSession in AppModel.start, TLSIdentity temp
  keychain non-locking/unlocked + prepareForTLS before every handshake).
  Bumped 1.1.6 build 8 -> 1.1.7 build 9 / Android versionName 1.1.7 versionCode
  9; dist fingerprint 7344c4d016577a5a3c94: DMG 2,572,836 bytes SHA-256
  c093a98c4e169142a95ec1fb73e7a76b0aab50029afc0426fbc91dd4b99d61d2, APK 946,755
  bytes SHA-256
  713afb4125e7aa35156551a9021255898b011c3c0118205a7dca935045937c72.
  macOS 173/173, Android 53/53 tests; emulator screenshots verified redesign,
  live Dark theme switch and Contacts permission popup/deep-link. docs/release-
  notes.md/README/CHANGELOG/test-matrix updated.
  Flowlist: task 01MAJT8PVX7SJTZRVK47273W7Z, bugs
  01MAJT8Q42NNK0CGRPPKJPDA7Q (Keychain prompt) and
  01MAJT8Q9M7DQXM3QQA5C7960F (contacts permission) completed; testing
  01MAJT8YZD2JSPSADCWWABCZY9 completed. GitHub release v1.1.7 published;
  duplicate tag release workflow canceled.

- v1.1.8 themes + transparent headers (2026-12-24): added Aurora + Rose to
  macOS AppearanceMode (10 themes total) with palettes/preview cards, and added
  System/Glass/Midnight/Aurora/Rose (plus existing Light/Dark/Ocean/Sunset/
  Forest) to Android palettes with compact 2-column Settings theme grid; header
  glass alpha reduced to 0x66 (~40%) with stronger blur/border/shadow. macOS
  window uses transparent full-size titlebar/toolbar (WindowChromeConfigurator,
  hidden title, themed background, toolbarBackground hidden) so content runs
  edge-to-edge behind traffic lights. Bumped 1.1.7 build 9 -> 1.1.8 build 10 /
  Android versionName 1.1.8 versionCode 10; dist fingerprint
  22648fdb325dc3cd2422: DMG 2,577,792 bytes SHA-256
  4497c4ee84dba6bbc1cd1696dd2c1fa54606e3290918e6a682b9614cc3723cfa, APK 947,423
  bytes SHA-256
  71e20edd9493322c944ba006a77628299c6ce9e8fae80eedc2600a47468e9d80.
  macOS 173/173 (theme count test updated), Android 53/53; temp macOS Release
  screenshot verified transparent header + 10 theme cards; emulator screenshot
  verified Android transparent header + 2-column theme grid.

- v1.1.9 header readability fix (2026-12-24): added MacWindowHeaderBackdrop
  overlay in ContentView (ultraThinMaterial frosted scrim + theme tint + hairline
  divider) behind transparent full-size macOS titlebar/toolbar so fixed “Sethu”
  title/Refresh remain readable while scrolled content blurs under header instead
  of mixing. Bumped 1.1.8 build 10 -> 1.1.9 build 11 / Android versionName 1.1.9
  versionCode 11; dist fingerprint 41c1ec7392f8a373bc18: DMG 2,585,745 bytes
  SHA-256 0a40481b74d24add9cc81fef0bdea0b3d529eb89fee4af69d6c7d2293569da95,
  APK 947,427 bytes SHA-256
  6f2fa46cd6b01376cdef1a574800f08a405af9cc0c37f5d50fa0834c96ea9cf6.
  macOS 173/173, Android 53/53 tests; temp v1.1.9 Glass app scrolled screenshot
  verified frosted header scrim readability. docs updated.

- v1.1.10 Android header scrim (2026-12-24): applied macOS-style frosted header
  scrim to Android (subtle top highlight gradient + hairline bottom divider +
  ~40% glass tint/border/shadow over blurred backdrop, opaque title/Connection/
  History/Refresh) so fixed header stays readable/separated from content.
  Bumped 1.1.9 build 11 -> 1.1.10 build 12 / Android versionName 1.1.10
  versionCode 12; dist fingerprint e25078670b57079f2900: DMG 2,585,761 bytes
  SHA-256 47b2bfffbd7c04f9f0b4efab4a8a1966edb0092f19a93ce509b79ae68c303883,
  APK 947,415 bytes SHA-256
  51c590d568d864ecdb84564bbaf26a9c6f4d78c91e149bb72d93d0e00c909f2b.
  macOS 173/173, Android 53/53; emulator screenshot verified Android header
  scrim + 10 theme grid.

- v1.1.11 compact Android header (2026-12-24): dynamic header height
  statusBarHeight + 66dp (~90dp vs fixed 136dp), title 24sp/status 12sp/tighter
  padding/22dp corners/compact History-Refresh pills; frosted scrim
  highlight/divider retained. Bumped 1.1.10 build 12 -> 1.1.11 build 13 /
  Android versionName 1.1.11 versionCode 13; dist fp 46db0fe45a101b821d4e:
  DMG 2,585,773 bytes SHA-256
  b54a30b2d6b64da60545fe38ec875138387dd9514cefb38abe59e8847e62ebd2, APK
  947,439 bytes SHA-256
  5deb4c321b59e219d5452bbaa73c83eac41b83032061bbf17f74501389fec6d5.
  macOS 173/173, Android 53/53; emulator screenshot verified compact header.

- v1.1.12 Android floating compact glass header (2026-12-24): header now a
  floating rounded frosted card (10dp side margins, 2/4dp vertical margins, 24dp
  corners, statusBarHeight+56dp (~80dp), 21sp title, 11sp status, compact 11sp
  History/Refresh pills, highlight/divider/tint/border/shadow retained). Bumped
  1.1.11 build 13 -> 1.1.12 build 14 / Android versionName 1.1.12 versionCode
  14; fp 2a7365fb40c888ed3ab5: DMG 2,585,794 bytes SHA-256
  65accdd976f31f153d3a23d10ab37e59f55bd4f280b715513b16817d9edfde36, APK
  947,483 bytes SHA-256
  dca9d2ffc1898128a99af745c0ccfa79f47901e4c293bf9eead3453744124c7f.
  macOS 173/173, Android 53/53; emulator screenshot verified floating header.

- v1.1.13 stale-session dedupe (2026-12-24): macOS DeviceManager removes
  unpaired devices on deviceLost, prunes superseded unpaired duplicates by
  normalized name/type on discovery/adopt, removes old paired sessions same
  name/type from devices/store/links on new pairing completion, and startup
  dedupes stored paired sessions keeping latest pairedAt. DiscoveryService
  removeDevice added. macOS 175/175 tests (2 new), Android 53/53. Bumped 1.1.12
  build 14 -> 1.1.13 build 15 / Android versionName 1.1.13 versionCode 15; fp
  4b849ce8080f0bef87bb: DMG 2,594,200 bytes SHA-256
  0ad529b1ac9713c6dbfcf309c07597928903f4aa3825ceb91965cce8061e054d, APK
  947,487 bytes SHA-256
  efb8b53df5afea57cef01944abce3ef1918a5742694ad9c0081ffe5c23ac2418.

- v1.1.14 transfer visibility (2026-12-24): Android Transfer page lists
  received files (name/size/time/sender) with Open via new read-only
  SethuFileProvider (.files) and scans existing Sethu Downloads; persisted
  transfer history in sethu_transfers prefs (latest 100); macOS SharePlugin
  persists finished transfers to share-transfers.json (0600, latest 200),
  AppModel merges live+history, TransferRow shows timestamp and Open+Reveal for
  sent/received files. macOS 177/177 (2 new tests), Android 53/53; emulator
  verified received file listed and Open resolver launch. Bumped 1.1.13 build
  15 -> 1.1.14 build 16 / Android versionName 1.1.14 versionCode 16; fp
  1e89347e5e7df8d85071: DMG 2,607,564 bytes SHA-256
  cd1aca0f3ad51d629bb915d4a3340314e05ed1f98b12dbdd2c85609b53598691, APK
  952,203 bytes SHA-256
  eb317927d50d66a7b542cd1dd7977d811984014f83cf71f744ea0991e005dc5c.

- v1.1.15 Android incoming receive hardening (2026-12-24): receiver falls back
  across external Downloads → internal Downloads → cache Received; retries
  payload connect 3x (3s timeout), payload read timeout 60s; success recording
  decoupled from file receive; failure reason stored/displayed in history;
  SethuFileProvider resolves exact path query inside receive dirs. macOS
  177/177, Android 53/53; emulator end-to-end Swift KDC sender transferred
  370,244 bytes to Android app and saved/recorded completed. Bumped 1.1.14
  build 16 -> 1.1.15 build 17 / Android versionName 1.1.15 versionCode 17; fp
  c25171bb581a3895356b: DMG 2,607,574 bytes SHA-256
  8aae106d990aea8edbf64adc0d36e694ddc423e450ae83ec11dd3f68c2e113e2, APK
  953,143 bytes SHA-256
  c66d10e12cf6ca1fbba2cd386b93387d11065861ec2636998ebe5c0c9c7e5be9.

- v1.1.16 Android stale failed transfer cleanup (2026-12-24): loadTransfers
  drops legacy failed rows with no reason (v1.1.14 format); completed incoming
  transfer removes earlier failed incoming rows for same filename. macOS
  177/177 (unchanged), Android 53/53. Bumped 1.1.15 build 17 -> 1.1.16 build
  18 / Android versionName 1.1.16 versionCode 18; fp d8b0951c752f9765a1ca:
  DMG 2,607,562 bytes SHA-256
  ff152dc1b936276b043fe010b1546208e74d3091874d8cab72e931da06998e4e, APK
  953,251 bytes SHA-256
  959b7a45be485363c512b8c9b872ed4f870a755330d779c631759291c56a5f12.

- v1.1.17 bidirectional payload roles (2026-12-24): custom capability
  sethu.vault.payload.inverted; Android share sender body
  sethuPayloadRole=macServer and TlsConnection client side, Mac
  receivePayloadSync TLSChannel .server; standard peers unchanged. Fixes Mac
  tlsReadFailed(-50) on Android→Mac. Android sendShareFile now records actual
  payload result/error (was always completed), early failures recorded, 16KB
  chunks. Emulator verified Android→Mac 216,243 B via picker with role=macServer
  and sequential Mac→Android exact filenames 58,843 + 381,912 B both saved/UI.
  macOS 177/177, Android 53/53. Bumped 1.1.16 build 18 -> 1.1.17 build 19 /
  Android versionName 1.1.17 versionCode 19; fp 63689acca38803571315: DMG
  2,608,053 bytes SHA-256
  599332820be175ebac983e887061c0bfd64c494dd4da22ce992efe1822938083, APK
  953,755 bytes SHA-256
  7721f95adda0aae33b84acf0fbf2d9c274351687b78f2eddfcd96597fa93595f.

- v1.1.18 Android updater cache/no phantom update (2026-12-24): downloaded
  update APK cached with version/url/SHA-256 prefs; valid cache shows Install
  Update and launches installer without re-download; up-to-date clears cache;
  permission return calls cache-aware startPendingUpdate. UpdateChecker ignores
  empty local fingerprint so same version/build local builds show up to date.
  Emulator verified empty-fingerprint 1.1.17 up to date; 1.1.16 downloads once
  then cache reuse Install Update opens installer with unchanged mtime. macOS
  177/177, Android 53/53. Bumped 1.1.17 build 19 -> 1.1.18 build 20 / Android
  versionName 1.1.18 versionCode 20; fp ea3c7de38a16ad0fbec0: DMG 2,608,044 bytes
  SHA-256 0b2e385005938e4d3b4f272c879e270207d771d651b269e2632b15e1592851ca,
  APK 954,371 bytes SHA-256
  bf80058324eec8f95aa76da9ebc4ca58bbac8694f0f6e5e3e3b50605a7d0c157.

- v1.1.18 updater selection refresh (2026-12-27, Flowlist bug
  01MAVQ2FH64ERMSN62WJZMV4VA): fixed all three update checkers to fetch
  `releases?per_page=100`, skip draft/prerelease entries and select the highest
  stable numeric version instead of trusting `releases/latest` (which could
  offer 0.1.2 while 0.1.3 exists); Windows now reads installed version from
  the assembly at runtime. Commit f22cb11; Windows Core 39/39, macOS 216/216,
  Android UpdateCheckerTest 9/9 + CI build-android.sh; live GitHub API checks
  selected v1.1.18 with no downgrade. Refreshed v1.1.18 assets with fp
  1fd2a156f965ff157502: DMG 3,342,960 B SHA-256
  9e41e8546e88e3e267e5c925630175130553fcf1dcefd70d8a6ce5e23c645568, APK
  1,035,835 B SHA-256
  a11f1f2df07528b1eb9db230c9ac8a76ed199b40d2197810fd32494d91957dec, preview
  45,308,889 B SHA-256
  2b91026f5ccf15d8a2ee84819436383a15180cb5218e45054c1ad28b83f83f94, setup
  40,528,872 B SHA-256
  637d0fd303346a25fbf516ce8fe267ef387ad8ea4385b3d23d2cbcd359c1d241.

- Sethu Handoff (2026-12-28, Flowlist project Sethu/Handoff): added
  `sethu.handoff.item` / `.ack` / `.sync` protocol + unified `HandoffItem`
  schema and capability negotiation on macOS/Android; persistent offline FIFO
  queue (0600 `handoff-queue.json` macOS, internal storage Android) with
  reconnect flush, explicit ack delivery, disconnect requeue and id dedupe.
  macOS menu-bar Handoff Shelf dropzone + Cmd+V paste, inbox timeline with
  thumbnails/actions, opt-in FSEvents screenshot watcher, on-device Vision OCR,
  Copy Text (OCR) and Send to Flowlist (URL template → Flowlist CLI `add
  --stdin` → JSONL hook → clipboard). Android translucent Share Sheet target
  "Send to Sethu Handoff" (ACTION_SEND / SEND_MULTIPLE text/URL/images/files,
  offline toast Queued/Sent to Mac) and Drop-tab Handoff Inbox with previews,
  Copy, Copy OCR, Open and Share. Tests: macOS 232/232 (16 Handoff tests incl.
  Vision OCR + live FSEvents), Android 86/86 (5 Handoff tests), release APK
  built/signed/verified via `scripts/build-android.sh 1.1.18`. Tags/version
  unchanged (1.1.18 build 20).
- Handoff hardening/performance audit (2026-12-28): ack sender binding and
  authenticated source id override; attachment size/payload mismatch rejection
  before receive; corrupt queue backup; 20-item Android share cap and 500-item
  stored history cap; single-pass SHA-256+CRC32 with concurrent Vision OCR on
  macOS; cached bounded-size thumbnails on macOS/Android; Android signature
  skips for unchanged Handoff/pasteboard/manual-host/received-file lists;
  compact queue JSON. Follow-up audit bug fixes: Android Share activity now
  stays alive until URI copy/queue completes; resolved DISPLAY_NAME used for
  shared filenames/kinds; localized macOS screenshot names recognized;
  Send to Flowlist CLI/hook off main actor; Android text send worker + accurate
  Sent/Queued toast after ack; Copy OCR Text label. Full verification: macOS
  236/236 (20 Handoff tests), Android 87/87 (6 Handoff tests), Windows Core
  39/39, macOS Release build OK, Android release APK built/signed/verified via
  scripts/build-android.sh 1.1.18.

- v1.1.18 all-downloads refresh (2026-12-28, commit 548a10e): rebuilt every
  platform download from current main with fingerprint `0c1b7c1dd8d3bf8100d1`
  (same version/build 20) and uploaded to GitHub release v1.1.18:
  DMG 3,563,502 B SHA-256
  cc7bdeb354e035370a4f9be4ada00a3d62c622d3e91e48834be7f314c005c07f,
  APK 1,056,279 B SHA-256
  e273e4f69a50a5bbc2807167a2aa7b73f61e05d075eeb5bc7b38f86618614f10,
  Windows preview 45,308,889 B SHA-256
  ef32f1a32842bb5f38b9935ccd6d582b14b37a38d59479106a7b1d6d624750bf,
  installer 40,529,362 B SHA-256
  1ff63f67dea8e3d68e3a2240e8bbd51e1f5d0c71dafd0cb520544ca149fb3e30.
  macOS/Android artifacts verified (DMG mount/Info.plist/codesign, APK
  version/aapt2/dex fingerprint); combined SHA256SUMS and release notes updated.

- Themes refresh (2026-12-28): replaced all old themes on macOS, Android and
  Windows with six developer themes and official dark palettes: Catppuccin
  (Mocha), Nord, Gruvbox (Dark Medium), Everforest (Dark Medium), Tokyo Night
  (Night), Rose Pine. macOS AppearanceMode schema v4 with legacy decode
  mapping; Android ThemeSupport + ThemeSupportTest (3 tests: catalog, legacy
  migration, palette contrast); Windows UserPreferences/ThemeManager updated
  with legacy mapping and palettes; settings cards/buttons updated; 8 accent
  colors retained. Verified macOS 236/236 tests, Android 90/90 tests (Gradle
  release unit tests + APK build), Windows app Debug build + 39/39 Core tests
  + Windows ThemeManager palette/migration check.

- v1.1.18 themes + Liquid Glass flagship + native trailing toolbar refresh
  (2026-12-28, commit 73c2db0): replaced themes on macOS/Android/Windows with
  Catppuccin, Nord, Gruvbox, Everforest, Tokyo Night and Rose Pine (official
  dark palettes, legacy theme key normalization, 9 accents with White
  default), added **Liquid Glass** ("Frosted prism & deep translucency") as the
  seventh theme on macOS/Android (true layered translucency, behind-window
  NSVisualEffectView `.hudWindow` vibrancy + 72% `#0A0F1A` tint on macOS,
  Android radial midnight backdrop + RenderEffect blur API 31+; `.ultraThinMaterial`
  / frosted glass surfaces with directional 1px white 26%→5% specular rims,
  cyan `#38BDF8` accent + `#6366F1` secondary highlight, text tokens
  `#F8FAFC`/`#CBD5E1`/`#94A3B8`, prism-gradient picker swatch + luminous
  selected state; Windows preview retains six themes), moved macOS Refresh
  into the window title bar as a plain native trailing toolbar button
  (`Label("Refresh", systemImage: "arrow.clockwise")` + `.help("Refresh")`,
  native system capsule chrome, no custom circle), and rebuilt/uploaded all
  v1.1.18 downloads with fingerprint `55ac2e2bc9ba599a52d8`: DMG 3,688,730 B SHA-256
  `dbff12116b2768dd092b18154bf7f6bb5966443fd3340fe72a1a10229750b252`, APK
  1,065,099 B SHA-256
  `906d88235362dc5d357419cf7cc01f3f0187ed56e5b113c2ba1067492664d955`,
  Windows preview 45,308,889 B SHA-256
  `d34a2920b537651e1fa5436f633ffe2b6cb301b826704769d0817b20d4e35c61`,
  installer 40,530,004 B SHA-256
  `2132958153753032e8b3954ade3c521cff95c266a003a30d9a774b1490fa2317`.
  Verified macOS 237/237 + Release DMG mount/codesign, Android 93/93 + APK
  version/fingerprint, Windows CI build/39 Core tests, remote checksums.
- White accent default (2026-12-28): added White to macOS/Windows accent
  palettes (9 total, White first) and made it default for new/reset
  preferences; macOS schema v5 migrates legacy default Blue -> White while
  preserving custom accents and keeps dark checkmark contrast on the white
  swatch; Windows preferences v2 migrates legacy Blue -> White while preserving
  explicit v2 Blue. Verified macOS 236/236 tests, Windows build + 39/39 Core
  tests + prefs migration check, Android unchanged 90/90.

- Header refresh placement (2026-12-28): macOS ContentView refresh button now
  lives in the window title bar via the detail column's `.toolbar`, sitting on
  the trailing (right) edge aligned with the sidebar toggle and traffic lights.
  It is a plain native toolbar `Button` using
  `Label("Refresh", systemImage: "arrow.clockwise")` with `.help("Refresh")`
  (no custom background/overlay/fixed frame/custom button style) so it uses
  system toolbar chrome without a double-ring look; the earlier floating
  top-right content overlay (which could overlap cards below the header) was
  removed. Verified on rebuilt local /Applications/Sethu.app via screenshot;
  236/236 macOS tests; Android header keeps History then Refresh rightmost.

- Liquid Glass flagship theme (2026-12-28): added seventh theme on macOS and
  Android (`AppearanceMode.liquidGlass` / `ThemeSupport` key `liquidGlass`,
  displayName "Liquid Glass", subtitle "Frosted prism & deep translucency");
  Windows preview retains six themes. macOS: schema unchanged v5; legacy key
  `glass` still maps to Catppuccin; aliases liquidGlass/liquid glass/liquid_glass/
  liquid-glass accepted; 9 accents unchanged with Liquid Glass forcing cyan
  `#38BDF8` accent + `#6366F1` secondary highlight. Added NSVisualEffectView
  `.hudWindow` behindWindow vibrancy (window non-opaque + clear background),
  `ThemeBackground` 72% `#0A0F1A` tint + radial midnight/cyan/indigo glows,
  `ThemedGroupBoxStyle` glass material + 7% white + directional 1px white
  26%→5% specular rim, sidebar material + rim, MenuBarPopover / OTPGlassHUD /
  SpatialBridgeView / ContextRulesCard / Feed / Pasteboard / Handoff / Drop
  Shelf / Services / Vault thumbnail glass overlays, prism-gradient picker
  swatch with gloss/rim/cyan dot and cyan-white selected border/glow/checkmark.
  Android: `LiquidGlassBackdropView` radial `#080D18`→`#0F172A` + cyan/indigo
  glows with RenderEffect blur on API 31+; `GlassSurfaceDrawable` translucent
  frosted cards with 1dp top-left→bottom-right gradient rim; `LiquidGlassSwatchView`;
  `rounded()`/`smoothButtonBackground()`/`blendColor()` made glass-aware;
  `ThemeSupport.Palette` adds `secondary` + `secondaryAccent` + `SUBTITLES`;
  theme grid shows subtitles and selected luminous cyan badge. Verified macOS
  236/236 tests; Android 91/91 tests (ThemeSupportTest 4 tests incl. tokens +
  glass-card contrast); release builds compile; local macOS app screenshot
  verified Liquid Glass Bridge/Pasteboard/Settings screens; Android runtime UI
  not emulator-tested (no AVD on host). Local `/Applications/Sethu.app`
  fingerprint `55ac2e2bc9ba599a52d8`; all v1.1.18 downloads refreshed.

- Cross-network sync via Sethu Relay (2026-12-29): added optional relay
  endpoint preference (`AppPreferences.relayEndpoint`; Android
  `sethu_ui.relay_endpoint`) + **Settings → Remote Sync** field on macOS and
  Remote Sync card on Android. `Sources/KDCTransport/RelayProtocol.swift` and
  `Android/.../RelaySupport.java` parse `relay://host[:port]` / `host:port`
  (default 9443), assign deterministic roles by device ID order (initiator =
  pre-TLS sender/TLS server, acceptor = pre-TLS receiver/TLS client), derive an
  opaque SHA-256 pair key from sorted device IDs + sorted pinned SPKI base64
  strings, and emit `SETHU-RELAY 1 <pairKey> <role>\n`. `DeviceManager` and
  `SethuCore` dial paired devices outbound through the relay with retry/backoff
  when no LAN path exists, reusing the existing mutual-TLS/pinned-certificate
  handshake end-to-end; `TransportLinkFactory.connect` gained optional
  `preamble`, Android `connectOutbound`/`handleIncoming` gained relay variants.
  `scripts/sethu-relay.py` is a stdlib asyncio TCP splicer that pairs matching
  rooms and forwards bytes. Verified: relay script live splice test (two clients
  exchanged bytes), macOS 237/237 tests (RelayProtocol + prefs round-trip),
  Android 93/93 tests (RelaySupportTest 2), release builds compile. Pair once
  on same Wi-Fi/Tailscale, then set same relay `host:port` on both devices;
  WAN sync requires a reachable relay server (self-hosted).

- Connection loop fix (2026-12-29, commit 73c2db0): diagnosed from live logs
  and lsof: both Mac and Android auto-connected simultaneously; each side
  adopted a different TLS socket and closed the peer's live socket, looping
  `Connected -> Disconnected tlsReadFailed(-50)` every ~0.5-1s with "no active
  link" errors. Fixed with deterministic LAN auto-connect initiator (smaller
  device ID dials automatically; manual endpoints can dial either way) and
  deterministic preferred-link replacement on macOS DeviceManager + Android
  SethuCore (`registerConnection`), plus macOS TransportLink writeLock to
  serialize whole-packet writes. Verified macOS 237/237 and Android 93/93
  tests, release builds; refreshed v1.1.18 downloads at fingerprint
  `55ac2e2bc9ba599a52d8`.

- v1.1.19 version bump (2026-12-29, commit 5dfc517): bumped macOS 1.1.19 build 21, Android 1.1.19 versionCode 21, Windows 1.1.19 assembly 1.1.19.21 / installer 1.1.19; updated `scripts/bump-version.sh` to bump Windows metadata too. Reason: in-app updater showed no visible new version for refreshed 1.1.18 builds. Fingerprint `9e6069786ffb5bd428cd`; assets: DMG 3,688,739 B `3cd62a1a...`, APK 1,065,099 B `53ff715f...`, Windows preview 45,308,889 B `f546c4a9...`, setup 40,529,854 B `fa0ebb35...`; macOS 237/237, Android 93/93, Windows CI 39/39.

- v1.1.20 Android clipboard/status fixes (2026-12-29, commit f45a3d6): fixed connected-but-waiting UI via Android `updateBridgeUi` fallback to live paired snapshot devices + neutral waiting copy, and macOS AppModel snapshot refresh on deviceConnected/deviceDisconnected; fixed Android THIS PHONE clipboard preview with single-line row + leading clipboard icon + ellipsis, `ClipboardPreviewSupport` URL host formatting (`Clipboard: Copied Link • <host>`) and flattened plain text (160-char cap), with 2 JVM tests. Bumped to 1.1.20 build 22 / versionCode 22; fingerprint `b4aedd752afa5c1f7104`; release v1.1.20 assets DMG 3,688,573 B `6a22d5e2...`, APK 1,065,683 B `3269fd67...`, Windows preview 45,308,893 B `74386b9d...`, setup 40,529,481 B `1dd29b15...`; tests macOS 237/237, Android 95/95, Windows Core 39/39.

- v1.1.21 release (2026-12-29): full audit remediation + UI smoothness + signed Android releases. Bumped macOS/Android/Windows to 1.1.21 build 23 / versionCode 23; release workflow now imports `ANDROID_RELEASE_KEYSTORE_BASE64` + password/alias secrets (configured in repo) and `build-android.sh` requires a dedicated release key instead of the public debug keystore. Source fingerprint `66b44da7a68e494b43e9` (after merging PR #1 Settings window); macOS 240/240, Android 99/99, full `:app:lintRelease` 0 errors, Windows Core 39/39 via CI. Local DMG 3,750,688 B `f902846e…`, APK 1,073,203 B `43ffad16…`; tag `v1.1.21` at `cae8324` triggered Release run `52554791374` (Android/Windows jobs succeeded; macOS runner stayed queued, run cancelled before publish). Release `v1.1.21` published manually from verified local DMG/APK + CI Windows artifacts (DMG 3,750,688 B `f902846e…`, APK 1,073,203 B `43ffad16…`, Windows preview 45,308,888 B `1af9a898…`, setup 40,529,524 B `b42e4ec0…`); remote API digests match. Important migration: debug-signed 1.1.20 APK cannot upgrade in place to release-signed 1.1.21; uninstall/reinstall once.


- v1.1.22 connection fix (2026-12-29, commit `b942332`): diagnosed live connection failure — Mac discovered Android at `.100:1716` but TCP SYN timed out (host unreachable/inbound blocked), Mac paired list was empty and Android (larger ID) only auto-dialed paired peers, so fresh/reinstalled phone could never link. Added Android `ConnectSupport` delayed outbound fallback (paired non-preferred 6s, unpaired discovered Mac 4s) + `ConnectSupportTest` (3 tests). Bumped macOS/Android/Windows to 1.1.22 build 24 / versionCode 24; fingerprint `1753d28a814d9d95615f`; tests macOS 240/240, Android 102/102, lint 0 errors; GitHub Release run `52566597484` all jobs success and published v1.1.22 (DMG 3,806,332 B `d96ca4af…`, APK 1,073,599 B `59e00619…` release-signed, Windows preview 45,308,893 B `80c4b278…`, setup 40,528,976 B `52157798…`). Fresh pairing guide: same Wi-Fi, upward of ~10s for Android fallback dial, tap Pair and compare code; if both directions isolated use manual IP/Tailscale/Relay.

- v1.1.23 sync recovery (2026-12-29): fixed manual IP connection (persisted macOS manual endpoints + 3s re-probe + launch dial, direct dial from Add device by IP, unicast identity reply flag `discoveryReply` on both platforms, Android manual UDP 1716 + Wi-Fi multicast/high-perf locks + battery optimization action, macOS discovery broadcasts 5s); fixed empty Focus Feed (Android detects/prompts Notification Access, requests listener rebind, announces `access` in `sethu.service.state`, resends active notifications on listener connect/Mac request; macOS shows access-off banner and per-permission summary); fixed background clipboard delivery (Android queues remote clipboard + notification + applies on open without overwriting newer local text); serialized per-plugin incoming packet handling on macOS; removed noisy Android automation rule-change sends; restored visible Settings row in macOS sidebar opening dedicated Settings window. Bumped 1.1.23 build 25 / versionCode 25 / Windows 1.1.23.25; fingerprint `fe31f5634cf4f120fcdc`; macOS 242/242, Android 103/103, lint 0 errors; local DMG 3,767,377 B `dc4479f3…`, APK 1,076,883 B `3f1df879…`; installed /Applications/Sethu.app 1.1.23 (25) and copied APK to Downloads/Desktop; Settings sidebar + manual endpoint launch reconnect verified live.

- v1.1.24 sidebar shortcuts (2026-12-30): removed Settings row from macOS sidebar (Settings remains via menu-bar gear and ⌘,); added Shortcuts section directly below Help showing Settings `⌘,`, Refresh Devices `⇧⌘R`, Ping Selected Device `⇧⌘P`; Help page shortcuts list updated. Bumped 1.1.24 build 26 / versionCode 26 / Windows 1.1.24.26; fingerprint `95f60e230b86dfeac980`; macOS 242/242, Android 103/103, lint 0 errors; local DMG 3,779,944 B `0ee2847a…` (installed `/Applications/Sethu.app` 1.1.24 (26)), APK 1,076,895 B `5fea1b93…`; Windows CI run `52654066978` windows job success (preview 45,308,890 B `e42a9da1…`, setup 40,529,507 B `7344e9cd…`); v1.1.24 release published and digests verified; live screenshot confirmed sidebar Help followed by Shortcuts section with no Settings row.

- v1.1.25 connection loop fixes (2026-12-30): fixed re-entrant/shared `AppModel.start()` creating duplicate DeviceManager/DiscoveryService stacks (duplicate UDP + TCP listeners) and inbound link adoption overwriting peer listening TCP port with ephemeral source port; added connection lifecycle logs + Android disconnect diagnostics (`appVersion`, `lastEvent`, `lastCrash` in `sethu.service.state` access) + idle/bidirectional transport regression test. Bumped 1.1.25 build 27 / versionCode 27 / Windows 1.1.25.27; fingerprint `c76a66c6e5579d59ce2a`; macOS 243/243, Android 103/103, lint 0 errors; Windows CI run `52663235140` windows job success (preview 45,308,888 B `dc42ea45…`, setup 40,529,935 B `30a494c7…`); local DMG 3,784,267 B `eaebbb7c…`, APK 1,077,899 B `5ffa35c6…`; v1.1.25 release published and installed `/Applications/Sethu.app` 1.1.25 (27). Phone still on 1.1.24 at verification; loop is phone-side close after initial state.

- v1.1.26 TLS record cap (2026-12-30, commit `1e2b928`): initially attributed connection flipping to Android 16,408-byte TLS records and capped Android plaintext records at 8 KiB (`TlsConnection.writeBytes`); added 64 KiB macOS read buffer, `readRaw` buffer reuse + lock hold, idle/burst/large-packet and concurrent-write tests. Published v1.1.26 build 28 / versionCode 28, fingerprint `cb46410221a628b6f0fe`; macOS 244/244, Android 104/104. Phone updated to 1.1.26 but loop persisted — this diagnosis was superseded by v1.1.27. The 8 KiB cap/test remain harmless.

- v1.1.27 connection flipping actual fix (2026-12-30, commit `afd4151`, tag `v1.1.27`): callback diagnostic trace `[r5>c5][r8216>c2891]` proved SecureTransport's read callback returned a short `recv` as `errSecSuccess`, so Wi-Fi TCP segmentation of each 8,216-byte TLS record made SSLRead fail with errSecParam (−50) and close 50–300 ms after connect; Android saw Broken pipe/reset and reconnected endlessly. `TLSSocketBox.readExact` now loops timed blocking `recv` (1s timeout, 10s no-progress abort) until the exact requested TLS header/record bytes arrive, never returning short success; handshake idle sockets still return `errSSLWouldBlock`; `readRaw` polls outside `ioLock`, holds lock through record completion, restores non-blocking; `close()` shutdown wakes blocked recv. Added `Tests/SethuTests/FragmentedTLSReadTests.swift` (fragmenting TCP proxy 5-byte teaser + chunks, 33 KB packet + 8-packet burst; 2.5s mid-record delay) and verified old 1.1.26 callback fails it while fix passes. macOS **246/246**, Android **104/104**, lint 0 errors. Live: debug fixed build vs phone 1.1.26 one `Connected to …`, 0 closes for 2m37s; installed Release 1.1.27 (29) single session, 0 closes for 4m53s. Bumped 1.1.27 build 29 / versionCode 29 / Windows 1.1.27.29; fingerprint `bfc820ea12ae135e9179`; published v1.1.27 assets: DMG 3,785,431 B `2b0912ab…`, APK 1,077,915 B `72c6d720…`, Windows preview 45,308,890 B `05a418da…`, setup 40,530,209 B `b2cb7077…` (CI run `52669689019` windows success; run cancelled before automated release; manual release published with verified assets). `/Applications/Sethu.app` installed 1.1.27 (29); `~/Downloads`/`~/Desktop` APK 1.1.27; local server port 8000 serves it. Verified old callback failure explicitly: test-host old code log `Active link closed … tlsReadFailed(-50)`.

- v1.1.28 notification sync reliability fix (2026-12-30, commit `641e599`, tag `v1.1.28`): diagnosed from live `usernoted` logs — Android `handleNotificationRequest` sent every active notification twice (in-memory `outgoingNotifications` plus `getActiveNotifications()`), causing duplicate `UNUserNotificationCenter` adds with the same identifier, `Error Swift.CancellationError() in add pipeline` and `present:false`; repeated updates with fresh `requestReplyId` also re-presented identical visible content; stale Focus summary remained after last queued ID removed. Fixed Android per-request `statusBarKey` dedupe; macOS `NotificationPlugin` visible-content presentation fingerprint skips duplicate presenter calls while updating active reply ID/Feed, genuine content updates still present, cancel/dismiss/suppression clear fingerprint; `AppModel.removeFeedNotification` clears `focusSummaryPending` when queued set empties. Added `NotificationTests.testDuplicateNotificationContentDoesNotPresentTwice`. macOS **247/247**, Android **104/104**, lint 0 errors; live 1.1.28 app received new WhatsApp notification into Focus Feed. Published v1.1.28 assets: DMG 3,789,728 B `85209702…`, APK 1,079,959 B `91859284…`, Windows preview 45,308,889 B `fa611d46…`, setup 40,529,694 B `fc1efae6…` (CI run `52680393856` windows success; cancelled before release; manual release v1.1.28). `/Applications/Sethu.app` installed 1.1.28 (30); APK copies in `~/Downloads`/`~/Desktop`; local server port 8000 serves it.

- Windows 1.2.0 Fluent UI overhaul (2026-12-30, commit `9c663c4`, Windows-only tag `windows-v1.2.0`): replaced the flat Avalonia Windows preview with a Windows 11 Fluent/WinUI-inspired shell — Mica/Acrylic `TransparencyLevelHint` + `#0F141E`–`#161D2B` tinted backdrop and radial glows, 5% white frosted cards with 10% specular borders, Inter typography/hierarchy + tabular numerals, cyan `#38BDF8`→`#2563EB` brand gradient and cyan Fluent system accent. Sidebar refactored (brand `Sethu` / `Windows • v1.2.0`, This PC card with hostname/LAN/battery/signal, vector-icon navigation with active pill/indicator/badge, compact paired-device rows with `Phone • Online`/`Laptop • Connected` and battery %, pinned Add Device by IP + gradient `+`, protocol/port details moved to Settings → Diagnostics). Spatial Bridge hero has PC/peer silhouettes, animated cyan signal beam, live telemetry pill (`Connected • 2 ms latency • … Mbps`), unified Send File (primary gradient)/Step Away/Ring Phone/Disconnect actions, live sync caption and contextual pairing row; Ping/Unpair moved to overflow `⋯` MenuFlyout. Context Rules 2×2 frosted cards with colored icon badges + Fluent toggles; Sethu Services now 6 compact scrollable icon tiles with `Active`/`Syncing`/`Ready`/`Mirrored`/`Connected` status pills; Drop/Remote/Feed/Settings/Permissions/Help restyled with shared cards. Window min size 960×640; verified live at 1240×840 and 960×640 with no clipping/overlap/horizontal page overflow; all existing handlers (Pair, Send File, Step Away, Ring Phone, Disconnect, toggles, Add-by-IP) retained plus Refresh/+ Connect new/overflow. Windows-only version bumped 1.1.28→1.2.0 (build 30) in csproj/manifest/iss/fallback; WindowsUpdateChecker recognizes `windows-v1.2.0` / `v1.2.0-windows` tags so Mac/Android ignore the Windows-only release; added core test (Windows tests **40/40**). New `.github/workflows/windows-release.yml` (tag `windows-v*`) published release `windows-v1.2.0` from run `52709607407` success: preview 45,321,273 B `0fbaa3c65dbafee5368ee224740acfcddf87ff6a21adb0fd6dc913a116af9ec4`, installer 40,541,149 B `3ce947b0c36b6e9f51f43ea218bfb4e57fa0cb68e04a01c109a1cd5bdf9295ff` (silent install/uninstall smoke passed); assets downloaded to `dist/`, checksums verified; docs/windows-release-notes.md updated.

- Windows 1.2.0 update visibility fix (2026-12-30, commit `559315d`, docs `dc6f02d`, tag `vv1.2.0`): user on Windows 1.1.28 clicked Check for Updates and saw nothing because the shipped 1.1.28 Windows update checker does `TrimStart('v','V')` on release tags, so `windows-v1.2.0` parsed as invalid; publishing `v1.2.0` would have made macOS/Android see a phantom 1.2.0 without assets. Re-tagged the Windows-only 1.2.0 release as `vv1.2.0`: old 1.1.28 parses it as 1.2.0 and offers update; macOS/Android strip one v → invalid and ignore it. `WindowsUpdateChecker.NormalizeVersionTag` now trims all leading v/V and tests `vv1.2.0`/`windows-v1.2.0`/`v1.2.0-windows`; `windows-release.yml` triggers `vv*` and validates `${TAG#vv}`. Deleted old `windows-v1.2.0` release/tag; new Windows Release run `52710896305` success, published https://github.com/maker224/sethu/releases/tag/vv1.2.0: preview 45,321,271 B `7aaca37e6d2bfad190242d6bf83b3c0554602e120a8a8a9e8ab41f00fabf13b6`, setup 40,541,294 B `2be187e6d76d2834e55ecb5ef01c41e570ce7dcf2e7884d1fdc3cc127f3c9594`; assets downloaded to dist and checksums verified. Live GitHub API simulation confirmed old Windows 1.1.28 parser selects `vv1.2.0` (update_available=True, setup asset found) while macOS/Android parser selects `v1.1.28` and ignores `vv1.2.0`. Windows Core tests 40/40.

- v1.2.1 true in-app self-updates + auto cleanup (2026-12-30, commit `574a33a`, tag `v1.2.1`): user complained clicking update downloaded extra installer files and old versions accumulated on every platform. Windows `MainWindow` now downloads setup internally to `%TEMP%\SethuUpdate`, verifies GitHub SHA-256 + size (fail-closed), spawns hidden PowerShell helper that waits for Sethu exit, runs silent Inno Setup replace in place, deletes temp installer, cleans old Sethu download artifacts from Downloads/Desktop, relaunches `Sethu.exe`; startup deletes stale temp dir; WindowsUpdateChecker now parses SetupDigest/SetupSize; button text `Update Now` (no browser). macOS `MacUpdateInstaller.cleanupStaleArtifacts()` at `AppModel.start()` removes stale `.Sethu-update-*`/`.Sethu-backup-*`/old temp, restores backup if target missing, helper removes staged on failure and old Sethu download artifacts from Downloads/Desktop after swap. Android added `UpdateCacheSupport` + `cleanupInstalledUpdateCache()` on create/resume deleting cached APK/.part/prefs once installed version >= cached version; clearer in-place copy. Tests: macOS **248/248** (new `InAppUpdaterCleanupTests`), Android **105/105** + lint 0, Windows Core **40/40**. Live macOS in-app update verified 1.1.28 build30 → 1.2.1 build31 fingerprint `2e74a262d0071842c536` via Settings Check for Updates + Update Now; app relaunched, no backup/staging/temp leftovers; old Sethu files manually cleaned from Downloads/Desktop (future updates auto-remove). Bumped all to 1.2.1 build/versionCode 31. Release v1.2.1 (cross-platform tag) published with Windows CI run `52713322286` success: DMG 3,791,926 B `2847208746d55e32b76a5d77deb63361cc591f38108b55f93e1770a82b2c8e99`, APK 1,078,163 B `d2a947e1724e0dbf22fc049e6c03fd2df9155c7e7fd059ee594af88ba4a26341`, Windows preview 45,325,669 B `47508b530881dc49c54645410111cbc141703dbe774523b955f4d79371eeb634`, setup 40,545,193 B `4e2abf21ac458841204f0d6f11638bb6c8ca55b38c47a577fe2fa71e109ec747`; downloaded to dist and checksum verified. Migration: Windows 1.1.28/1.2.0 binaries must do one browser install of 1.2.1 (old binary limitation); from 1.2.1 updates are fully in-app. APK 1.2.1 copied to Downloads/Desktop; local HTTP server 8000.
