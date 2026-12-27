# Sethu 1.1.18 — Release Notes

**Release date:** 2026-12-24
**Refreshed:** 2026-12-27 (same version 1.1.18 / build 20)
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion; Windows 10/11 x64 for the Windows preview
**Version:** macOS 1.1.18 (build 20) · Android 1.1.18 (versionCode 20) · Windows 1.1.18 (build 20)

This release fixes the Android in-app updater so it no longer downloads the
update again on every click or offers a re-download of the version already
installed.

**2026-12-27 refresh:** all platform artifacts were rebuilt with the in-app
update checkers fixed to select the highest stable version from GitHub's
release list. Previously they asked GitHub for `releases/latest`, which picks
the most recently created release rather than the greatest version — so a
maintenance release such as `0.1.2` could be offered while `0.1.3` already
existed. macOS, Android and Windows now request `releases?per_page=100`, skip
drafts/prereleases, compare numeric versions, and never offer a downgrade.
The refreshed macOS and Android builds carry source fingerprint
`1fd2a156f965ff157502` (same version/build), so already-installed 1.1.18
macOS/Android builds treat the refreshed download as an in-app update.

## Downloadables

- `Sethu-1.1.18-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID
  notarized. 3,342,960 bytes. SHA-256
  `9e41e8546e88e3e267e5c925630175130553fcf1dcefd70d8a6ce5e23c645568`
- `Sethu-1.1.18-android.apk` — Android companion, debug-signed for sideloading
  (APK Signature Scheme v2, same signing key as previous releases). 1,035,835 bytes.
  SHA-256
  `a11f1f2df07528b1eb9db230c9ac8a76ed199b40d2197810fd32494d91957dec`
- `Sethu-1.1.18-win-x64-preview.exe` — Windows preview app (self-contained
  single-file x64). 45,308,889 bytes. SHA-256
  `2b91026f5ccf15d8a2ee84819436383a15180cb5218e45054c1ad28b83f83f94`
- `Sethu-Setup-1.1.18-win-x64.exe` — Windows Inno Setup installer.
  40,528,872 bytes. SHA-256
  `637d0fd303346a25fbf516ce8fe267ef387ad8ea4385b3d23d2cbcd359c1d241`
- `SHA256SUMS.txt` — combined checksums for all four files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Highlights since 1.1.17

### Update checker fix (2026-12-27 refresh)

- **Newest stable release always wins:** macOS, Android and Windows fetch the
  release list, ignore drafts and prereleases, and select the highest numeric
  version. `0.1.3` is chosen over `0.1.2` regardless of list order; an installed
  `0.1.3` or newer is never offered `0.1.2`.
- **Windows version display:** Settings and sidebar now read the installed
  version from the running app assembly (`1.1.18`) instead of a hardcoded
  string.
- **Regression coverage:** release-list selection, prerelease/draft filtering,
  HTTP endpoint/header checks, and no-downgrade decisions are covered on all
  three clients.

### Android in-app updater fixes

- **No repeated downloads:** the downloaded APK is now cached with its version,
  URL and SHA-256 metadata. If the cached APK is still valid for the pending
  release, **Update Now** becomes **Install Update** and opens the Android
  system installer directly — no network request or new file download.
- **No stale cache after updating:** when **Check for Updates** reports you are
  up to date, any previously downloaded update APK/cache metadata is cleaned up
  automatically.
- **Local/debug builds no longer see phantom updates:** an app build without an
  embedded source fingerprint (for example a local Android Studio run) now
  relies on the version/build number instead of treating an empty fingerprint
  as different from the release fingerprint. The same version and versionCode
  reports `You're up to date` instead of repeatedly offering the release APK.
- Returning from the “install unknown apps” permission screen re-enters the
  same cache-aware update path.
- Validation of a cached APK recomputes and verifies its SHA-256 before
  launching the installer.

### Included from earlier releases

- Android → Mac file sending uses Sethu’s inverted payload capability (Mac =
  TLS server / Android = TLS client) to avoid macOS
  `tlsReadFailed(-50)`; Android reports real success/failure reasons.
- Sequential Mac → Android files verified saved and visible; destination
  fallback, connect retries, 60s read timeout, stale failed-row cleanup and
  exact failure reasons retained.
- Android Transfer page received-files Open button, persisted transfer history;
  macOS persisted transfer history with Open/Reveal.
- 10 themes on both platforms, frosted headers, macOS stale-session cleanup,
  Android bottom-nav redesign and Contacts permission flow.

## Tests

- macOS: **216/216** unit tests pass (including release-list parser and
  `GitHubUpdateChecker` endpoint tests).
- Windows: **39/39** Core xUnit tests pass locally and on `windows-latest` CI;
  the Inno Setup installer silently installs and uninstalls in CI.
- Android: CI `build-android.sh` builds and verifies the release APK and runs
  the JVM unit tests; standalone `UpdateCheckerTest` 9/9 passes locally.
- Live GitHub API checks: Windows and Android checkers selected `v1.1.18`,
  reported an update from `1.1.17`, and reported up to date/no downgrade from
  `1.1.18` and `1.1.19`.
- Emulator updater verification (from initial 1.1.18 release):
  - Debug 1.1.17 build with empty fingerprint → **Check for Updates** shows
    `You're up to date (v1.1.17).`
  - Debug 1.1.16 build → Update available v1.1.17 → **Update Now** downloads
    once (cache `Sethu-update.apk` 953,755 bytes + version/url/SHA-256 metadata)
    and opens the package installer.
  - Relaunch → **Check for Updates** shows
    `Update v1.1.17 is already downloaded — ready to install.` and the button
    becomes **Install Update**; tapping it opens the system installer with the
    cached APK’s mtime unchanged (no re-download).
- Artifacts verified: DMG Info.plist 1.1.18 build 20, fingerprint
  `1fd2a156f965ff157502`, codesign OK, checksums OK; APK versionName 1.1.18,
  versionCode 20, BuildConfig fingerprint `1fd2a156f965ff157502`, checksum OK;
  Windows preview/installer checksums OK; combined `SHA256SUMS.txt` verifies.

## Install on each platform

1. macOS: **Settings → Check for Updates → Update Now** (or install
   `Sethu-1.1.18-unsigned.dmg`).
2. Android: **Settings → Check for Updates → Update Now** (or install
   `Sethu-1.1.18-android.apk`).
3. Windows: run `Sethu-Setup-1.1.18-win-x64.exe` (or
   `Sethu-1.1.18-win-x64-preview.exe`).
4. Once downloaded, subsequent clicks show **Install Update** and open the
   installer without downloading again.

## Known limitations

- If an Android failure reason reads `No space left on device`, free storage
  on the phone and resend.
- Android system installer still displays its own install confirmation; Sethu
  cannot install the APK silently.
- Opening a received file on Android depends on an installed viewer app for
  that file type.
- Android app themes apply to Sethu's own interface; system dialogs follow the
  Android system theme.
- Android Contacts sync asks for READ_CONTACTS and uses the system permission
  dialog.
- MPRIS shuffle/loop control depends on media-app custom actions/extras;
  album-art payload is sent Android → Mac when the app exposes local artwork.
- SFTP defaults to app-scoped Downloads; optional All-files access switches the
  root to shared internal storage.
- Developer ID signing/notarization not present in this artifact (no secrets on
  build machine); release workflow supports it when secrets are configured.
- Call sync covers cellular calls; VoIP app calls arrive via notification sync.
- Share file payloads/SMS attachments exist on Android; some third-party MMS
  providers may vary. No support for share-input-devices, virtual monitor, or
  ModemManager telephony.

<!-- sethu-release: {"android":{"build":20,"fingerprint":"1fd2a156f965ff157502","version":"1.1.18"},"macos":{"build":20,"fingerprint":"1fd2a156f965ff157502","version":"1.1.18"}} -->
