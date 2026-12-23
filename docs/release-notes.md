# Sethu 1.1.3 — Release Notes

**Release date:** 2026-12-23
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion
**Version:** macOS 1.1.3 (build 5) · Android 1.1.3 (versionCode 5)

This release makes the in-app update check reliable when release downloadables are
refreshed, removes internal build counts from the user-facing version display, and
publishes build/source metadata with the release artifacts so updated downloadables
are detected as available updates.

**Supersedes v1.1.2:** release-note parsers on both platforms now skip example
`sethu-release` marker text mentioned in the notes prose and continue to the real
metadata marker instead of stopping at the first marker-like string.

## Downloadables

- `Sethu-1.1.3-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID
  notarized. 2,486,496 bytes. SHA-256
  `5dd6bab63d8494f1b06c53c23d2dfd5780b9ae09e9d59a4239e083be82b2b3b4`
- `Sethu-1.1.3-android.apk` — Android companion, debug-signed for sideloading
  (APK Signature Scheme v2, same signing key as previous releases). 933,231 bytes.
  SHA-256
  `240242f4516a6096b27efd8bf06a40c76853ec01526de378847748ffdba190d0`
- `SHA256SUMS.txt` — combined checksums for both files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Highlights since 1.1.1

### In-app update checks

- **Refreshed downloadables are detected (macOS + Android):** update checks now
  compare the marketing version first, then the published build
  (`CFBundleVersion` on macOS / `versionCode` on Android), then an embedded source
  fingerprint. Rebuilt DMG/APK assets with newer build/source changes no longer
  report “up to date”.
- **Release metadata marker:** release scripts embed a deterministic source
  fingerprint (`SethuBuildFingerprint` in macOS Info.plist,
  `BuildConfig.SETHU_BUILD_FINGERPRINT` on Android) and publish a hidden
  `sethu-release` metadata comment in the release notes. Parsers skip malformed
  or example markers, read the real metadata marker, and fall back to the
  human-readable `macOS X (build N)` / `Android Y (versionCode M)` line for older
  releases such as v1.1.1.
- **No build counts in the UI:** Settings shows only the version, e.g.
  `Sethu 1.1.3`, status reads `Sethu 1.1.3 is up to date.`, and available updates
  show the new version without `(build N)`/`(versionCode N)` suffixes.
- **Version bumps are mandatory for updated downloadables:**
  `scripts/bump-version.sh` rejects same-or-lower marketing versions so an
  updated app visibly changes the version shown after installing.

### Release tooling

- Added `scripts/release_metadata.py` for deterministic source fingerprints,
  per-platform metadata JSON files, and merging metadata markers into release
  notes.
- `scripts/package-release.sh` / `scripts/build-android.sh` embed and verify the
  fingerprint, write `dist/release-metadata-<platform>.json`, and update the
  hidden marker in `docs/release-notes.md` for default `dist` builds.
- `.github/workflows/release.yml` merges both platforms’ metadata into published
  release notes and updates existing release notes with `gh release edit`.

### Tests

- macOS: **167/167** unit tests pass (update marker/human build parsing,
  malformed/example marker skipping, newer-build, refreshed-fingerprint,
  prerelease withholding, AppModel and version-display tests).
- Android: **51/51** JVM unit tests pass (versionCode, fingerprint,
  human-readable release-note parsing and example-marker skipping tests).
- Release artifacts verified: DMG mounted Info.plist 1.1.3 build 5, fingerprint
  `285c2479df518d5d6a07`, codesign verify OK, checksum OK; APK versionName 1.1.3,
  versionCode 5, BuildConfig fingerprint `285c2479df518d5d6a07`, checksum OK.

## Install macOS

1. Open `Sethu-1.1.3-unsigned.dmg`, drag **Sethu** to **Applications**.
2. Unsigned build: right-click Sethu → Open → Open, or run
   `xattr -dr com.apple.quarantine "/Applications/Sethu.app"`.
3. Grant Local Network, Notifications and Accessibility as needed.

Signed/notarized builds require the repository Developer ID secrets
(`MACOS_CERTIFICATE_P12_BASE64`, etc.); when configured the release workflow
signs and notarizes automatically.

## Install Android

1. Allow installs from your browser/files app and open `Sethu-1.1.3-android.apk`.
2. Open Sethu, allow notifications; enable Notification access for notification
   sync, Enable call sync & caller ID, Enable SMS sync, Lock device (Device
   admin), and optionally Enable full storage access for SFTP.
3. Keep both devices on the same Wi-Fi; add the Mac by IP if discovery is blocked.

## Upgrading from an older version

- macOS: **Settings → Check for Updates** reports Sethu 1.1.3 is available on
  older versions (1.1.2 / 1.1.1 / 1.1.0) and up to date on 1.1.3; download the DMG
  and drag Sethu to Applications.
- Android: **Check for Updates** reports v1.1.3 on older versions and offers the
  APK; installing it upgrades in place (same debug signing key, versionCode 5).

## Known limitations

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

<!-- sethu-release: {"android":{"build":5,"fingerprint":"285c2479df518d5d6a07","version":"1.1.3"},"macos":{"build":5,"fingerprint":"285c2479df518d5d6a07","version":"1.1.3"}} -->
