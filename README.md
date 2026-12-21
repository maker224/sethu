# KDE Connect Swift

A native KDE Connect-compatible app for macOS, written in Swift (SwiftUI + AppKit).
It interoperates with official KDE Connect clients (Android, desktop/Linux/Windows,
iOS) over the KDE Connect protocol v8: LAN discovery, TLS-encrypted links, pairing,
and plugins for notifications, file sharing, clipboard, remote input, media control,
commands, SMS/contacts, SFTP and more.

> Status: project scaffold (Task 2 of the Flowlist plan). Features are implemented
> one task at a time; see `docs/kdeconnect-research.md` for the full feature catalogue
> and architecture, and `AGENTS.md` for the working rules.

## Requirements

- macOS 14 or newer
- Xcode 16+ (developed with Xcode 27 / Swift 6)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

## Build, run and test

```bash
# Generate the Xcode project from project.yml
xcodegen generate

# Build (Debug)
./scripts/build.sh

# Run unit tests
./scripts/test.sh

# Open in Xcode
open KDEConnectSwift.xcodeproj
```

The app target is `KDEConnectSwift`, bundle identifier `com.kdeconnect.swift`,
display name **KDE Connect Swift**. It is intentionally non-sandboxed so later tasks
can use Accessibility (remote input via CGEvent), Apple Events (media control) and
local-network listeners/broadcasts.

## Project layout

- `project.yml` — XcodeGen project definition (app + unit test targets)
- `Sources/App/` — SwiftUI app entry point, placeholder UI, logging, app constants
- `Resources/Info.plist`, `Resources/KDEConnectSwift.entitlements` — bundle metadata,
  local network usage description and `_kdeconnect._udp` Bonjour service
- `Resources/Assets.xcassets/` — placeholder app icon and accent color
- `Tests/KDEConnectSwiftTests/` — unit tests
- `scripts/` — build/test helpers
- `.github/workflows/ci.yml` — CI build + test on macOS runners
- `docs/kdeconnect-research.md` — KDE Connect protocol, plugins, macOS feasibility,
  Swift architecture and task plan
- `AGENTS.md` — workflow rules (one Flowlist task at a time, approval gate, notes)

## Permissions used later

- **Local Network** — discovery (UDP 1716, mDNS `_kdeconnect._udp`) and device links.
- **Accessibility** — remote input plugins (phone as touchpad/keyboard, presenter).
- **Notifications** — mirroring phone notifications on the Mac.
