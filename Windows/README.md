# Sethu for Windows

Native Windows companion implemented in C# / .NET 8 with Avalonia UI. It uses the
same Sethu-owned protocol v8 and eight-service catalog as the macOS and Android
apps. This folder is intentionally isolated from the SwiftUI/Xcode macOS app
and the Android Gradle project.

## Current milestone — Windows 1.2.1 In-App Self-Updates

- Windows 11 Fluent / WinUI 3-inspired shell with Mica/Acrylic tinted backdrop,
  frosted layered cards, specular 1px borders, cyan-blue accents, Inter typography
  and tabular numerals. Window is resizable down to 960×640.
- Sidebar with brand header, This PC card (hostname/LAN/battery/signal), icon
  navigation with active pill + indicator + badge, paired-device rows and pinned
  Add Device by IP.
- Spatial Bridge hero with device silhouettes, animated signal beam, live
  telemetry pill, four unified actions (Send File, Step Away, Ring Phone,
  Disconnect), sync caption and contextual pairing controls.
- Context Rules 2×2 opt-in cards with Fluent toggle switches.
- Horizontally scrollable compact Sethu Services strip with color-coded statuses.
- Restyled Drop & Vault, Studio Remote, Focus Feed, Settings (with diagnostics),
  Permissions and Help surfaces sharing the same design system.
- Windows 1.2.1 adds the full in-app updater: Update Now downloads internally to `%TEMP%\SethuUpdate`, verifies SHA-256 + size, runs a hidden silent Inno Setup replace after exit, deletes the temp installer and old Sethu download artifacts, and relaunches the installed app. No browser or Downloads file.
- Windows-only release workflow (`vv*` tags) and updater tag parsing;
  macOS/Android releases remain untouched.
- Live `SethuNode` integration: UDP/manual discovery, TCP listener, pinned mutual
  TLS 1.2, pairing code/accept/reject/unpair, reconnect, Ping, text/link sharing,
  contacts/SMS sync, clipboard/OTP flow, notifications and Windows native service
  integrations.
- 40 xUnit tests (Windows Core).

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

- `dist/Sethu-1.2.1-win-x64-preview.exe` — self-contained single-file
  win-x64 executable (Windows 10/11 x64), built with
  `./Windows/scripts/build-windows.sh 1.2.1`.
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
