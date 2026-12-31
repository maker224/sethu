# Sethu Diagnostics, Crash Recovery & Support Bundle

Sethu has **zero telemetry and zero cloud diagnostics**. Logs, crash markers, protocol
snapshots and exported bundles stay on the device until the user explicitly shares a ZIP
through the native share sheet / Finder / Explorer.

## 1. Local redacted rotating logs

| Platform | Location | Files |
|---|---|---|
| macOS | `~/Library/Application Support/Sethu/Diagnostics/logs/` | `sethu-diagnostics.log` + `sethu-diagnostics.1.log` |
| Windows | `%APPDATA%\Sethu-Windows\Diagnostics\logs\` | `sethu-diagnostics.log` + `sethu-diagnostics.1.log` |
| Android | app-private `files/diagnostics/logs/` | `sethu-diagnostics.log` + `sethu-diagnostics.1.log` |

- JSON-lines records: `ts`, `level`, `category`, `event`, `message`, `fields`.
- At most **two files × 2.5 MB = 5 MB** total. Each file is created/rotated at **0600**
  inside a **0700** directory on POSIX platforms; Android uses app-private internal
  storage and Windows inherits the per-user `%APPDATA%` profile ACL.
- Rotating is synchronous under a lock and best-effort: diagnostics logging never throws
  into app logic.

Events captured centrally:

- **macOS (`AppModel`):** startup/stop, startup failures, TLS handshake/connected/
  disconnected, `capabilities.negotiated`, pairing requested/completed/rejected/timeout/
  unpaired, transfer state transitions, clipboard/OTP metadata, browser handoff, Private
  Vault sync metadata, plugin/transport errors and uncaught exceptions.
- **Windows (`MainWindow`):** startup/transport listening/failures, link handshake/
  connected/disconnected, `capabilities.negotiated` from the service announcement,
  pairing, clipboard/OTP metadata, browser handoff, file transfer state transitions,
  export results and uncaught exceptions.
- **Android (`SethuCore` / `SethuApp`):** transport startup/failures, connection
  handshake/connected/disconnected, negotiated `sethu.*` capabilities, pairing callbacks,
  incoming/outgoing transfer states, clipboard/OTP metadata, browser handoff and
  uncaught exceptions.

### Strict redaction filter

Redaction runs **before serialization/disk write** (`DiagnosticsRedactor` on each platform):

| Sensitive input | Stored as |
|---|---|
| OTP / verification / pairing codes | `<redacted-otp>` |
| clipboard / pasteboard text | `<redacted-clipboard>` |
| SMS bodies | `<redacted-sms>` |
| notification bodies | `<redacted-notification>` |
| generic text/body/content fields | `<redacted-content>` |
| tokens, passwords, secrets, pair/room keys | `<redacted-token>` |
| relay endpoints / relay URLs | `<redacted-relay>` |
| Private Vault filenames/paths | `<redacted-vault>` (other paths: `<redacted-path>`) |
| raw IPv4/IPv6 addresses | stable per-session aliases `<lan-peer-1>`, `<lan-peer-2>`, … |
| device/peer names | `<redacted-peer>` |

The filter applies both by field key (structured logs) and by value patterns (free-form
messages), including quoted JSON-style fields and labeled key/value text. Instrumentation
never passes clipboard text, OTP values, SMS/notification bodies, Private Vault filenames
or peer names into the diagnostics logger in the first place — the filter is a second,
strict line of defence.

## 2. Export Diagnostics bundle

**Settings → Help & About → Export Diagnostics** is available on all three platforms.

The single local archive is named `sethu-diagnostics-<YYYYMMDD-HHMMSS>.zip` (UTC) and contains:

```
logs/sethu-diagnostics.log       Current redacted log (JSON lines)
logs/sethu-diagnostics.1.log     Previous rotated log (when present)
system-summary.json              appVersion, build, platform, OS version, architecture,
                                 safeMode, redaction: "strict", active sethu.* capabilities,
                                 permission states, lastErrorCodes, protocolHealth
protocol-health.json             mdnsDiscovery, tlsPinning, activeTransport
                                 (LAN / Tailscale / Relay / None), connectedPeers,
                                 negotiatedCapabilities, boundPort, listening
last-crash.json                  Redacted uncaught-exception marker (when present)
README.txt                       Local-only explanation + attachment guidance
```

- **macOS:** writes to `Diagnostics/exports/`, then `NSWorkspace.activateFileViewerSelecting`
  reveals the ZIP in Finder.
- **Windows:** writes to `Diagnostics\exports\`, then Explorer opens with the ZIP selected
  (`explorer.exe /select,<path>`); non-Windows hosts open the containing folder.
- **Android:** writes to app-private `files/diagnostics/exports/`, then opens the system
  share chooser with a `content://` URI (`EXTRA_STREAM`, `FLAG_GRANT_READ_URI_PERMISSION`)
  served read-only through `SethuFileProvider`.

Nothing is uploaded or sent automatically. The README inside the ZIP links users to the
GitHub issue templates so they can attach the bundle only if they choose.

### Protocol health fields

| Field | Values |
|---|---|
| `mdnsDiscovery` | macOS: `active` / `unavailable` / `inactive` / `starting`; Windows: `active` / `unavailable`; Android uses UDP broadcast (`not_used_udp_broadcast`) |
| `tlsPinning` | `pinned` (connected + paired cert pinned), `unpaired` (connected, not yet paired), `no_active_link` |
| `activeTransport` | `LAN`, `Tailscale` (`100.64.0.0/10` peer address), `Relay` (relay configured + connected) or `None` |
| `connectedPeers` | count only (no names or addresses) |
| `negotiatedCapabilities` | active `sethu.*` capability identifiers only |

## 3. Crash recovery & Safe Mode

Each platform keeps a lightweight **startup-in-progress** marker, written before normal
startup work and removed only after startup completes:

- macOS: `Diagnostics/startup-in-progress.json` + `startup-safety.json`; stale markers are
  counted as crashes on the next launch. `NSSetUncaughtExceptionHandler` records uncaught
  exceptions to the redacted log and `last-crash.json`.
- Windows: same files under `%APPDATA%\Sethu-Windows\Diagnostics\`; `AppDomain.UnhandledException`
  and `TaskScheduler.UnobservedTaskException` are hooked by `DiagnosticsRuntime`.
- Android: same files under app-private `files/diagnostics/`; `SethuApp` composes the
  diagnostics handler with the existing `sethu_diag` crash record before delegating to the
  previous handler.

### Trigger

If a launch finds a previous startup marker and the crashed attempts started **within 30
seconds of each other twice**, the app enters **Safe Mode** and stays there until the user
resets it. Normal healthy startup clears the crash streak/marker but leaves Safe Mode
active. Crashes spaced more than 30 seconds apart do not trigger Safe Mode.

### What Safe Mode pauses

Optional Phase 1–3 features are paused while core **Pairing, Bridge, Clipboard/Focus
essentials and Diagnostics** remain available:

- macOS: optional plugins (`browser-handoff`, `dev-tunnel`, `document-scanner`,
  `auth-approval`, `private-vault`, `phase3-continuity`) are not registered; Continuity
  Camera, Universal Cursor, Proximity Auto-Wake, Wireless Audio Bridge, Guest Drop,
  Localhost Tunnel and screenshot handoff are guarded/stopped.
- Windows: Continuity Camera, Universal Cursor, Proximity Auto-Wake, Wireless Audio
  Bridge, Document Scanner, Browser Handoff, Guest Drop and Localhost Tunnel are blocked.
- Android: advertised optional `sethu.*` capabilities are filtered from identity packets;
  Scanner, Camera, Biometric Approval, Guest Drop, Proximity, Audio Bridge, Browser
  Handoff and Tunnel handlers are guarded.

### One-click reset

A persistent amber **Safe Mode** banner appears above the app content (and Safe Mode is
reported in `system-summary.json`). **Reset Optional Modules**:

1. Clears Safe Mode and crash history and removes the stale marker.
2. Resets optional module preferences / stops any optional sessions.
3. Restores normal optional-module availability (macOS re-registers paused plugins,
   Android re-enables capabilities and broadcasts identity, Windows re-enables Studio
   controls and menu actions) — no reinstall or account required.

## 4. Verification

Run the platform suites:

```bash
# macOS (XCTest)
CODE_SIGNING_ALLOWED=NO ./scripts/test.sh

# Windows Core (xUnit)
~/.dotnet/dotnet test Windows/tests/Sethu.Windows.Core.Tests/Sethu.Windows.Core.Tests.csproj -c Release

# Android (JVM debug + release unit tests + lint)
./Android/gradlew -p Android :app:testDebugUnitTest :app:testReleaseUnitTest :app:lintDebug
```

Diagnostics test coverage added:

- **macOS `DiagnosticsTests` (7 tests):** redaction filter; exported bundle contents +
  redaction + summary JSON; 5 MB two-file rotation and 0600/0700 permissions; Safe Mode
  trigger after two startup crashes within 30 s + reset; crashes outside 30 s do not
  trigger; Safe Mode policy; LAN/Tailscale/Relay classifier.
- **Windows `DiagnosticsTests` (7 tests):** the same coverage including ZIP contents,
  redaction before disk, rotating two-file buffer, Safe Mode trigger/reset window, policy
  and transport classifier.
- **Android `DiagnosticsTests` (7 tests):** redaction; rotation/permissions and pre-disk
  redaction; ZIP bundle contents/summary/protocol-health with no secrets; Safe Mode
  trigger/reset/window; Safe Mode capability filtering (core retained, optional removed);
  transport classifier.

## 5. GitHub issue templates

`.github/ISSUE_TEMPLATE/bug_report.yml` collects affected OS checkboxes, Sethu version,
build channel, transport mode checkboxes, Safe Mode state, and explicit confirmation
about attaching `sethu-diagnostics-<timestamp>.zip`. `feature_request.yml` captures the
use case, proposed solution, platform(s) and a required zero-cloud/privacy check.
`config.yml` links to the hosted docs, privacy policy and troubleshooting guide.
