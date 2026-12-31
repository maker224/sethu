# Sethu 1.0.0 — Local-First Continuity for macOS, Windows & Android

**Release date:** 2026-12-31  
**Version:** macOS 1.0.0 (build 40) · Windows 1.0.0 (build 40) · Android 1.0.0 (versionCode 40)  
**Protocol:** `sethu.v1` · mutually authenticated TLS 1.2 with pinned certificates  
**License / source:** [github.com/maker224/sethu](https://github.com/maker224/sethu)  
**Privacy policy:** [`PRIVACY_POLICY.md`](../PRIVACY_POLICY.md) · [hosted web copy](https://maker224.github.io/sethu/privacy-policy.html)

Sethu connects your own devices directly — no cloud account, no telemetry, no ads, no third-party data sharing. This is the first public launch across all three platforms.

---

## Headline features

### Slice 1 — Smart Pasteboard & OTP HUD
- Live clipboard sync and a 20-item **Pasteboard Timeline** (`sethu.pasteboard.history`, stored in a `0600` local file).
- Automatic OTP detection, pinned OTP HUD and clipboard auto-clear after **60 seconds**; OTPs are never written to pasteboard history.

### Slice 2 — Adaptive Studio Remote
- Your Android phone becomes a Trackpad, Media remote, Presenter clicker or Action Deck for your desktop, morphing automatically to the active Mac app (~300ms context debounce) with manual override.
- Action Deck streams live `stdout`/`stderr` with Cancel and Re-run controls.

### Slice 3 — Live Drop & Vault
- File, text and link sharing with transfer progress, checksum verification, pause/resume records and transfer history.
- macOS **Drop Shelf** with drag-and-drop, Quick Look previews and inline file receipts.
- `sethu.vault.sync` delta reconciliation that rejects traversal and symlinks; optional SFTP folder sharing.

### Slice 4 — Spatial Bridge & Context Rules
- `sethu.bridge.metrics` telemetry: link route, latency, throughput, battery and signal.
- Opt-in Context Rules: DND mirroring, **Call Auto-Mute** (correctly restores audio that was already muted), **Step Away** lock, and LAN-drop grace-period auto-lock.

### Slice 5 — Grouped Focus Feed
- App/conversation-grouped notifications with search and filters, inline `sethu.notification.media` previews, optimistic quick replies, dismiss sync and per-app silence.
- Complete paired-device cleanup via **Forget Device**.

### Slice 6 — System Surfaces
- macOS **Menu Bar popover** with OTP pinning, drag-and-drop and background persistence.
- Android **Quick Settings tile** plus compact 2×2 and expanded 4×2 home-screen widgets.
- Local Light theme across macOS, Windows and Android.

### Phase 1 — Daily Continuity
- **Guest Drop QR portal** (macOS, Windows, Android): ephemeral one-time local web page with QR code for nearby guests; drag/drop upload, host downloads, 15-minute idle auto-stop, strict path sanitization and received-file confirmation.
- **One-Tap Localhost Tunnel** (`sethu.dev.tunnel`): share a localhost dev port from macOS/Windows through an authenticated ephemeral LAN proxy and tap **Open on Phone** on Android; clean teardown on Stop or disconnect.
- **Live Browser Tab Handoff** (`sethu.browser.handoff`): send the active tab or clipboard `http(s)` URL between desktop and phone with a dismissible **Continue** pill; non-HTTP(S) schemes are rejected.

### Phase 2 — Trust, Privacy & Documents
- **Instant Document Scanner** (`sethu.scanner.*`): desktop trigger → Android multi-page ML Kit Document Scanner (crop/deskew) + on-device OCR → searchable PDF delivered to desktop Downloads with **Open / Copy Text / Reveal**.
- **Locked Private Vault** (`sethu.vault.private`): AES-256-GCM at rest with encrypted index, platform keystore/biometrics (Touch ID/Keychain, DPAPI/Windows Hello, AndroidKeyStore/BiometricPrompt), `0600` permissions, no disk thumbnails, excluded from Guest Drop/SFTP, auto-lock after 2 minutes idle and on Step Away/background.
- **Phone Biometric Approval** (`sethu.auth.approve`): 30-second requests signed by the paired phone's pinned device identity; desktop verifies signature, expiry and nonce replay.

### Phase 3 — Continuity Studio
- **Continuity Camera & Wireless Mic controls** (`sethu.media.camera`): camera stream negotiation and remote **Torch / Lens / Pause / Mute / Stop** controls, with Android Camera2 preview frames shown in an in-app macOS/Windows preview.
- **Universal Cursor & Keyboard** (`sethu.input.seamless`): screen-edge handoff with dwell threshold, floating Android cursor overlay and Accessiblity-based gesture/text injection, plus failsafe release (`Esc` × 3 or `Ctrl+Alt+Esc`).
- **Proximity Auto-Wake & Wireless Audio Bridge**: rolling 8-second RSSI hysteresis that ignores single-sample spikes and locks/wakes only on sustained near/far states; audio-bridge state/control with volume, latency readout and instant **Stop Audio**.

> **Preview notes:** Continuity Camera currently uses a low-frame-rate JPEG preview sender (hardware H.264/HEVC, virtual camera drivers and Opus audio capture are follow-up work); Universal Cursor is system-wide on macOS via Accessibility-gated monitors and window-scoped on Windows; BLE radio advertising/scanning for Proximity and Opus audio transport for the Audio Bridge are not yet wired (hysteresis logic and controls are present). All live features include clear in-app indicators and one-tap Stop controls.

---

## Downloadables

| Platform | Primary download | Also included |
|---|---|---|
| **macOS 14+** (arm64 + x86_64 universal) | `Sethu-1.0.0-universal.dmg` | `Sethu-1.0.0-universal.zip` (auto-updater archive), `SHA256SUMS.txt`, `release-manifest.json` |
| **Windows 10/11 x64** | `Sethu-Setup-1.0.0-win-x64.exe` (Inno Setup installer) | `Sethu-Setup-1.0.0-win-x64.msi` (per-user MSI when produced by CI/local wixl), `Sethu-1.0.0-win-x64-preview.exe`, checksums, `release-manifest.json` |
| **Android 8.0+** (API 26+) | `Sethu-1.0.0-android.apk` (universal, sideload/direct) | `Sethu-1.0.0-android.aab` (Google Play Console) |
| **All** | `release-manifest.json` | `SHA256SUMS.txt` |

> Local unsigned dry-run builds add `-unsigned` to macOS artifact names (`Sethu-1.0.0-universal-unsigned.dmg/.zip`). The exact artifact names and SHA-256 values for a published release are authoritative in its attached `release-manifest.json` and `SHA256SUMS.txt`.

---

## Quick start

### macOS
1. Download `Sethu-1.0.0-universal.dmg` (and verify it below).
2. Open the DMG and drag **Sethu** to **Applications**.
3. Launch Sethu; open **Settings → Permissions** to grant Local Network and optional Notifications/Accessibility permissions when you use those features.
4. Install **Sethu for Android** (or Windows) on the other device, add the other device's IP if discovery is blocked by the router, and confirm the matching 6-digit pairing code on both screens.

### Windows
1. Download and run `Sethu-Setup-1.0.0-win-x64.exe` (start-menu shortcut, optional launch-at-login, optional config purge on uninstall) — or `Sethu-Setup-1.0.0-win-x64.msi` for a per-user MSI install.
2. Or run the portable `Sethu-1.0.0-win-x64-preview.exe` without installing.
3. Launch Sethu, allow it through Windows Firewall for **Private networks** when prompted, then pair with your phone using the 6-digit code.
4. For Microsoft Store/MSIX or managed deployment, use the MSI with standard `msiexec /i` options.

### Android
1. On the phone, allow installing apps from the browser/file manager source you use, then open `Sethu-1.0.0-android.apk` to sideload. (Google Play users receive the `Sethu-1.0.0-android.aab` build through the Play Console track.)
2. Open Sethu and follow the onboarding prompts. Grant only the permissions you want to use:
   - **Notification Access** for Focus Feed mirroring
   - **SMS / Call Log / Contacts** for messages, Call Auto-Mute and caller ID
   - **Accessibility Service** for remote lock and Universal Cursor
   - **Camera** for Document Scanner/Continuity Camera
   - **All files access** for SFTP/Live Drop folder sharing
3. Install the companion macOS or Windows app and pair both devices on the same Wi-Fi (or configure a relay/Tailscale for cross-network sync).

---

## Verify downloads (SHA-256)

Checksums are published in `release-manifest.json` (per platform artifact, with download URL, size and `sha256` hex) and in `SHA256SUMS.txt`.

### macOS / Linux
```bash
# Verify every downloaded artifact against SHA256SUMS.txt
shasum -a 256 -c SHA256SUMS.txt

# Or inspect one artifact directly
shasum -a 256 Sethu-1.0.0-universal.dmg
shasum -a 256 Sethu-1.0.0-universal.zip
shasum -a 256 Sethu-1.0.0-android.apk
```

### Windows PowerShell
```powershell
Get-FileHash .\Sethu-Setup-1.0.0-win-x64.exe -Algorithm SHA256
Get-FileHash .\Sethu-Setup-1.0.0-win-x64.msi -Algorithm SHA256
Get-FileHash .\Sethu-1.0.0-win-x64-preview.exe -Algorithm SHA256 2>$null

# Compare with release-manifest.json
(Get-Content .\release-manifest.json -Raw | ConvertFrom-Json).artifacts.windows.setupExe.sha256
(Get-Content .\release-manifest.json -Raw | ConvertFrom-Json).artifacts.windows.previewExe.sha256
```

### Cross-platform manifest verification (Python 3)
```bash
python3 - <<'PY'
import hashlib, json, pathlib
manifest = json.loads(pathlib.Path("release-manifest.json").read_text())
for platform, artifacts in manifest["artifacts"].items():
    for kind, artifact in artifacts.items():
        path = pathlib.Path(artifact["name"])
        if not path.exists():
            print(f"SKIP {platform}.{kind}: {path} not downloaded")
            continue
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        size = path.stat().st_size
        ok = digest == artifact["sha256"] and size == artifact["size"]
        print(f"{'OK  ' if ok else 'FAIL'} {platform}.{kind}: {path} sha256={digest[:12]}…")
        if not ok:
            raise SystemExit(1)
PY
```

Expected `release-manifest.json` shape:
```json
{
  "schemaVersion": 1,
  "version": "1.0.0",
  "build": 40,
  "androidVersionCode": 40,
  "tag": "v1.0.0",
  "releaseDate": "2026-12-31",
  "changelog": ["…"],
  "sourceFingerprint": "…",
  "artifacts": {
    "macos": {
      "dmg": { "name": "…", "url": "…", "sha256": "…", "size": 0 },
      "zip": { "name": "…", "url": "…", "sha256": "…", "size": 0 }
    },
    "windows": {
      "setupExe": { "name": "…", "url": "…", "sha256": "…", "size": 0 },
      "msi": { "name": "…", "url": "…", "sha256": "…", "size": 0 },
      "previewExe": { "name": "…", "url": "…", "sha256": "…", "size": 0 }
    },
    "android": {
      "apk": { "name": "…", "url": "…", "sha256": "…", "size": 0 },
      "aab": { "name": "…", "url": "…", "sha256": "…", "size": 0 }
    }
  }
}
```

The macOS and Windows in-app updaters read `release-manifest.json`, compare semver and **fail closed** if the downloaded archive's SHA-256 does not match the manifest. Note: the `sha256` value in the actual attached `release-manifest.json` is authoritative for your release; do not rely on a checksum from a different build.

---

## Privacy & permissions in one paragraph

Sethu has **no developer backend, no analytics, no ad SDKs and no third-party data sharing**. Pairing and device traffic use mutually authenticated TLS 1.2 with pinned certificates over your LAN (or an optional self-hosted relay/Tailscale). Sensitive permissions are opt-in and used only for the feature you enable. Local history uses `0600` permissions, OTP codes auto-clear after 60 seconds and are never saved to history, Private Vault files are AES-256-GCM encrypted at rest, and **Forget Device** purges paired-device data. Full details: [`PRIVACY_POLICY.md`](../PRIVACY_POLICY.md) · [hosted copy](https://maker224.github.io/sethu/privacy-policy.html).

## Known notes
- Hardware-dependent features (ML Kit Scanner/OCR, BiometricPrompt, Camera2 preview, Windows Hello/DPAPI, installer smoke) require verification on physical devices/Windows runners; see [`docs/release-pipeline.md`](release-pipeline.md) for build/signing steps.
- Google Play distribution uses the `.aab`; direct GitHub Releases use the universal `.apk`.
- For a fully signed production release, configure the macOS Developer ID/notary, Windows Authenticode, and Android keystore secrets documented in [`docs/release-pipeline.md`](release-pipeline.md).

**Full changelog:** [`CHANGELOG.md`](../CHANGELOG.md) · **Store listing kit:** [`docs/PLAY_STORE_LISTING.md`](PLAY_STORE_LISTING.md) · **Source:** [github.com/maker224/sethu](https://github.com/maker224/sethu)
