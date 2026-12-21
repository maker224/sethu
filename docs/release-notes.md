# KDE Connect Swift 1.0.0 — Release Notes

> **Post-release hardening in progress (unreleased):** eight bugs from Tasks 20/21
> and break-testing rounds were fixed and verified (UDP broadcast deviceName,
> post-pairing resend, run command output capability, TCP listener coexistence,
> JSON large-integer trap, pairing timestamp overflow, SMS attachment payload
> OOM, SystemCommandExecutor hang). Final live verification then found one new
> HIGH issue in Flowlist Bugs: concurrent `TLSChannel` SSLRead/SSLWrite can
> intermittently abort during reconnect/plugin traffic (`4T21WAJ2`); fix pending
> approval. The local `dist/` DMG predates these fixes and must be rebuilt before
> release. See `CHANGELOG.md` [Unreleased] and `docs/test-matrix.md`.

**Release date:** 2026-12-21
**Requires:** macOS 14 or newer (Apple silicon or Intel)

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
- Persistence for trust, plugin settings, commands, contacts, incoming folder,
  appearance, device identity and launch at login.

## Installation

1. Download `KDEConnectSwift-1.0.0.dmg` (signed/notarized build when available)
   or `KDEConnectSwift-1.0.0-unsigned.dmg` (unsigned local build).
   Verify the download with `SHA256SUMS.txt`:
   ```bash
   shasum -a 256 -c SHA256SUMS.txt
   ```
2. Open the DMG and drag **KDE Connect Swift** to **Applications**.
3. Launch the app.

**Unsigned build:** this artifact is ad-hoc signed for local testing and **not
Developer ID signed or notarized**. On another Mac, right-click the app → **Open**
→ **Open**, or run:
```bash
xattr -dr com.apple.quarantine "/Applications/KDE Connect Swift.app"
```

## First run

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
