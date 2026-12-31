# Sethu

Sethu is a native macOS + Android continuity suite written in Swift (SwiftUI +
AppKit) and Java. Both apps speak Sethu's own encrypted LAN protocol v8:
`"sethu.*"` packets over pinned TLS with UDP/mDNS discovery, verification-code
pairing, and no external protocol namespace.

**Version:** 1.3.0 (build 37; Android versionCode 37). See
[`CHANGELOG.md`](CHANGELOG.md) and [`docs/release-notes.md`](docs/release-notes.md).

## Sethu Services

Every capability is negotiated as one of eight Sethu-owned services:

| Service | Surface | What it powers |
|---|---|---|
| **Sethu Link** | Bridge | Discovery, pairing trust, encrypted link, presence/ping, service directory |
| **Sethu Vitals** | Bridge | Battery, cellular signal, connectivity health, keep-awake |
| **Sethu Clipboard** | Bridge | Live clipboard sync, Pasteboard Timeline, OTP autofill and 60s auto-clear |
| **Sethu Vault** | Drop | Resumable drops, text/link sharing, Drop Shelf, previews, SFTP and Drop Folder sync |
| **Sethu Feed** | Feed | App-grouped notifications, inline media previews, quick replies, SMS |
| **Sethu People** | Feed | Contacts, caller ID, call activity and call audio etiquette |
| **Sethu Studio** | Remote | Adaptive Studio Remote: media, volume, trackpad/keyboard, presenter, drawing canvas, Action Deck |
| **Sethu Sentinel** | Safety | Find Phone, remote lock, Step Away, DND mirroring, call auto-mute and Context Rules |

All packet identifiers are service-scoped under `sethu.<service>.<action>`
(for example `sethu.link.ping`, `sethu.vitals.battery`,
`sethu.vault.share.request`, `sethu.feed.notification`,
`sethu.people.telephony`, `sethu.studio.mpris`,
`sethu.sentinel.lock.request`, `sethu.service.state`). Richer continuity
extensions (`sethu.pasteboard.history`, `sethu.otp`,
`sethu.context.activeApp`, `sethu.vault.sync`, `sethu.automation.event`,
`sethu.bridge.metrics`, `sethu.notification.media`, `sethu.runcommand.cancel`)
are negotiated on top of the Sethu core service channels.

## Highlights

- **Sethu Handoff (macOS + Android):** private, local-first unified inbox
  across paired devices over LAN or Tailscale (100.x) — drag files/folders/
  images/links or paste text with Cmd+V in the menu-bar Handoff Shelf, share
  from any Android app to the **Send to Sethu Handoff** target, queue offline
  in FIFO order until acknowledged, and run on-device Vision OCR on macOS
  screenshots/images with one-tap **Copy Text (OCR)** and **Send to Flowlist**.
- **Developer themes (macOS + Android):** eight palettes — **Catppuccin**
  (Mocha), **Nord**, **Gruvbox**, **Everforest**, **Tokyo Night**, **Rose
  Pine**, **Liquid Glass** ("Frosted prism & deep translucency") and the
  cross-platform **Light** ("Clean daylight clarity") theme — with true layered translucency, frosted blur, directional
  1px specular glass rims, a prism-gradient picker card with luminous cyan
  selected state, cyan `#38BDF8` accent + indigo `#6366F1` highlight, and
  automatic legacy theme migration. The other six themes keep 9 selectable
  accent colors (White default). Windows preview retains the six themes with
  9 accents, live re-theme, and swatch/button pickers.
- **Cross-network sync (macOS + Android):** paired devices can sync over different Wi-Fi networks, ISPs, or cellular through an optional self-hosted **Sethu Relay** — **Settings → Remote Sync** on both devices (`host:port`, default port 9443). Run `python3 scripts/sethu-relay.py --host 0.0.0.0 --port 9443` on a public host; the relay only splices TCP bytes while Sethu's mutual TLS and certificate pinning stay end-to-end between your devices. Pair once on the same Wi-Fi/Tailscale, then switch networks and sync automatically.
- **macOS:** native `NSStatusItem` popover with live status icon and
  drag-and-drop targeting, spatial Bridge header, Context Rules, Live Drop &
  Vault, Adaptive Studio Remote controls, Grouped Focus Feed with inline media
  previews and threaded replies, Sethu Services center, global search/settings.
- **Android:** frosted 4-surface navigation (`Bridge`, `Drop`, `Remote`,
  `Feed`) plus Settings, Spatial Bridge canvas, Context Rules, Drop & Vault,
  Adaptive Studio Remote, Grouped Focus Feed, Sethu Services grid, Quick
  Settings tile, theme-aware home screen widget, foreground service.
- **Privacy/security:** mutually authenticated TLS 1.2 with certificate
  pinning, explicit opt-in for system-level automation, least-privilege
  permissions, bounded caches with LRU eviction and purge on forget/clear.
- **Discovery:** UDP broadcast on 1716 and mDNS `_sethu._udp`, manual add-by-IP,
  TCP listener 1716–1764, automatic reconnect with backoff and sleep/wake
  handling.

## Build & Test

Requirements: macOS 14+, Xcode 16+, XcodeGen, JDK 17+, Android SDK 35/build-tools 35.

```sh
# macOS debug build
./scripts/build.sh

# macOS unit tests
./scripts/test.sh

# Release DMG + SHA256SUMS.txt in dist/
./scripts/package-release.sh 1.1.18

# Regenerate app icon set
python3 scripts/make-app-icon.py

# Bump marketing version + build number / versionCode together
./scripts/bump-version.sh 1.1.18

# Android unit tests + signed release APK + checksum
./scripts/build-android.sh 1.1.18
```

Direct Android test/build:

```sh
cd Android
JAVA_HOME=/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home \
  ./gradlew --no-daemon :app:testReleaseUnitTest :app:assembleRelease
```

macOS tests run through `xcodegen generate && ./scripts/test.sh`. Android unit
tests run on the JVM with `org.json` and JUnit.

## Project Layout

- `Sources/App/` — SwiftUI/AppKit app entry, `AppDelegate` + status bar
  controller, views, Sethu Services center, Focus Feed, Drop Shelf, menu bar
  popover, settings.
- `Sources/KDCProtocol/`, `KDCCrypto/`, `KDCDiscovery/`, `KDCTransport/`,
  `KDCPairing/`, `KDCDeviceManager/`, `KDCPlugins/`, `KDCAppSupport/` — Sethu
  protocol, crypto, discovery, TLS, pairing, device manager, service plugins,
  persistence.
- `Tests/SethuTests/` — macOS unit tests.
- `Android/` — Sethu Android app (native Java, Gradle wrapper, JVM tests).
- `Resources/` — `Info.plist`, entitlements, asset catalog.
- `docs/sethu-continuity-architecture.md` — architecture and service catalog.
- `docs/sethu-protocol.md` — Sethu protocol packet reference.
- `docs/test-matrix.md`, `docs/release-notes.md` — historical test/release logs.
- `scripts/` — build, test, packaging and release helpers.

## Security Notes

- Pairing uses a timestamped verification code derived from both certificates;
  paired certificates are pinned for future connections.
- System-level Context Rules (DND mirroring, call auto-mute, Step Away lock,
  LAN-drop auto-lock) are opt-in and off by default; triggers are logged in
  local activity diagnostics.
- Notification thumbnails are transferred only over the encrypted payload
  side-channel when both peers advertise `sethu.notification.media`; caches
  have hard count/byte limits and are cleared when forgetting a device or
  clearing the feed.
