# Sethu Release Pipeline

## Single source of truth

Edit `version.json` (`version`, `buildNumber`, `androidVersionCode`) or run:

```bash
./scripts/bump-version.sh 1.3.4        # increments buildNumber + Android versionCode
./scripts/sync_version.py --check      # CI verification; fails if any manifest drifted
./scripts/sync_version.py              # propagate version.json to generated manifests
```

Consumers:

- **macOS:** `project.yml` `MARKETING_VERSION`/`CURRENT_PROJECT_VERSION` feed `Resources/Info.plist` via XcodeGen and the release build settings. `NSCameraUsageDescription`/`NSMicrophoneUsageDescription` and camera/audio/Apple Events entitlements are declared in `project.yml` → `Resources/Sethu.entitlements`.
- **Windows:** `Sethu.Windows.App.csproj` (`Version`/`AssemblyVersion`/`FileVersion`/`InformationalVersion`), `app.manifest`, `Windows/installer/sethu.iss`, and `WindowsUpdateChecker.FallbackVersion`.
- **Android:** `Android/app/build.gradle.kts` reads `../version.json` directly (CI may still pass `-PsethuVersionName`/`-PsethuVersionCode`).

## Local dry run

```bash
# macOS universal DMG + updater ZIP (ad-hoc locally; Developer ID when secrets exist)
./scripts/package-release.sh 1.0.0

# Android R8-minified release APK + AAB (uses ~/.android/sethu-release.keystore)
./scripts/build-android.sh 1.0.0

# Windows single-file preview EXE + per-user MSI (wixl from msitools) and Setup EXE on Windows
./Windows/scripts/build-windows.sh 1.0.0

# Checksums + release-manifest.json for a dist directory
python3 scripts/generate_release_manifest.py --dist dist --tag v1.0.0 --strict
```

## Artifacts

| Platform | Artifact | Notes |
|---|---|---|
| macOS | `Sethu-<version>-universal[.dmg]` | Universal `arm64` + `x86_64`, Developer ID hardened runtime, notarized + stapled when secrets are configured |
| macOS | `Sethu-<version>-universal.zip` | Updater archive (contains stapled `Sethu.app`) |
| Windows | `Sethu-Setup-<version>-win-x64.msi` | Per-user MSI via `wixl` (`Windows/installer/sethu.wxs`): Start Menu shortcut, `LaunchAtLoginFeature` (uncheck/omit via `ADDLOCAL=MainFeature`), per-user install under `%LOCALAPPDATA%\Programs\Sethu`, preserves `%APPDATA%\Sethu-Windows` on uninstall |
| Windows | `Sethu-Setup-<version>-win-x64.exe` | Inno Setup installer built on the Windows runner: Start Menu shortcut, optional launch-at-login task, optional purge-config-on-uninstall task |
| Windows | `Sethu-<version>-win-x64-preview.exe` | Single-file portable preview app |
| Android | `Sethu-<version>-android.apk` | Universal release-signed R8-minified APK for GitHub Releases/sideloading |
| Android | `Sethu-<version>-android.aab` | Release-signed R8-minified Android App Bundle for Google Play |
| All | `release-manifest.json` | Version/build/changelog/source fingerprint + per-artifact URLs, sizes, SHA-256 checksums |
| All | `SHA256SUMS.txt` | Combined SHA-256 checksums for all artifacts + manifest |

## Signing and CI secrets (placeholders)

| Platform | Secrets | Behavior when absent |
|---|---|---|
| macOS | `MACOS_CERTIFICATE_P12_BASE64`, `MACOS_CERTIFICATE_PASSWORD`, `KEYCHAIN_PASSWORD`, `NOTARY_APPLE_ID`, `NOTARY_TEAM_ID`, `NOTARY_PASSWORD` | Builds clearly labelled unsigned universal DMG/ZIP (`-unsigned`) for local testing |
| Windows | `WINDOWS_CERTIFICATE_BASE64`, `WINDOWS_CERTIFICATE_PASSWORD` | Builds unsigned preview/Setup EXE; script automatically uses `signtool` when the cert is present |
| Android | `ANDROID_RELEASE_KEYSTORE_BASE64`, `ANDROID_RELEASE_STORE_PASSWORD`, `ANDROID_RELEASE_KEY_ALIAS`, `ANDROID_RELEASE_KEY_PASSWORD` | `build-android.sh` generates/uses `~/.android/sethu-release.keystore`; CI warns |

Never commit certificates, keystores, or passwords. `release.yml` uses `GITHUB_TOKEN` for publishing.

## Auto-update manifest flow

1. `release.yml` triggers on `v*.*.*` tags.
2. `verify-version` checks `sync_version.py --check` and that the tag equals `v<version.json version>`.
3. `tests` runs the full macOS, Windows Core, and Android JVM/lint suites in parallel; any failure blocks all builds.
4. `build-macos`, `build-windows`, and `build-android` run in parallel and upload artifacts.
5. `publish` downloads all artifacts, runs `generate_release_manifest.py --strict`, and creates a **draft** GitHub Release containing the DMG, ZIP, MSI/Setup EXE/preview EXE, APK, AAB, `release-manifest.json`, and `SHA256SUMS.txt`. Publish the draft after review.

The macOS and Windows in-app updaters fetch:

```
https://github.com/maker224/sethu/releases/latest/download/release-manifest.json
```

They compare semver, download the platform archive from the manifest URL, and **fail closed** unless the downloaded bytes match the manifest SHA-256 before prompting to install/restart. Older releases without a manifest fall back to the GitHub releases API.

- macOS updater: `Sources/App/UpdateChecker.swift` (`ReleaseManifest`) + `Sources/App/InAppUpdater.swift` (ZIP extraction or DMG fallback, checksum verification).
- Windows updater: `Windows/src/Sethu.Windows.Core/WindowsUpdateChecker.cs` (`ParseManifest`, manifest fetch) + `MainWindow.axaml.cs` (SHA-256 verification via `WindowsUpdateIntegrity`, MSI/Setup EXE helper).
