# Sethu 1.1.4 — Release Notes

**Release date:** 2026-12-23
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion
**Version:** macOS 1.1.4 (build 6) · Android 1.1.4 (versionCode 6)

This release adds true in-app updates: clicking **Update Now** downloads, verifies
and installs the new Sethu build inside the app instead of opening a browser
download. It also retains the refreshed-downloadable update detection, clean
version-only UI, and mandatory version bumps from 1.1.3.

## Downloadables

- `Sethu-1.1.4-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID
  notarized. 2,515,274 bytes. SHA-256
  `fdf5a9a6d1dd8ec499935239185dcc5f32c74fa09d6c7be5c72273e0415c74e4`
- `Sethu-1.1.4-android.apk` — Android companion, debug-signed for sideloading
  (APK Signature Scheme v2, same signing key as previous releases). 937,023 bytes.
  SHA-256
  `27279f2b8236c86c76f977256c7c4c36737f0960f54c31060d8614d12ed19690`
- `SHA256SUMS.txt` — combined checksums for both files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Highlights since 1.1.3

### In-app updates (macOS + Android)

- **Update Now:** the available-update action is now **Update Now**. Sethu
  downloads the published artifact directly inside the app and shows progress
  in Settings/Status.
- **macOS in-app installer:**
  1. Downloads the latest DMG with `URLSession` and verifies its GitHub asset
     SHA-256 digest.
  2. Mounts the DMG read-only, checks the enclosed `Sethu.app` marketing
     version, build number and source fingerprint against the release metadata,
     and verifies its code signature.
  3. Stages the new app beside the installed bundle, then spawns a small helper
     that waits for the current process to exit, swaps the bundle in place,
     clears quarantine and relaunches the new version automatically.
  4. Network/checksum/verification/install errors are shown in Settings without
     disturbing the installed app.
- **Android in-app installer:**
  1. Requests the one-time “Install unknown apps” permission if needed, then
     downloads the release APK in-app to app cache with progress.
  2. Verifies the GitHub asset SHA-256 digest, exposes the APK through a
     read-only `ApkFileProvider` content URI (no `file://` exposure), and opens
     the system package installer for an in-place upgrade.
  3. Keeps the same debug signing key so the sideloaded APK upgrades cleanly over
     the installed app.
- **Update checking:** version → build/versionCode → embedded source fingerprint
  comparison remains, including skipping example/malformed `sethu-release`
  markers in release-note prose and reading the real metadata marker.
- **Version display:** UI shows marketing versions only (no `(build N)`/
  `(versionCode N)` suffixes); `bump-version.sh` requires a strictly greater
  marketing version for updated downloadables.

### Tests

- macOS: **169/169** unit tests pass (added AppModel in-app install success/
  failure tests plus all update-checker/parser/version-display tests).
- Android: **52/52** JVM unit tests pass (added SHA-256 digest verification test
  plus all update-checker/parser tests).
- macOS updater integration harness verified real GitHub DMG download, SHA-256
  digest check, mount, Info.plist version/build/fingerprint validation,
  codesign verification, staging and helper swap/relaunch on a temporary app
  bundle.
- Release artifacts verified: DMG mounted Info.plist 1.1.4 build 6, fingerprint
  `3252d241859871399c6b`, codesign verify OK, checksum OK; APK versionName 1.1.4,
  versionCode 6, BuildConfig fingerprint `3252d241859871399c6b`, installer
  permission/provider present, checksum OK.

## Install macOS

1. Open `Sethu-1.1.4-unsigned.dmg`, drag **Sethu** to **Applications**.
2. Unsigned build: right-click Sethu → Open → Open, or run
   `xattr -dr com.apple.quarantine "/Applications/Sethu.app"`.
3. Grant Local Network, Notifications and Accessibility as needed.

Signed/notarized builds require the repository Developer ID secrets
(`MACOS_CERTIFICATE_P12_BASE64`, etc.); when configured the release workflow
signs and notarizes automatically.

## Install Android

1. Allow installs from your browser/files app and open `Sethu-1.1.4-android.apk`.
2. Open Sethu, allow notifications; enable Notification access for notification
   sync, Enable call sync & caller ID, Enable SMS sync, Lock device (Device
   admin), and optionally Enable full storage access for SFTP.
3. Keep both devices on the same Wi-Fi; add the Mac by IP if discovery is blocked.

## Upgrading from an older version

- macOS: **Settings → Check for Updates** reports Sethu 1.1.4 is available on
  older versions and up to date on 1.1.4. Click **Update Now**; Sethu downloads,
  verifies, swaps and relaunches automatically. (Builds older than 1.1.4 still
  use the previous Download Update button once to reach a build with the in-app
  updater.)
- Android: **Check for Updates** reports v1.1.4 on older versions; tap **Update
  Now** to download and open the system installer in-app (allow unknown-app
  installs when prompted).

## Known limitations

- macOS updates require the app bundle to live in a writable location such as
  `/Applications` and need a moment to relaunch; the current window closes during
  the swap.
- Android package installation always shows the system installer confirmation
  dialog; fully silent updates require a device-owner/MDM setup.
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

<!-- sethu-release: {"android":{"build":6,"fingerprint":"3252d241859871399c6b","version":"1.1.4"},"macos":{"build":6,"fingerprint":"3252d241859871399c6b","version":"1.1.4"}} -->
