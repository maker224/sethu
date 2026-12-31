# Sethu 1.2.5 — Compact Native-Safe macOS Sidebar Flow

**Release date:** 2026-12-31
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion; Windows 10/11 x64 for the Windows app
**Version:** macOS 1.2.5 (build 35) · Android 1.2.5 (versionCode 35) · Windows 1.2.5 (build 35)

This release tightens the macOS left sidebar vertical rhythm and removes the bottom gap/clipped manual-endpoint area.

## What changed

### Remove double top padding in sidebar

- Removed the manual 52 pt `Color.clear` top spacer above the sidebar `Devices` section.
- The sidebar now relies on macOS `NavigationSplitView`'s native titlebar safe area for exact clearance below the traffic lights and sidebar toggle button.
- No scrollable sidebar container uses `.ignoresSafeArea`; only static window/theme backgrounds do.

### Natural scrollable flow; no bottom gap or clipped Manual endpoints

- Moved `Add device by IP`, `Manual endpoints`, status feedback and discovery errors out of the fixed bottom footer and into the sidebar's native `List` flow after `Shortcuts`.
- Removed the `Divider` + fixed footer block, eliminating the large void above the footer and the clipping of `Manual endpoints` under a fixed bottom inset.
- `SidebarAddDeviceSection` is a compact row (`5 pt` internal spacing) inside the scrollable sidebar list; all manual endpoints are fully visible and scroll naturally with the rest of the sidebar.
- Status/discovery messages are rendered conditionally in-flow (no reserved blank slot), tightening spacing further while keeping lock quick-action updates isolated from the sidebar list parent via a separate observed subview.
- Detail titlebar clearance remains unchanged, and the sidebar isolation/selection-preservation architecture from 1.2.4 is retained.

## Verification

- macOS: **267/267** XCTest pass.
- Android: **110/110** JVM tests pass (no Android source changes in this release); release build re-verified.
- Debug UI screenshot after removing the spacer confirmed `Devices`, `Library`, `Shortcuts` and `Add device by IP` flow below the traffic lights with native clearance and no overlap.
- Release workflow run / assets updated below after publish.

## Downloadables

- `Sethu-1.2.5-unsigned.dmg` — macOS app, ad-hoc signed. 3,934,583 bytes. SHA-256 `cd32a33ff3875a31bef24055a3ab6420bddc61ad1e0cbe7b96fbbc6056062c1b`
- `Sethu-1.2.5-android.apk` — Android companion, release-signed. 1,086,507 bytes. SHA-256 `8f3bf0767ec636818de832011134993307e46ab7877555293d0df44e48860980`
- `Sethu-1.2.5-win-x64-preview.exe` — Windows preview app. 45,325,661 bytes. SHA-256 `225a42005aef7686bb6fc2cc379fa59303c0486871468dde5bb33c7e284577ce`
- `Sethu-Setup-1.2.5-win-x64.exe` — Windows Inno Setup installer. 40,546,465 bytes. SHA-256 `6a92bab9857d3420c6c097f9ba58b21ca02e80d4f80e09bdf8724df8e9a61c15`
- `SHA256SUMS.txt` — combined checksums for all four files; `SHA256SUMS-windows-preview.txt` for Windows files.

Published by release workflow run `52912331001` (macOS, Android, Windows and publish jobs all succeeded).

Source fingerprint: `d699c679b5a4ab2936ac`.

Verification marker: `d699c679b5a4ab2936ac`

<!-- sethu-release: {"android":{"build":35,"fingerprint":"d699c679b5a4ab2936ac","version":"1.2.5"},"macos":{"build":35,"fingerprint":"d699c679b5a4ab2936ac","version":"1.2.5"}} -->
