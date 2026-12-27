# Sethu for Windows (preview)

Native Windows companion implemented in C# / .NET 8 with Avalonia UI. It uses the
same Sethu-owned protocol v8 and eight-service catalog as the macOS and Android
apps. This folder is intentionally isolated from the SwiftUI/Xcode macOS app
and the Android Gradle project.

## Current milestone — Foundation Preview

Implemented in Windows Task 1:

- Avalonia shell with Sethu sidebar, Bridge, Drop, Remote, Feed, Settings,
  Permissions and Help surfaces.
- Protocol primitives in `Sethu.Windows.Core`:
  - `NetworkPacket` codec (newline JSON, unknown field preservation,
    `sethu.*` validation, payload metadata).
  - Device identity models, sanitization, broadcast/targeted identities and
    pair packets.
  - Pairing verification code (SPKI bytes larger-first + timestamp + SHA-256).
  - Manual endpoint parsing (`host`, `host:port`, `[ipv6]:port`).
  - Local identity persistence and UDP port status check.
- 29 xUnit tests for protocol primitives.

Not yet implemented (tracked in Flowlist `Sethu / Windows` Tasks 2–6):
transport/TLS/pairing, full UI parity, Windows service integrations, QA and
installer/auto-update.

## Build preview `.exe`

Requirements: .NET SDK 8.

```bash
# macOS/Linux shell or Windows Git Bash
./Windows/scripts/build-windows.sh
```

Artifacts:

- `dist/Sethu-1.1.18-win-x64-preview.exe` — self-contained single-file
  win-x64 executable (Windows 10/11 x64).
- `dist/SHA256SUMS-windows-preview.txt`.

The GitHub Actions `windows-latest` jobs run the same script. The executable is
clearly labelled **preview** until Windows Tasks 2–6 complete. Unsigned builds
may show a Windows SmartScreen prompt.

## Run locally (macOS/Linux for UI development)

```bash
dotnet run --project Windows/src/Sethu.Windows.App
```

Set `SETHU_UDP_PORT=18176` to test the preview beside a running native macOS
Sethu instance that already holds UDP 1716.
