# Sethu 1.3.2 — Light Theme Across macOS, Android and Windows

**Release date:** 2026-12-31
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion; Windows 10/11 x64 for the Windows app
**Version:** macOS 1.3.2 (build 39) · Android 1.3.2 (versionCode 39) · Windows 1.3.2 (build 39)

## Light theme in every app format

- **macOS:** added `AppearanceMode.light` (“Light” / “Clean daylight clarity”) to Preferences → Appearance. Uses the `#F4F6FB` / white / `#2563EB` daylight palette, opt-in light gradient backdrop, white cards with soft `#D8E0EE` borders, ink text, automatic Aqua/light system appearance, light-tinted shadows and controls, and blue default accent when White would vanish on light surfaces. Legacy `light`/`daylight` preferences normalize to Light.
- **Android:** retained the 1.3.1 Light theme (`Settings → Appearance → Light`) with daylight palette, dark system-bar icons, light-aware backdrop glows and bordered swatch.
- **Windows:** added `Light` (“Clean daylight clarity”) to Settings → Theme. ThemeManager switches Avalonia `ThemeVariant.Light`, a `#F4F6FB` daylight backdrop gradient, white/translucent surfaces, ink/muted text, `#D8E0EE` borders, blue brand accents, light Fluent control resources, and keeps the bridge diagram/status accents readable. `light`/`daylight` preferences normalize to Light.
- Light theme now works across **macOS, Android and Windows**; no platform is left with a dark-only palette.

## Verification

- macOS: **267/267** XCTest pass including expanded `PersistenceTests` for 8 themes, Light display name/subtitle, `.light` colorScheme and `light`/`daylight` migration.
- Android: **110/110** JVM tests pass; lint 0 errors.
- Windows: App project builds cleanly (`dotnet build Sethu.Windows.App.csproj -c Release` succeeded); Core tests run in release CI.
- Release workflow/build assets updated below.

## Downloadables

- `Sethu-1.3.2-unsigned.dmg` — macOS app, ad-hoc signed. 3,928,531 bytes. SHA-256 `1b00cf89fa1659ebccb4fd69325cb1ca4f01f538136b048b785439c38104f52e`
- `Sethu-1.3.2-android.apk` — Android companion, release-signed. 1,092,863 bytes. SHA-256 `acdc24cba47e0b32fccf3a98db50dea7032d0c14b6c4d3989b7429ddb3c5100e`
- `Sethu-1.3.2-win-x64-preview.exe` — Windows preview app. 45,325,662 bytes. SHA-256 `3a56257d116826c2c74c899cc6216781bd8f14e215ac1ab84e00020de50210d8`
- `Sethu-Setup-1.3.2-win-x64.exe` — Windows Inno Setup installer. 40,545,299 bytes. SHA-256 `a6ef8715213244664869876c08d852ebf27eda6d986503c153e2e1f54a50496a`
- `SHA256SUMS.txt` — combined checksums for all four files; `SHA256SUMS-windows-preview.txt` for Windows files.

Published by release workflow run `52923143574` (macOS, Android, Windows and publish jobs all succeeded).

Source fingerprint: `db1d213cb412dda84f1a`.

Verification marker: `db1d213cb412dda84f1a`

<!-- sethu-release: {"android":{"build":39,"fingerprint":"db1d213cb412dda84f1a","version":"1.3.2"},"macos":{"build":39,"fingerprint":"db1d213cb412dda84f1a","version":"1.3.2"}} -->
