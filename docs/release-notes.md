# Sethu 1.0.0 — Release Notes

> **Post-release updates complete (rebuilt artifacts uploaded 2026-12-22):** all
> nine bugs found across Tasks 20/21 and break-testing rounds are fixed, plus
> the onboarding UI tweak, Sethu branding cleanup, Settings in-app update
> checker and incoming/missed call sync. **149/149** macOS unit tests and
> **37/37** Android JVM tests pass. Current downloadable artifacts:
> `dist/Sethu-1.0.0-unsigned.dmg` (SHA-256
> `443e505c54f5007a4727a0d104ef71448739348ee25b4defdde54357f3468983`) and
> `dist/Sethu-1.0.0-android.apk` (SHA-256
> `a2ecf4b4960689934798efc7a73ea81f6bb6fd2e31a61041fa12943162bc713c`).
> Source repository: https://github.com/maker224/sethu. Signed/notarized public
> release still requires a Developer ID certificate and notarization secrets.
> See `CHANGELOG.md` [Unreleased] and `docs/test-matrix.md`.

**Release date:** 2026-12-21 (Android APK added, artifacts refreshed 2026-12-22)
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ for the companion APK

## Highlights

- Native SwiftUI macOS app for KDE Connect protocol v8: discover, pair, and
  connect to official KDE Connect peers over TLS with certificate pinning.
- Complete plugin set: ping, battery, clipboard, connectivity report, file/text/URL
  sharing, notifications (actions/replies), find-my-phone / find-this-device, lock
  device (opt-in), run commands (local allowlist), MPRIS media remote, pause music
  during calls, system volume, mousepad/remote keyboard, presenter, digitizer,
  telephony, SMS, contacts, SFTP, and screensaver inhibit.
- Device sidebar, detail view with quick actions and plugin panels, pairing sheet,
  transfers view, settings, permissions onboarding, help, and menu bar extra.
- **Settings → Appearance** with System/Light/Dark theme + Blue/Purple/Pink/Orange/Green/Graphite accent colors, immediate NSApp appearance + SwiftUI tint persistence (preferences schema v2 migration).
- **Settings → Updates** in-app update checker against GitHub Releases (current
  version/build, numeric version comparison, Download Update/Release Notes links,
  friendly error states); permissions onboarding cleanup and Sethu branding
  throughout the macOS and Android UIs.
- **Call sync:** Android sends incoming/missed/answered/ended cellular call events
  to the Mac (with missed-call numbers via Call log permission), the Mac shows
  call alerts and current-call status in the device header, pauses/resumes media
  during calls, and **Mute Ringer** silences/restores the phone ringtone.
- Persistence for trust, plugin settings, commands, contacts, incoming folder,
  appearance, device identity and launch at login.

## Android companion app (added 2026-12-22)

The same `v1.0.0` release now includes **`Sethu-1.0.0-android.apk`** (package
`com.maker224.sethu`, version 1.0.0, minSdk 26 / Android 8.0+), a native Android
app implementing KDE Connect protocol v8 so an Android phone can connect to
Sethu on the MacBook without installing an unrelated KDE Connect client.

- **SHA-256:** `a2ecf4b4960689934798efc7a73ea81f6bb6fd2e31a61041fa12943162bc713c`
  (rebuilt 2026-12-22 with Sethu branding and call sync; also listed in the
  release's combined `SHA256SUMS.txt` with the DMG).
- **Signing:** signed with the standard Android debug keystore (APK Signature
  Scheme v2 verified), intended for sideloading; not a Play Store release.
- **Supported sync:** UDP discovery + manual add-by-IP, TLS mutual
  authentication with persistent RSA-2048 certificate (`CN=deviceId`),
  pairing verification code/accept/reject/timeout/unpair, certificate pinning
  and automatic pinned reconnect, Ping, Battery (both ways), Clipboard (both
  ways with `clipboard`/`clipboard.connect`), Notifications (Android listener
  forwards posts/cancels; Mac notifications display on Android with Reply/action
  buttons where supported), Find My Phone ring/stop, Telephony/Call sync
  (caller number/contact name, incoming/missed/answered/ended alerts, Mute Ringer),
  Lock Device (Device Admin), System Volume, Contacts vCard sync, SMS threads/send,
  MPRIS media control, Run Commands (Ring/Vibrate built-ins), Remote Input touchpad,
  Share text/URLs and file payload transfers (TLS payload side channel), SMS
  attachments, Presenter pointer pad, Drawing tablet/digitizer pad, onboarding/
  permission fixes and plugin diagnostics, plus a low-importance foreground
  service for background connectivity, and real SFTP server (Apache MINA SSHD,
  random credentials, rooted Downloads, 30-minute timeout, app-private host key);
  MPRIS sends album art as a payload (Mac renders it in Remote Media) and reports
  shuffle/loop where media apps expose them; Android has an in-app GitHub update
  checker and optional All-files access for full shared-storage SFTP. Remaining:
  shuffle/loop depend on media-app custom actions.
- **Permissions:** Internet/network/Wi-Fi state, notifications, vibrate,
  Notification access (enabled in Android settings from the app button), and for
  call sync the runtime **Phone** + **Call log** permissions requested from the
  **Enable call sync** button plus Modify audio settings for ringer mute.
  Identity private key/certificate stay in app-private storage with Android
  backup disabled.
- **Android limits:** shuffle/loop control depends on media-app custom actions/
  extras; SFTP defaults to app-scoped Downloads unless All-files access is granted.
  Android 10+ restricts background clipboard reads (sync works while Sethu is
  focused; use **Send clipboard** to force a send). Reply/action delivery to a
  third-party Android notification depends on that app exposing `RemoteInput`/
  actions; OEM battery optimization may need an exemption for always-on sync.

### Install the Android APK

1. Verify checksums: download `SHA256SUMS.txt` and run
   `shasum -a 256 -c SHA256SUMS.txt` (macOS/Linux) or compare the APK SHA-256.
2. On Android, allow installs from the app you use to open the file (Settings →
   Apps → Special app access → Install unknown apps), then open
   `Sethu-1.0.0-android.apk` and install.
3. Open **Sethu**, allow notifications, and tap **Enable notification access**
   to grant Notification access for notification sync. For incoming/missed call
   alerts, tap **Enable call sync** and allow the Phone and Call log permissions.
4. Keep Sethu open on the Mac and join the same Wi-Fi. The Mac appears under
   **Devices**; if discovery is blocked, add the Mac's Wi-Fi IP under
   **Connect by IP** (default port 1716).
5. Tap **Connect**, then **Pair**, confirm the same 8-character code on the Mac
   and accept there. After pairing, use Ping, Send clipboard, Send test
   notification, or Ring Mac from the device card.

### Android verification

- Android JVM unit tests: 47/47 pass (`./scripts/build-android.sh`), covering
  pairing verification-code vectors/ordering, identity sanitization/validation,
  packet codec round-trip/type rejection, identity and pair packet fields, and 5
  `CallStateTracker` transition tests (ringing/missed/answered/hangup/call waiting).
- Live integration: `./scripts/android-live-test.sh` — **25 passed / 0 failed**
  on a fresh install of the call-sync `dist/Sethu-1.0.0-android.apk` against
  official KDE Connect 26.08.2 desktop daemon (discovery, outbound TLS connect,
  pairing code match with official `verificationKey`, pairing + pin, pinned
  reconnect after app restart, battery both ways, ping both ways, test
  notification + listener forwarding, Find My Phone ring/stop, remote unpair).
- Call-sync emulator + TLS test-peer verification: incoming call `ringing`;
  peer `telephony.request_mute` muted `STREAM_RING`; missed call emitted
  `ringing` cancel + `missedCall` with `phoneNumber:"5552222"`; answered call
  emitted `ringing` cancel + `talking` with ring volume restored; hangup emitted
  `talking` cancel.
- Additional peer checks: incoming TCP/TLS from Swift KDC transport and a test
  KDE Connect peer (Android TLS client role), incoming pairing code comparison
  and accept, clipboard both ways, Mac→Android notification display/cancel,
  Find My Phone ring/stop, and local unpair.

## Installation

1. Download `Sethu-1.0.0.dmg` (signed/notarized build when available)
   or `Sethu-1.0.0-unsigned.dmg` (unsigned local build).
   Verify the download with `SHA256SUMS.txt`:
   ```bash
   shasum -a 256 -c SHA256SUMS.txt
   ```
2. Open the DMG and drag **Sethu** to **Applications**.
3. Launch the app.

**Unsigned build:** this artifact is ad-hoc signed for local testing and **not
Developer ID signed or notarized**. On another Mac, right-click the app → **Open**
→ **Open**, or run:
```bash
xattr -dr com.apple.quarantine "/Applications/Sethu.app"
```

## First run

- For Android, install `Sethu-1.0.0-android.apk` from the same release (see the
  Android section above) and pair it with the Mac app using the 8-character code.
- Review the Onboarding view for **Local Network** (UDP 1716 / mDNS / TCP
  1716–1764), **Notifications**, and **Accessibility** status and buttons.
- Grant permissions in System Settings → Privacy & Security as needed:
  Local Network for discovery, Notifications for alerts/mirrored notifications,
  Accessibility for remote pointer/keyboard/presenter/digitizer/media keys/lock,
  Apple Events for Music/Spotify control, Downloads access for incoming files
  (or choose another incoming folder in Settings).
- Put your peer on the same Wi-Fi, open KDE Connect, select the device (or add
  it by IP in the sidebar), compare the 8-character verification code, and pair.

## Known issues

- **HIGH — discovery from official 26.08.2 desktop daemon:** Swift's UDP
  broadcast identity omits `deviceName`; official peers reject it as invalid and
  will not initiate a connection. Swift can still discover the official peer from
  its own broadcast and initiate connection/pairing. Tracked in Flowlist Bugs;
  fix is required before public release.
- **MEDIUM — initial battery state after first pairing:** the peer may not see
  this Mac's battery until the battery state changes or is refreshed.
- **LOW — run-command output capability:** Swift may send
  `kdeconnect.runcommand.output` to a peer that did not advertise it; the
  official desktop daemon logs a warning and discards it, but the command still
  executes.
- **MEDIUM — TCP listener coexistence:** if the official desktop daemon already
  listens on IPv6 `*:1716`, Swift's TCP listener can occasionally bind IPv4
  `*:1716` too and hijack its own outgoing connection instead of using 1717;
  logged as `FBBB1FV6`.
- **Headless/live test limits:** official-daemon clipboard and share-text
  host-pasteboard assertions could not be observed headlessly; Android-only
  plugins (telephony, SMS, contacts, SFTP) were covered by unit tests, not a
  live Android peer. See `docs/test-matrix.md`.

## Verification

- Unit tests: 121/121 passing (`CODE_SIGNING_ALLOWED=NO ./scripts/test.sh`).
- Release DMG verified with checksums; fresh-install smoke test performed from the
  built DMG on macOS 27.3 (see Task 21 Flowlist notes).
- Live integration against official KDE Connect 26.08.2 desktop daemon:
  fresh pairing 4/4 passed; pinned reconnect + plugin matrix 27 passed / 0 failed
  / 2 skipped (`scripts/live-integration.sh`).
