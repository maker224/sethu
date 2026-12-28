# Sethu for Windows (preview)

Native Windows companion implemented in C# / .NET 8 with Avalonia UI. It uses the
same Sethu-owned protocol v8 and eight-service catalog as the macOS and Android
apps. This folder is intentionally isolated from the SwiftUI/Xcode macOS app
and the Android Gradle project.

## Current milestone — UI Parity Preview (Task 3)

Implemented through Windows Tasks 1–3:

- Avalonia shell with themed sidebar, Bridge, Drop & Vault, Adaptive Studio
  Remote, Grouped Focus Feed, Settings, Permissions and Help surfaces.
- 6 developer themes (Catppuccin, Nord, Gruvbox, Everforest, Tokyo Night, Rose Pine) + 9 accent colors (White default) persisted in local preferences; legacy theme names migrate automatically
  verified via UI screenshot.
- Live `SethuNode` integration: UDP/mDNS/manual discovery, TCP listener,
  pinned mutual TLS 1.2, pairing code/accept/reject/unpair, reconnect, Ping,
  text/link sharing to a paired peer, and remote notifications in Focus Feed.
- Protocol primitives and transport: packet codec, identities, broadcast /
  targeted identities, pair packets, pairing verification code, manual
  endpoints, RSA-2048 certificates, pin store, `PairingSession`, `SethuNode`,
  mDNS `_sethu._udp.local` codec/advertiser/browser.
- 33 xUnit tests.

Not yet implemented (tracked in Flowlist `Sethu / Windows` Tasks 4–6):
Windows-native service integrations (tray/toasts/notification listener/SFTP/
SendInput/SMTC/CoreAudio/Step Away), live Android verification, final
installer/auto-update and code signing.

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
