# Sethu — Google Play Store Listing & Declarations Kit

**Package:** `com.maker224.sethu`  
**Current public launch version:** `1.0.0` (versionCode `40`) — from `version.json`  
**Privacy policy URL:** `https://maker224.github.io/sethu/privacy/` (deployed from `website/` by `.github/workflows/pages.yml`)  
**Privacy policy source:** [`PRIVACY_POLICY.md`](../PRIVACY_POLICY.md) · [`website/` privacy route](../website/src/pages/PrivacyPage.tsx)  
**Support / contact:** `https://github.com/maker224/sethu/issues`

---

## 1. Store listing copy (ready to paste)

### App title (max 30 characters)
```
Sethu – Local Continuity
```
**24 characters.**

### Short description (max 80 characters)
```
Local-first bridge for files, clipboard, notifications, camera & remote.
```
**72 characters.**

### Full description (max 4,000 characters)
```
Sethu is a private, local-first continuity suite that connects your own Android phone with your Mac or Windows PC directly — no cloud account, no telemetry, no ads and no third-party data sharing.

Your devices talk directly over your local Wi-Fi/LAN, or over an optional Tailscale network or self-hosted Sethu relay you control. Pairing uses a verification code and pins each device's certificate; all device traffic is protected by mutually authenticated TLS 1.2. Sethu speaks its own open Sethu Native Protocol (sethu.v1).

WHAT YOU CAN DO

• Spatial Bridge — see link health, latency, battery and throughput at a glance, with Context Rules (DND mirroring, Call Auto-Mute, Step Away Lock, LAN-drop auto-lock).
• Smart Pasteboard & OTP HUD — sync text and links with a 20-item timeline, detect verification codes and auto-clear them after 60 seconds.
• Adaptive Studio Remote — your phone becomes a trackpad, media remote, presenter clicker or Action Deck for your desktop, morphing automatically to the app you are using.
• Live Drop & Vault — send files, folders, text and links with resumable payloads, checksums, progress graphs and previews; browse your shared folder over SFTP.
• Grouped Focus Feed — app-grouped notifications with inline media previews, quick replies, dismiss sync, search and per-app silence.
• Guest Drop — let nearby guests without Sethu send or receive files through a temporary one-tap local web page with a QR code (auto-stops after 15 minutes idle).
• Localhost Tunnel — preview a localhost dev port on your phone without USB cables or third-party tunnels.
• Live Browser Tab Handoff — push an http(s) page from desktop to phone or phone to desktop with a floating "Continue" pill.
• Instant Document Scanner — multi-page camera capture with crop/deskew, on-device OCR and a searchable PDF sent straight to your desktop.
• Locked Private Vault — AES-256-GCM encrypted, biometric-gated storage for IDs and recovery keys, excluded from Guest Drop and SFTP, with automatic locking.
• Phone Biometric Approval — approve sensitive desktop actions with a fingerprint/face tap on your phone.
• Continuity Studio — Continuity Camera preview and controls, Universal Cursor & Keyboard (floating Android pointer with instant Stop and Esc×3 failsafe), proximity controls and Wireless Audio Bridge controls.

PRIVACY BY DESIGN

• Zero cloud / zero telemetry: no developer servers, no analytics, no ad SDKs, no data brokers.
• Permissions are optional and explained in-app: Notification Access, SMS/Call Log/Contacts, Accessibility Service, Camera/Microphone and Files access are only used for the features you choose.
• Local controls: stop any active stream instantly, use Forget Device to purge paired-device data, and review the full policy at https://maker224.github.io/sethu/privacy/

Companion desktop apps for macOS and Windows are available from GitHub Releases. Requires Android 8.0+; some features depend on device permissions, Google Play services for document scanning, and the capabilities of the paired desktop version.
```
**3,053 characters.**

### Category / contact / listing fields
| Field | Suggested value |
|---|---|
| App category | Tools (or Productivity) |
| Tags | Continuity, File transfer, Remote, Productivity, Privacy |
| Contact email | Use the maintainer email on the Play Console account; public support via `https://github.com/maker224/sethu/issues` |
| Privacy policy URL | `https://maker224.github.io/sethu/privacy/` |
| Website | `https://maker224.github.io/sethu/` |
| Content rating questionnaire | No ads, no user-generated content, no violence/sexual content, no gambling, no location sharing, no data collection |
| Ads declaration | **No ads** |
| Target audience | 13+ / general productivity (not designed for children) |
| App access | All features work without an account; pairing requires a companion desktop app |

### What's new (release notes for Play Console, max 500 chars)
```
Sethu 1.0.0 public launch: local-first continuity with Spatial Bridge, Smart Pasteboard & OTP HUD, Adaptive Studio Remote, Live Drop & Vault, Grouped Focus Feed, Guest Drop, Localhost Tunnel, Browser Handoff, Document Scanner, Private Vault, Phone Biometric Approval and Continuity Studio. Zero cloud, zero telemetry, pinned TLS 1.2. Privacy policy: https://maker224.github.io/sethu/privacy/
```

### Graphic asset checklist
- App icon: 512×512 PNG (use `Resources/Assets.xcassets/AppIcon.appiconset` export / Android adaptive icon).
- Feature graphic: 1024×500 PNG/JPG (Sethu brand mark + “Local-first continuity”).
- Phone screenshots: 4–8 (Bridge, Drop/Vault, Remote, Focus Feed, Guest Drop QR, Scanner/Vault).
- 7-inch / 10-inch tablet screenshots: optional but recommended (the Android UI is responsive and uses `sw600dp` resources).

---

## 2. Google Play Console — Data Safety form answers

These answers match the shipped code: Sethu has no analytics/ads/telemetry SDK, no developer backend, and no account system.

| Data Safety question | Answer |
|---|---|
| Does your app collect or share any of the required user data types? | **No** |
| Is all of the user data collected by your app encrypted in transit? | **Yes** — device links use mutually authenticated TLS 1.2 with pinned certificates (user-configured self-hosted relay forwards encrypted bytes only) |
| Do you provide a way for users to request that their data be deleted? | **Yes** — in-app **Forget Device** / **Clear Feed** and uninstall/clear storage; no server-side data exists |

### Data types (all “No”)
| Data type | Collected | Shared | Notes |
|---|---|---|---|
| Location (approximate/precise) | No | No | No location permission requested |
| Personal info (name, email, address, phone, race, political, etc.) | No | No | Contacts are processed on-device only for caller ID; not uploaded to Sethu |
| Financial info | No | No | No payments or financial data |
| Health & fitness | No | No | — |
| Messages (SMS/MMS/email) | No | No | SMS is read/sent locally and synced directly to the user's paired device over pinned TLS; no developer server |
| Photos & videos | No | No | Camera frames/document pages processed locally and sent only to the paired device |
| Audio files / voice or sound recordings | No | No | Microphone features are local/paired-device-only when enabled; no server upload |
| Files & docs | No | No | Files/Qr pages stay local or go directly to the user's paired device |
| Calendar / Contacts | No | No | Contacts used on-device for caller ID; never sent to Sethu |
| App activity / search history | No | No | No analytics or usage tracking |
| Web browsing history | No | No | Browser tab handoff transmits only the URL you explicitly choose to your paired device |
| App info & performance / crash logs | No | No | No crash reporting SDK |
| Device or other IDs | No | No | No advertising ID/analytics ID collected; paired device IDs are generated locally and never sent to Sethu |
| Diagnostics | No | No | Local activity log only; not uploaded |

### Play Console notes for reviewers
- **Local-only processing:** Notifications, SMS, call logs, contacts, files, clipboard, camera frames and OCR text are processed on-device and/or exchanged directly with the user's own paired desktop over pinned TLS. Under Play's Data Safety definition this is not collection or sharing by the developer.
- **Optional network endpoints:** GitHub Releases for update checks/downloads and Google Play services/ML Kit for the document scanner component; no user data is sent in those requests.
- **No ads / no tracking.** `AndroidManifest.xml` declares no advertising or analytics SDKs.

---

## 3. Permissions declarations (ready to paste)

### A. AccessibilityService API declaration
**Why Sethu needs AccessibilityService:** Sethu uses Android's AccessibilityService for two user-facing, opt-in continuity features:
1. **Remote lock / Step Away:** perform `GLOBAL_ACTION_LOCK_SCREEN` when the user taps Lock Device or Step Away on their paired Mac/Windows PC.
2. **Universal Cursor & Keyboard:** show a floating pointer overlay and inject pointer gestures and text sent from the user's paired desktop while the user explicitly hands off the cursor to the phone.

**What Sethu does NOT do:** It does not retrieve window content (`canRetrieveWindowContent="false"`), does not scrape screen text, does not log keystrokes or passwords, does not perform automated ad clicks or fraud, and does not send accessibility data to any server. The service runs only while enabled by the user; a persistent overlay/notification indicator and one-tap Stop are shown while cursor control is active; desktop failsafes (`Esc` × 3 or `Ctrl+Alt+Esc`) release control immediately.

**In-app prominent disclosure copy:**
> **Sethu Accessibility Service** — allows Sethu to lock your screen when requested by your paired computer and to show a controllable cursor overlay while you explicitly hand off your desktop cursor to this phone. Sethu does not read screen content or transmit accessibility data to any server. You can turn this off at any time in Android Settings → Accessibility → Sethu.

**Play Console declaration form summary:** Core functionality = remote screen lock and user-initiated pointer/keyboard continuity between the user's own devices. Not used for accessibility assistance to users with disabilities, not used for automated actions, fraud, or data collection.

### B. SMS & Call Log permissions declaration
**Core functionality:** Sethu mirrors SMS conversations and call activity from the phone to the user's paired Mac/Windows PC and lets the user reply to SMS and reject/answer/mute calls from that paired device. It also detects incoming call state so the optional Call Auto-Mute Context Rule can pause/mute the desktop during calls. Caller ID matches numbers in Contacts.

**Data handling:** SMS/Call Log/Contacts data is accessed only after the user grants runtime permissions on the phone, is transmitted only to the user's explicitly paired device over mutually authenticated pinned TLS, is stored only in local caches, and is never sent to Sethu or third parties. **Forget Device** purges cached messages/call data.

**In-app prominent disclosure copy:**
> **Sethu SMS, Call Log & Contacts access** — lets you see and reply to text messages and calls from your paired computer, show caller ID, and optionally mute your computer during calls. Messages, call logs and contacts stay on your phone and your paired device over an encrypted local link; Sethu has no cloud servers and never shares them with third parties.

**Play policy note:** SMS permissions are subject to Google Play's SMS/Call Log policy. Sethu is not a default SMS replacement in the current build; if Play review requires the default-SMS-handler role or another approved exception, either declare the default-SMS use case or ship a Play build without `READ_SMS`/`SEND_SMS` and rely on notifications/share sheet. Keep the declaration above in the Play Console permissions form and link this section in the review notes.

### C. MANAGE_EXTERNAL_STORAGE (All files access) declaration
**Core functionality:** Sethu's core file-continuity features — Live Drop & Vault, SFTP sharing of a user-selected folder, saving received files to Downloads, and opening/saving scanned documents — require access to user-chosen files outside app-specific storage. `MANAGE_EXTERNAL_STORAGE` enables browsing/sharing the folder the user chooses over SFTP and moving files between the phone and paired desktop.

**Data handling:** Sethu reads/writes only files the user explicitly chooses or shares; it does not scan, index, analyze, upload or sell file contents. Private Vault files live in app-private encrypted storage and are excluded from SFTP and Guest Drop.

**In-app disclosure copy:**
> **Sethu Files access** — allows Sethu to share the folder you choose over SFTP and send or receive files between your phone and your paired computer. Sethu does not scan, upload or sell your files. You can revoke this permission in Android Settings → Apps → Sethu → Permissions.

**Alternative review note:** If Play rejects the All files declaration, replace SFTP full-folder browsing with SAF tree-picker access for a user-chosen directory; the app already gates SFTP behind an explicit permission step and falls back to app Downloads.

### D. Other Android permissions (short justification)
| Permission | Justification |
|---|---|
| `POST_NOTIFICATIONS` | Foreground sync status, received-file notices, OTP HUD and Find Phone ring alerts |
| `CAMERA` | Document Scanner capture and Continuity Camera preview when user starts those features |
| `RECORD_AUDIO` (when audio features are enabled) | Continuity Camera/Wireless Audio Bridge microphone capture; local/paired-only |
| `USE_BIOMETRIC` / `USE_FINGERPRINT` | Unlock Private Vault and approve desktop actions locally |
| `INTERNET`, `ACCESS_NETWORK_STATE`, `ACCESS_WIFI_STATE`, `CHANGE_WIFI_MULTICAST_STATE` | Direct LAN discovery/connection to paired devices (no cloud) |
| `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_CONNECTED_DEVICE`, `WAKE_LOCK` | Persistent encrypted link and streaming while active |
| `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` | Optional background sync reliability; user-initiated from Settings |
| `REQUEST_INSTALL_PACKAGES` | Optional SHA-256-verified in-app APK self-update; never automatic |
| `READ_PHONE_STATE`, `READ_CALL_LOG`, `READ_CONTACTS`, `READ_SMS`, `SEND_SMS` | SMS/call mirroring, Call Auto-Mute and caller ID as declared above |
| `MANAGE_EXTERNAL_STORAGE`, legacy storage | Live Drop, Vault, SFTP and Downloads as declared above |

---

## 4. 30-second reviewer demo video checklist

Record on an emulator/device + paired desktop (or two Android devices) with the privacy policy and permission disclosures visible.

| Time | Show | Narration / proof point |
|---|---|---|
| 0:00–0:04 | Launch Sethu, open **Bridge** | Local-first UI, no account/login, no ads |
| 0:04–0:08 | Pair with desktop using the 6-digit code; show pinned certificate pairing | No cloud account; direct local link |
| 0:08–0:12 | Notification Access toggle → Focus Feed and OTP HUD | Permission disclosure visible before enabling; notifications mirrored locally; OTP auto-clear |
| 0:12–0:17 | SMS/Call Log/Contacts permission prompts → show conversation/caller ID on desktop | Runtime prompts shown; declare SMS/Call Log purpose; data sent only to paired device |
| 0:17–0:22 | Android Settings → Accessibility → enable Sethu → tap **Stop**/Lock Device and show floating cursor overlay then Stop | Accessibility disclosure shown; overlay indicator visible; no screen scraping; Stop works |
| 0:22–0:26 | Drop a file to desktop; open Private Vault, unlock with biometrics, show entries and **Lock Now** | Files go directly to paired device; vault encrypted/biometric; no ads/analytics |
| 0:26–0:30 | Camera permission → open scanner/camera preview → tap **Stop**; show **Forget Device** purge | Camera indicator + Stop button; Forget Device removes paired data |
| Throughout | Never show analytics/ads or unknown network endpoints; show `github.com/maker224/sethu` privacy policy page | Confirms zero telemetry/local-first architecture |

---

## 5. Pre-submission checklist
- [ ] Privacy policy URL returns HTTP 200 (`https://maker224.github.io/sethu/privacy/`, deployed by `.github/workflows/pages.yml`).
- [ ] Upload signed `Sethu-1.0.0-android.aab` to Play Console (internal testing first).
- [ ] Complete Data Safety form with the answers above.
- [ ] Complete App Content → AccessibilityService API declaration, SMS/Call Log permissions declaration, All files access declaration.
- [ ] Add demo video URL + reviewer instructions referencing this file.
- [ ] Upload store listing assets and content rating questionnaire.
- [ ] Verify Play Console pre-launch report on at least one Android 8.0 and one Android 14+ device.
