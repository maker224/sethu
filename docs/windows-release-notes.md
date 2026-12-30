# Sethu 1.2.0 for Windows — Windows 11 Fluent UI Overhaul

**Release date:** 2026-12-30
**Platform:** Windows 10/11 x64 (Windows 11 Mica/Acrylic styling)
**Version:** Windows 1.2.0 (build 30)
**Scope:** Windows desktop UI only — macOS and Android builds are unchanged at 1.1.28.

This is a Windows-only flagship UI refresh. It replaces the dense, flat Avalonia port with a Windows 11 Fluent / WinUI 3-inspired continuity shell aligned with Sethu's macOS and Android design language.

## Fluent design system

- **Mica / Acrylic depth:** the window requests `Mica, AcrylicBlur, Blur` translucency with a dark navy tint (`#0F141E` → `#161D2B`) and soft cyan/indigo ambient glows. On Windows 11 Mica shows through the tinted composition surface; on hosts without Mica the same tinted backdrop renders as a clean fallback.
- **Layered frosted surfaces:** cards use 5% white fill (`#0DFFFFFF`), 1px specular borders (`#1AFFFFFF`), 14–20px radii and soft elevation shadows.
- **Typography & spacing:** 24px bold page titles, 13px muted subtitles, 14px card titles, 12px secondary copy, generous 16–20px card padding, 12–16px grid rhythm and tabular numerals (`FontFeatures="tnum"`) for latency, speed, battery and timers.
- **Top action bar:** `Refresh`, `+ Connect new` and an overflow `⋯` menu sit as uniform Fluent buttons at the top-right of the Spatial Bridge header. Overflow contains `Send ping`, `Unpair device` and `Help & About`.

## Sidebar refactor

- **Brand header:** gradient Sethu `S` mark, `Sethu` title and compact `Windows • v1.2.0` subtitle.
- **This PC card:** frosted card with `THIS PC`, hostname, live green `● Online • LAN <ip>` status, and battery/signal icons. Protocol/port details moved to **Settings → Diagnostics & Connection**.
- **Navigation:** icon + label rows for Spatial Bridge, Drop (Vault & Shelf), Studio Remote, Focus Feed, Settings, Permissions & Onboarding and Help, each with vector icons. The active row gets a translucent cyan pill, left accent indicator and `Active` badge.
- **Paired devices:** clean device icon rows with `Phone • Online` / `Laptop • Connected` status and battery percentage. Raw IPv6-mapped addresses and ports are no longer displayed.
- **Add device by IP:** compact inline input with a gradient `+` icon button pinned to the bottom of the sidebar.

## Spatial Bridge hero

- **The Bridge centerpiece:** a clean PC silhouette (This PC / hostname) linked by a luminous animated cyan-blue signal beam to paired device silhouettes (phone / laptop).
- **Live telemetry pill:** centered frosted pill beneath the beam showing connection state, `2 ms latency` and link speed (`480 Mbps` or the detected NIC speed).
- **Unified action bar:** evenly spaced row of four primary actions — **Send File** (cyan `#38BDF8` → blue `#2563EB` gradient primary button), **Step Away**, **Ring Phone** and **Disconnect** (frosted secondary buttons). A `Last sync … • Up to date` caption updates live underneath.
- **Contextual pairing:** Pair / Accept pairing / Reject appear only when needed; pairing code card uses the same frosted accent treatment.

## Context Rules (2×2)

- Four opt-in rule cards in a clean 2-column grid: **Focus / DND Mirroring**, **Auto-Mute on Call**, **Step Away Lock**, **LAN-Drop Auto-Lock**.
- Each card has a circular colored icon badge, bold title, concise one-line description and a native Windows 11 Fluent pill toggle switch with cyan-blue accent when enabled.

## Sethu Services strip

- Replaced the developer-style 8-box grid and paragraph copy with a horizontally scrollable strip of compact icon tiles: **Link & Presence**, **Device Vitals**, **Smart Clipboard**, **Secure Vault**, **Focus Feed**, **Remote Studio**.
- Each tile shows an icon badge, readable service name and color-coded status pill (`Active`, `Syncing`, `Ready`, `Mirrored`, `Connected`) that updates with the live link state.

## Other surfaces

Drop & Vault, Studio Remote, Focus Feed, Settings, Permissions & Onboarding and Help now share the same frosted card system, typography and icon-accent language; all existing controls and handlers remain wired. Settings exposes protocol/port diagnostics and latest activity.

## Verification

- **Window resize:** verified at **1240×840** and down to **960×640** (minimum window size now `960×640`) with no text clipping, overlapping controls or horizontal page overflow. Sidebar and content scroll cleanly at minimum height.
- **Wired actions:** `Pair`, `Send File`, `Step Away`, `Ring Phone`, `Disconnect`, `Send ping`, `Unpair device`, `Refresh`, `+ Connect new`, Context Rules toggles (`DndToggle`, `CallMuteToggle`, `StepAwayToggle`, `LanLockToggle`), and `Add device by IP` all remain connected to their existing handlers/backend. The Add-by-IP flow, contact/SMS resync request, battery sync, clipboard sync and OTP auto-clear paths are unchanged.
- **Tests:** Windows Core **40/40** xUnit tests pass (`dotnet test`), including Windows-only release tag parsing (`vv1.2.0`, `windows-v1.2.0`, `v1.2.0-windows`) for the Windows updater. Preview publish succeeds via `Windows/scripts/build-windows.sh 1.2.0`.
- **Release workflow:** tag `vv1.2.0` is handled by the dedicated Windows-only Release workflow, which runs tests, builds the preview exe + Inno Setup installer, runs the silent install/uninstall smoke test, and publishes only Windows assets.
- **Why tag `vv1.2.0`:** the shipped Windows 1.1.28 updater strips all leading `v` characters when reading release tags, while the macOS and Android parsers strip only one `v`. A tag like `windows-v1.2.0` was therefore invisible to the installed Windows 1.1.28 app, whereas `vv1.2.0` is recognized as `1.2.0` by Windows (1.1.28 and 1.2.0) and ignored as invalid by macOS/Android, so only Windows is offered the update.

## Downloadables

- `Sethu-1.2.0-win-x64-preview.exe` — self-contained Windows x64 preview app. 45,321,271 bytes. SHA-256 `7aaca37e6d2bfad190242d6bf83b3c0554602e120a8a8a9e8ab41f00fabf13b6`
- `Sethu-Setup-1.2.0-win-x64.exe` — Windows Inno Setup installer, built and smoke-tested by the Windows-only GitHub Actions workflow. 40,541,294 bytes. SHA-256 `2be187e6d76d2834e55ecb5ef01c41e570ce7dcf2e7884d1fdc3cc127f3c9594`
- `SHA256SUMS-windows.txt` — combined checksum for preview + installer.
- `SHA256SUMS-windows-preview.txt` — checksum for the preview executable.

## Install / update

Release: https://github.com/maker224/sethu/releases/tag/vv1.2.0

Run `Sethu-Setup-1.2.0-win-x64.exe` (recommended) or `Sethu-1.2.0-win-x64-preview.exe`. Existing Windows 1.1.28 installs can update in place: **Settings → Check for Updates** now sees **Sethu 1.2.0** and offers **Download installer .exe** (the release tag `vv1.2.0` is required because the shipped 1.1.28 updater strips all leading `v` characters, while macOS/Android strip one `v` and ignore the tag). macOS and Android stay on 1.1.28 and are not offered this Windows-only release.
