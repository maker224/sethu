# Sethu Privacy Policy

**Effective date:** 2026-12-31  
**Applies to:** Sethu for macOS, Sethu for Windows, and Sethu for Android (package `com.maker224.sethu`)  
**Contact:** [github.com/maker224/sethu/issues](https://github.com/maker224/sethu/issues)

## The short version

- **Sethu is local-first.** It connects your own devices directly over your local Wi‑Fi/LAN — or over an optional Tailscale network or a relay server **you configure and host**.
- **Zero cloud, zero telemetry.** Sethu has no developer-operated backend, no analytics, no crash-reporting SDK, no advertising SDK, and no third-party data sharing.
- **Your data stays on your devices.** Pairing, clipboard history, notifications, messages, files, camera previews, and OCR output are processed locally and, when sent to a paired device, travel over mutually authenticated TLS 1.2 with pinned certificates.
- **You are in control.** Sensitive permissions are optional and off until you grant them. You can stop any live feature instantly and permanently delete paired-device data in-app with **Forget Device**.

## 1. How Sethu communicates (Zero Cloud / Zero Telemetry)

Sethu's protocol (`sethu.v1`) discovers and connects paired devices directly: high-speed LAN communication goes device-to-device over mutually authenticated TLS 1.2 with certificate pinning. Pairing uses a code derived from both devices' public keys and a timestamp; after pairing, each device pins the other's certificate and rejects mismatched certificates.

There are **no Sethu developer servers**:
- No accounts, cloud sync, analytics, usage metrics, crash uploads, or advertising.
- No third-party data brokers, data sharing, or selling of data.
- No tracking identifiers or advertising IDs are collected.

Two optional paths are **user-controlled**:
- **User-configured relay** — If you choose to enter a relay address in Sethu, the relay only forwards encrypted TLS bytes between your paired devices. You host that relay yourself (`scripts/sethu-relay.py`); it holds no keys, accounts, or plaintext data.
- **Tailscale / user-managed networking** — You may connect your own devices through Tailscale; Sethu still performs its own end-to-end mutual TLS 1.2 and certificate pinning.

The only routine contact with a developer-controlled location is **checking for and downloading Sethu updates from GitHub Releases** (`github.com/maker224/sethu/releases` and `release-manifest.json`). That request is made to GitHub, which may see your IP address and basic request metadata under GitHub's own privacy policy. Sethu sends no analytics or identifiers in update requests. Android app distribution through Google Play and on-device ML Kit components are governed by Google's applicable terms.

## 2. Permissions: what they do and why

Sethu asks only for permissions needed by a feature you choose to use. Every sensitive permission is opt-in, explained in-app, and can be revoked in your operating system settings.

### Notification Access (Android)
- **Used for:** Grouped Focus Feed mirroring, quick replies, dismiss sync, and OTP detection for the Smart OTP HUD.
- **What happens:** Notifications are processed locally on your phone and mirrored to your paired device over the encrypted link. Notification contents are stored locally in a bounded feed cache. Sethu does not run an analytics service over your notifications.
- **Control:** Disable Sethu in Android Notification Access settings or use **Forget Device / Clear Feed**; cached notifications, thumbnails, and replies are removed.

### SMS, Call Log & Contacts (Android)
- **Used for:** SMS mirroring, sending replies, call activity mirroring and Call Auto-Mute, and matching phone numbers to contacts for caller ID.
- **What happens:** SMS/Call Log/Contacts are accessed only when you grant the runtime permissions on the phone. Messages, call events, and contact matches are sent only to your paired device over the encrypted link and kept in local caches on your devices.
- **Control:** Revoke SMS, Phone, or Contacts permissions in Android settings; use **Forget Device** to clear paired-device caches.

### Accessibility Service (`sethu.sentinel.lock.request`, Universal Cursor)
- **Used for:**
  1. **Remote screen lock / Step Away** — `GLOBAL_ACTION_LOCK_SCREEN` when you use Lock Device or Step Away from your paired device.
  2. **Universal Cursor & Keyboard overlay** — showing a floating pointer overlay and performing taps/swipes/text input on your phone while you explicitly hand off your desktop cursor to the phone.
- **What happens:** Sethu's Accessibility Service is configured not to retrieve window content. It performs lock actions and, only while the overlay is active, injects pointer gestures and text you send from your paired device. It does not read or transmit screen contents, passwords, or keystrokes to any server. A persistent floating indicator and one-tap **Stop** control are shown while cursor control is active; failsafes (`Esc` × 3 or `Ctrl+Alt+Esc` on desktop) release control immediately.
- **Control:** Turn off Sethu's Accessibility Service in Android Settings → Accessibility at any time.

### Camera & Microphone
- **Used for:** Instant Document Scanner (multi-page document capture and on-device OCR), Continuity Camera (preview stream from phone to paired desktop), and microphone/audio bridge features when enabled.
- **What happens:** Android shows a runtime Camera (and Microphone, where requested) permission prompt. Captured document pages are processed on-device with Google ML Kit OCR; Sethu generates the PDF locally and sends it over the encrypted link to your paired desktop. Continuity Camera frames are sent only to your paired desktop and shown in the in-app preview. Microphone audio, when supported, is streamed only to your paired device. Nothing is uploaded to Sethu or any analytics/cloud service.
- **Control:** Deny/revoke Camera or Microphone permission in Android settings; use the in-app **Stop Camera / Stop Audio / Stop** controls at any time.

### Storage / All Files Access (`MANAGE_EXTERNAL_STORAGE`, Android)
- **Used for:** Live Drop & Vault file transfers, SFTP sharing of your chosen folder, saved received files in Downloads, and document/PDF handling.
- **What happens:** The permission lets Sethu read and write the files you explicitly choose to send or share through Sethu Vault/SFTP and save received files to Downloads. Sethu does not scan or upload your files. **Private Vault** files are stored encrypted in Sethu's private app storage and are excluded from Guest Drop and SFTP shares.
- **Control:** Revoke Files/All files access in Android settings; delete received files from Downloads or clear app storage.

### Other permissions we use
- **Local network / Wi‑Fi / multicast (Android, macOS, Windows):** Discover and connect directly to paired devices on your LAN.
- **Biometric / device credential (`USE_BIOMETRIC`, Keychain, Windows Hello):** Unlock Private Vault and approve sensitive actions locally. Biometric data never leaves your device's secure hardware/OS; Sethu only receives success/failure and signs approval challenges with its device key.
- **Notifications (`POST_NOTIFICATIONS`), foreground service, wake lock, battery optimization:** Keep the optional foreground sync connection alive and show required Android status/notifications.
- **Install unknown apps / package install (Android):** Only for optional in-app APK self-updates that you explicitly start; the update is SHA-256 verified before install.
- **Vibration, telephony state, audio settings:** Ring/Find Phone, call state detection for Call Auto-Mute, and media/system volume control.
- **Apple Events / Automation (macOS), Downloads, Camera & Microphone:** Control media playback when requested and save received files to your chosen folder.

## 3. Data retention, security & deletion

### Local storage & permissions
- Sethu stores its local configuration, pairing trust, caches, and history in app data directories (macOS `~/Library/Application Support/Sethu`, Windows `%APPDATA%\Sethu-Windows`, Android app-private storage).
- Sensitive local files use restrictive permissions (`0600`/`0700` where the OS supports POSIX modes). On Windows, local keys are protected with user-scoped DPAPI; macOS uses Keychain; Android uses AndroidKeyStore where available.
- Received files are saved to your Downloads folder (or your chosen folder) until you delete them.

### Clipboard, OTPs and history
- The Pasteboard Timeline keeps at most the latest **20** items in a `0600` local file.
- OTP codes shown in the Smart OTP HUD or copied to the clipboard are **automatically cleared after 60 seconds** if the clipboard still contains that code, and OTPs are **never persisted** to pasteboard history. Copying something else in the meantime prevents clearing the newer value.

### Private Vault
- Private Vault files are encrypted at rest with **AES-256-GCM** and an encrypted index.
- The locally generated master key is held in the platform secure store: macOS Keychain, Windows DPAPI, or AndroidKeyStore.
- Vault files are kept in a separate app-private directory, excluded from Guest Drop and standard SFTP shares. Sethu does not generate disk thumbnails for vault items.
- Private Vault automatically locks after **2 minutes of inactivity**, when the app goes to the background/minimizes, and immediately on Step Away lock. Access requires platform biometrics/device credential or explicit phone biometric approval.

### Retention & deletion
- **Forget Device** (in-app) immediately removes data derived from that peer: paired trust and plugin settings, feed notifications, cached thumbnails and replies, clipboard history, Handoff queue, transfer history, and pending resume records on the initiating device. Files already saved to your Downloads folder remain until you delete them. Private Vault entries are local-only and remain available to you until you remove them or clear app data.
- **Clear Feed / Clear History** removes local cached feed content and thumbnails.
- **Uninstalling** the app and clearing app storage removes all local Sethu data and keys from that device. On Windows, the installer removes app files but preserves `%APPDATA%\Sethu-Windows` by default; the Inno Setup installer offers an optional "Remove local Sethu settings when uninstalling" task, and MSI users can delete `%APPDATA%\Sethu-Windows` manually.
- **No server-side data to delete:** Because Sethu has no developer accounts or backend, there is no server copy of your data to request deletion of. If you use a self-hosted relay, its operator (you) controls any logs.

### Security
- Mutual TLS 1.2 with pinned certificates for device links; explicit pairing verification code; mismatched certificates are rejected.
- Authenticated encryption for Private Vault; strict filename/path sanitization on file features; bounded caches with LRU eviction and purge on Forget Device.
- No system is completely secure: protect your devices with screen locks/biometrics, keep your paired devices secure, and review paired devices periodically.

## 4. Children's privacy
Sethu is a general productivity/continuity utility and is not directed to children under 13 (or the minimum age required in your jurisdiction). Sethu does not knowingly collect personal information from anyone, including children.

## 5. International users
Because Sethu does not operate servers or collect data, there is no international transfer of your data by Sethu. Direct device-to-device traffic occurs on networks you control or choose (LAN, Tailscale, or your own relay). GitHub update downloads and Google Play/ML Kit services are provided by those companies under their policies.

## 6. Changes to this policy
If Sethu's data practices change, we will update this document and the hosted web copy, and note material changes in the release notes/changelog. The "Effective date" above shows the latest revision. Because Sethu is open source, you can inspect the code at [github.com/maker224/sethu](https://github.com/maker224/sethu).

## 7. Contact
Questions or privacy requests: open an issue at [github.com/maker224/sethu/issues](https://github.com/maker224/sethu/issues).
