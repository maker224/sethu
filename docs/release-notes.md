# Sethu 1.2.1 — True In-App Self-Updates With Automatic Old-Version Cleanup

**Release date:** 2026-12-30
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion; Windows 10/11 x64 for the Windows app
**Version:** macOS 1.2.1 (build 31) · Android 1.2.1 (versionCode 31) · Windows 1.2.1 (build 31)

This release makes updates happen **inside each app** on every platform and removes old downloaded/installed update artifacts automatically.

## What changed

### Windows 1.2.1 — full in-app updater (no browser, no installer left in Downloads)

- **Update Now downloads internally:** clicking Update Now fetches the GitHub installer from `Settings → Check for Updates` inside the app, not via the browser. Everything is staged in the app's private `%TEMP%\SethuUpdate` folder.
- **Verified:** the download must match the release asset's size and **SHA-256** digest from GitHub. Mismatches abort before running.
- **Silent in-place replace:** a hidden PowerShell helper waits for Sethu to exit, runs the Inno Setup installer with `/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /CLOSEAPPLICATIONS /RESTARTAPPLICATIONS` over the existing install directory (old files replaced in place), deletes the temporary installer, then relaunches the installed `Sethu.exe`.
- **Automatic cleanup:** stale `%TEMP%\SethuUpdate` files are removed at startup; after a successful update old Sethu installers (`Sethu-Setup-*-win-x64.exe`, `Sethu-*-win-x64-preview.exe`, `Sethu-*.dmg`, `Sethu-*-android.apk`) are removed from Downloads and Desktop. No extra file remains.
- **One-time migration note:** Windows builds 1.1.28 and 1.2.0 only knew how to open a browser for updates. Install **1.2.1** once manually; from 1.2.1 onward every update is fully in-app as above.

### macOS 1.2.1 — cleaner in-place updater

- The existing in-app updater already downloads the DMG into a private temporary folder, verifies SHA-256/version/build/fingerprint/codesign, swaps the app, removes the old `.app` and relaunches. This is unchanged and still in-app.
- **Startup cleanup:** `MacUpdateInstaller.cleanupStaleArtifacts()` removes leftover `.Sethu-update-*` staging apps, `.Sethu-backup-*` backups, and stale `sethu-update-*` temp folders; if an interrupted swap left only the backup, it restores it as `Sethu.app`.
- **Failure cleanup:** staged app is removed if the swap fails; backup is restored.
- **Old download cleanup:** after a successful swap, old Sethu downloadable artifacts in `~/Downloads` and `~/Desktop` (DMG/APK/Windows installers) are removed automatically.
- Status copy now says the update is downloaded internally and replaces the old version automatically.

### Android 1.2.1 — private update APK auto-removed after install

- In-app Update Now downloads the APK only into app-private cache (`cache/updates/Sethu-update.apk`); no file is saved to Downloads.
- Android's package installer replaces the old app version in place (standard Android in-place update).
- **Auto-cleanup:** `cleanupInstalledUpdateCache()` runs at startup/resume and deletes the cached APK, `.part` files and cache prefs as soon as the installed version reaches the cached version; stale partial downloads are removed too. UI copy now makes clear the old version is replaced automatically.
- Existing 1.1.28 installs already have the in-app downloader; they will update to 1.2.1 in place and then clean up the cached APK.

## Tests

- macOS: **248/248** XCTest tests pass, including new `InAppUpdaterCleanupTests` (stale staging/backup cleanup + backup restore).
- Android: **105/105** JVM tests pass, including new `UpdateCacheSupport` cache-cleanup test; `:app:lintRelease` 0 errors.
- Windows: **40/40** Core xUnit tests pass; Windows Release CI run `52713322286` built preview + installer and passed the silent install/uninstall smoke test.

## Downloadables

- `Sethu-1.2.1-unsigned.dmg` — macOS app, ad-hoc signed. 3,791,926 bytes. SHA-256 `2847208746d55e32b76a5d77deb63361cc591f38108b55f93e1770a82b2c8e99`
- `Sethu-1.2.1-android.apk` — Android companion, release-signed. 1,078,163 bytes. SHA-256 `d2a947e1724e0dbf22fc049e6c03fd2df9155c7e7fd059ee594af88ba4a26341`
- `Sethu-1.2.1-win-x64-preview.exe` — Windows preview app. 45,325,669 bytes. SHA-256 `47508b530881dc49c54645410111cbc141703dbe774523b955f4d79371eeb634`
- `Sethu-Setup-1.2.1-win-x64.exe` — Windows Inno Setup installer. 40,545,193 bytes. SHA-256 `4e2abf21ac458841204f0d6f11638bb6c8ca55b38c47a577fe2fa71e109ec747`
- `SHA256SUMS.txt` — combined checksums for all four files; `SHA256SUMS-windows-preview.txt` for Windows files.

Source fingerprint: `2e74a262d0071842c536`.

Verification marker: `2e74a262d0071842c536`

<!-- sethu-release: {"android":{"build":31,"fingerprint":"2e74a262d0071842c536","version":"1.2.1"},"macos":{"build":31,"fingerprint":"2e74a262d0071842c536","version":"1.2.1"}} -->
