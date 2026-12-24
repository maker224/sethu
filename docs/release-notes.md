# Sethu 1.1.17 — Release Notes

**Release date:** 2026-12-24
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion
**Version:** macOS 1.1.17 (build 19) · Android 1.1.17 (versionCode 19)

This release fixes Android → Mac file sending (Mac previously reported
`tlsReadFailed(-50)`), makes Android report the real send result instead of a
false “completed”, and verifies back-to-back Mac → Android file transfers.

## Downloadables

- `Sethu-1.1.17-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID
  notarized. 2,608,053 bytes. SHA-256
  `599332820be175ebac983e887061c0bfd64c494dd4da22ce992efe1822938083`
- `Sethu-1.1.17-android.apk` — Android companion, debug-signed for sideloading
  (APK Signature Scheme v2, same signing key as previous releases). 953,755 bytes.
  SHA-256
  `7721f95adda0aae33b84acf0fbf2d9c274351687b78f2eddfcd96597fa93595f`
- `SHA256SUMS.txt` — combined checksums for both files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Highlights since 1.1.16

### Android → Mac file send fixed (inverted payload role)

- The standard payload roles are sender = TLS server / receiver = TLS client.
  Older Android TLS stacks emit data that macOS SecureTransport's **client**
  read rejects with `errSecParam (-50)` (`tlsReadFailed(-50)`), which is why
  Android → Mac transfers failed while Mac → Android worked.
- Sethu now advertises a custom capability (`kdeconnect.sethu.payload.inverted`).
  When both ends support it, Android keeps listening on the advertised TCP port
  but takes the **TLS client** role while the Mac takes the **TLS server** role
  — the same role pairing already proven by the main connection on the phone.
  Both transfer directions now use Mac = TLS server / Android = TLS client.
- Third-party/older peers that do not advertise the capability still use the
  standard KDE Connect payload roles.
- Android sender now reads the file in 16KB chunks for standard TLS record
  sizes.

### Honest Android send status

- `sendFilePayload` now returns the actual failure reason; `sendShareFile` was
  ignoring it and recording every attempt as `completed`. It now records
  `completed` only on success and shows `failed: <reason>` for handshake,
  connect, payload or file errors.
- No-connection / share-not-advertised failures are recorded too.

### Back-to-back Mac → Android transfers verified

- Emulator end-to-end with the exact filenames and sizes from the report
  (`893662_893662.pdf`, 58,843 bytes, then
  `N.SKYHandMadeDoors2024_page-0048_…webp`, 381,912 bytes): both were saved to
  Sethu Downloads, recorded `completed`, and both appeared in the Transfer UI.
- Retains 1.1.15/1.1.16 improvements: destination fallback chain, connect
  retries, 60s read timeout, decoupled history save, legacy failed-row cleanup
  and exact failure reasons.

### Included from earlier releases

- Android Transfer page lists received files with filename, size, timestamp,
  sender and **Open**; transfer history persists across restarts.
- macOS persists finished transfers in `share-transfers.json` (0600), shows
  timestamps and **Open** + **Reveal** for sent and received files.
- 10 themes on both platforms: System, Light, Dark, Glass, Midnight, Ocean,
  Sunset, Forest, Aurora, Rose.
- macOS frosted transparent titlebar scrim; Android floating compact frosted
  header card; macOS stale-session deduplication; Android redesign with bottom
  navigation, Contacts permission flow, and in-app Update Now on both platforms.

## Tests

- macOS: **177/177** unit tests pass.
- Android: **53/53** JVM unit tests pass; release APK builds/signs/verifies.
- Emulator Android app → Swift Mac receiver: 216,243-byte image sent through the
  real Android file picker, received with the new `macServer` role and recorded
  `completed`.
- Emulator Mac → Android sequential test: two files (58,843 B + 381,912 B)
  saved, recorded and visible in UI.
- Artifacts verified: DMG Info.plist 1.1.17 build 19, fingerprint
  `63689acca38803571315`, codesign OK, checksums OK; APK versionName 1.1.17,
  versionCode 19, BuildConfig fingerprint `63689acca38803571315`, checksum OK.

## Install both sides

**Important:** the Android → Mac role fix needs **both** sides on 1.1.17.

1. macOS: **Settings → Check for Updates → Update Now** (or open
   `Sethu-1.1.17-unsigned.dmg`, drag Sethu to Applications).
2. Android: **Check for Updates → Update Now** (or open
   `Sethu-1.1.17-android.apk`).
3. Reconnect once if the status still shows the previous connection, then send
   files in either direction.

## Known limitations

- If an Android failure reason reads `No space left on device`, free storage
  on the phone and resend.
- Opening a received file on Android depends on an installed viewer app for that
  file type; unknown types show the system chooser.
- Android app themes apply to Sethu's own interface; system dialogs follow the
  Android system theme.
- Android Contacts sync asks for READ_CONTACTS and uses the system permission
  dialog; Android cannot grant contacts access silently.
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

<!-- sethu-release: {"android":{"build":19,"fingerprint":"63689acca38803571315","version":"1.1.17"},"macos":{"build":19,"fingerprint":"63689acca38803571315","version":"1.1.17"}} -->
