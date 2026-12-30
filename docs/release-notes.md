# Sethu 1.1.27 — Connection Flipping Actually Fixed (macOS TLS Read Callback)

**Release date:** 2026-12-30
**Requires:** macOS 14 or newer (Apple silicon or Intel); Android 8.0+ (API 26+) for the Android companion; Windows 10/11 x64 for the Windows preview
**Version:** macOS 1.1.27 (build 29) · Android 1.1.27 (versionCode 29) · Windows 1.1.27 (build 29)

This release fixes the endless Connected / Disconnected flipping between Sethu for macOS and Android.

## Correction to 1.1.26

1.1.26 blamed Android sending 16,408-byte TLS records and capped Android plaintext records at 8 KiB. That did **not** fix the loop. Diagnostics on 1.1.26 showed Android was already sending `17 03 03 20 18` (8,216-byte ciphertext) records, yet macOS still failed with `tlsReadFailed(-50)` on every connection. The 8 KiB cap is harmless and remains, but it was not the cause.

## Actual root cause (confirmed from callback diagnostics)

macOS SecureTransport asked its read callback for a 5-byte TLS record header, then for the 8,216-byte record body. The callback called `recv()` **once** and returned `errSecSuccess` with whatever bytes had arrived. On Wi-Fi, a record arrives across multiple TCP segments — the trace was `[r5>c5][r8216>c2891]`: only 2,891 of 8,216 bytes were available on that call. SecureTransport rejects a short-success read callback with `errSecParam` (`tlsReadFailed(-50)`) and drops the link ~50–300 ms after connecting. Android then saw `Broken pipe` / `Connection reset` and reconnected, repeating forever. It was not Wi-Fi signal, pairing, relay, or the manual IP.

## Fixes

- **macOS — exact TLS record reads:** the SecureTransport read callback now loops `recv` until **every byte SecureTransport requested** has arrived before returning success. After poll readiness, `TLSChannel.readRaw` uses a timed blocking receive (1 s per `recv`, 10 s no-progress abort) inside its TLS I/O lock, then restores non-blocking mode. Short reads are never reported to SecureTransport.
- **Fragmented / slow records:** if the rest of a record takes longer than the 1 s receive timeout, the callback keeps waiting for it (tested with a 2.5 s mid-record delay). During the TLS handshake, idle sockets still return `errSSLWouldBlock` so handshake deadlines continue to work.
- **Clean shutdown:** `close()` shuts down the socket before waiting for the TLS lock, so a blocked receive wakes immediately.
- **Tests added (`FragmentedTLSReadTests`):**
  - A fragmenting TCP proxy forwards every read as a 5-byte teaser, a delay, then small chunks. A 30 KB packet and a burst of 8 packets must survive. The old 1.1.26 callback fails this test with `tlsHandshakeTimedOut` / `tlsReadFailed(-50)`; the fix passes.
  - A record delayed 2.5 s in the middle must complete and leave the link usable.
- **Live verification:** debug build with this fix connected to the real phone running 1.1.26. Logs showed one `Connected to …` and **zero** `Active link closed` / `Disconnected` entries for the entire 2 m 37 s run. The installed Release **1.1.27 (build 29)** at `/Applications/Sethu.app` then held the same phone on one TCP session for **4 m 53 s** with one `Connected to …` and zero closes.
- **Suites:** macOS **246/246**, Android **104/104**, Android lint 0 errors.

## Downloadables

- `Sethu-1.1.27-unsigned.dmg` — macOS app, ad-hoc signed, not Developer ID notarized. 3,785,431 bytes. SHA-256 `2b0912ab3c91a7f781b5476e14ae7ab05d3b0b0866ca4d38c63a340cb74779fb`
- `Sethu-1.1.27-android.apk` — Android companion, release-signed. 1,077,915 bytes. SHA-256 `72c6d720a3eb2cf0073e84db1c7b85b82fbf93f572b211a81c14624294e14f8c`
- `Sethu-1.1.27-win-x64-preview.exe` — Windows preview app (self-contained x64), built by GitHub Actions CI. 45,308,890 bytes. SHA-256 `05a418da6f6a768688f0abea7cb5fbe3d8393783c64f92d630e72d6c461a2359`
- `Sethu-Setup-1.1.27-win-x64.exe` — Windows Inno Setup installer, built by GitHub Actions CI. 40,530,209 bytes. SHA-256 `b2cb707750cdd3d97572c0ece385e10e57ffefee0da8432c67af73a5a25115bc`
- `SHA256SUMS.txt` — combined checksums for all four files; `SHA256SUMS-windows-preview.txt` for Windows files.

Verify with `shasum -a 256 -c SHA256SUMS.txt`.

## Tests

- macOS: **246/246** XCTest tests pass (including the two fragmentation regression tests and stalled-handshake timeout); Release build succeeds.
- Android: **104/104** JVM unit tests pass; release APK builds and verifies as `versionName 1.1.27`, `versionCode 29`; `:app:lintRelease` 0 errors.
- Windows: **39/39** Core tests plus preview build and installer silent install/uninstall smoke passed in tag-triggered GitHub Actions run `52669689019` (windows job success).
- Source fingerprint `bfc820ea12ae135e9179`.

## Install

1. **macOS (required for the fix):** install `Sethu-1.1.27-unsigned.dmg` (copies to `~/Downloads`/Desktop are made locally) or use the GitHub release download. Local `/Applications/Sethu.app` is installed as 1.1.27 (build 29).
2. **Android:** 1.1.26 already works with this macOS fix; 1.1.27 is available via **Settings → Check for Updates → Update Now** or `Sethu-1.1.27-android.apk` for a normal in-place update. Copies are in `~/Downloads/` and `~/Desktop/` and served at `http://192.168.0.104:8000/Sethu-1.1.27-android.apk`.
3. **Windows:** `Sethu-Setup-1.1.27-win-x64.exe` or `Sethu-1.1.27-win-x64-preview.exe`.

Open Sethu on both Mac and phone: the Mac log should show one `Connected to …` and stay connected without `Active link closed … tlsReadFailed(-50)`.

<!-- sethu-release: {"android":{"build":29,"fingerprint":"bfc820ea12ae135e9179","version":"1.1.27"},"macos":{"build":29,"fingerprint":"bfc820ea12ae135e9179","version":"1.1.27"}} -->
