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

- `Sethu-1.3.2-unsigned.dmg` — macOS app, ad-hoc signed. 3,883,634 bytes. SHA-256 `1658e0075f7af3fa825f3204e6d9a3eb3bc06287c48adc61c65f4004459c880e`
- `Sethu-1.3.2-android.apk` — Android companion, release-signed. 1,092,863 bytes. SHA-256 `32e4246b67c72e7928e94d52cc76058dd7afddd41791c179fbae99ea836d5f14`
- `Sethu-1.3.2-win-x64-preview.exe` — Windows preview app. __WIN_PREVIEW_SIZE__ bytes. SHA-256 `__WIN_PREVIEW_SHA__`
- `Sethu-Setup-1.3.2-win-x64.exe` — Windows Inno Setup installer. __WIN_SETUP_SIZE__ bytes. SHA-256 `__WIN_SETUP_SHA__`
- `SHA256SUMS.txt` — combined checksums for all four files; `SHA256SUMS-windows-preview.txt` for Windows files.

Source fingerprint: `db1d213cb412dda84f1a`.

Verification marker: `db1d213cb412dda84f1a`

<!-- sethu-release: {"android":{"build":39,"fingerprint":"db1d213cb412dda84f1a","version":"1.3.2"},"macos":{"build":39,"fingerprint":"db1d213cb412dda84f1a","version":"1.3.2"}} -->
