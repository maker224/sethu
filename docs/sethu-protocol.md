# Sethu Protocol Reference (v8)

Sethu uses newline-delimited JSON packets over a pinned TLS 1.2 link.
Discovery uses UDP broadcast on port 1716 and mDNS/Bonjour `_sethu._udp`;
pairing uses a timestamped verification code derived from both certificates.

## Packet Envelope

```json
{"id":0,"type":"sethu.link.ping","body":{},"payloadSize":123,"payloadTransferInfo":{"port":1739}}
```

`type` matches `sethu(\.[a-z][A-Za-z0-9_]*)+`. Unknown body fields are
preserved/ignored for forward compatibility. Binary payloads use a separate
TLS side-channel advertised via `payloadSize` + `payloadTransferInfo.port`.

## Service-Namespaced Packets

- **Link:** `sethu.identity`, `sethu.pair`, `sethu.link.ping`,
  `sethu.service.state`
- **Vitals:** `sethu.vitals.battery`, `sethu.vitals.battery.request`,
  `sethu.vitals.connectivity`, `sethu.vitals.connectivity.request`,
  `sethu.bridge.metrics`
- **Clipboard:** `sethu.clipboard.sync`, `sethu.clipboard.connect`,
  `sethu.pasteboard.history`, `sethu.otp`
- **Vault:** `sethu.vault.share.request`, `sethu.vault.share.request.update`,
  `sethu.vault.sftp`, `sethu.vault.sftp.request`, `sethu.vault.sync`,
  `sethu.vault.payload.inverted`
- **Feed:** `sethu.feed.notification`, `.request`, `.reply`, `.action`,
  `sethu.feed.sms.messages`, `sethu.feed.sms.request`,
  `sethu.feed.sms.request_conversations`, `sethu.feed.sms.request_conversation`,
  `sethu.feed.sms.request_attachment`, `sethu.feed.sms.attachment_file`,
  `sethu.notification.media`
- **People:** `sethu.people.contacts.request_all_uids_timestamps`,
  `sethu.people.contacts.request_vcards_by_uid`,
  `sethu.people.contacts.response_uids_timestamps`,
  `sethu.people.contacts.response_vcards`, `sethu.people.telephony`,
  `sethu.people.telephony.request_mute`, `sethu.automation.event`
- **Studio:** `sethu.studio.mpris`, `.request`, `sethu.studio.systemvolume`,
  `.request`, `sethu.studio.mousepad.request`, `.echo`, `.keyboardstate`,
  `sethu.studio.presenter`, `sethu.studio.digitizer`, `.session`,
  `sethu.studio.runcommand`, `.request`, `.output`, `sethu.context.activeApp`,
  `sethu.runcommand.cancel`
- **Sentinel:** `sethu.sentinel.findmyphone.request`, `sethu.sentinel.lock`,
  `sethu.sentinel.lock.request`, `sethu.automation.event`
- **Handoff:** `sethu.handoff.item`, `sethu.handoff.ack`, `sethu.handoff.sync`

## Sethu Handoff

Handoff is a local-first unified inbox negotiated only when both peers
advertise the three `sethu.handoff.*` capabilities in the post-TLS identity
exchange. Standard `sethu.vault.share.request` / clipboard channels remain
untouched as fallback.

`sethu.handoff.item` carries a `HandoffItem` body (and an optional file payload
using the existing TLS side channel):

```json
{
  "id": "UUID",
  "kind": "file | screenshot | link | text",
  "createdAtMs": 1800000000000,
  "sourceDeviceId": "device-id",
  "title": "Screenshot 2026-12-28 at 10.00.00.png",
  "textContent": "optional text/link",
  "ocrText": "optional on-device OCR text",
  "attachment": {
    "filename": "Screenshot.png",
    "byteSize": 12345,
    "mimeType": "image/png",
    "checksumSHA256": "hex",
    "checksumCRC32": "hex",
    "payloadTransferInfo": {"port": 1739}
  },
  "status": "queued | transferring | delivered | consumed | failed"
}
```

- `sethu.handoff.ack` contains `id`, `status`, optional `duplicate` and optional
  `ocrText` (so a desktop OCR result can update an Android sender). A sender
  marks an item `delivered` only after this ack.
- `sethu.handoff.sync` exchanges known item ids on reconnect; it never replaces
  an explicit ack for delivery.
- Outbound items persist in a FIFO queue (`handoff-queue.json`, 0600 on macOS;
  internal app storage on Android). Disconnects revert in-flight items to
  `queued`; reconnects flush FIFO, and receivers deduplicate by `id` while still
  re-acking duplicates so retries complete.
- Manual peer-IP endpoints (including Tailscale `100.64.0.0/10`) reuse the
  existing discovery/reconnect path; no cloud relay or account is involved.

## Cross-Network Relay

Paired devices may connect through an optional self-hosted TCP relay when they
are not on the same local network. Each device connects outbound to
`relayHost:relayPort` and sends one ASCII preamble line:

```
SETHU-RELAY 1 <pairKey> <initiator|acceptor>\n
```

- `pairKey` is `SHA-256("sethu-relay-v1|" + sorted(deviceA, deviceB) + "|" +
  sorted(spkiA_b64, spkiB_b64))`, making the room opaque to the relay.
- Role is deterministic: the lexicographically smaller device ID is
  `initiator` (pre-TLS sender / TLS server), the other is `acceptor` (pre-TLS
  receiver / TLS client).
- The relay splices the two TCP streams byte-for-byte; the normal Sethu
  pre-TLS identity line, mutual TLS 1.2 handshake, pinned certificates and
  post-TLS identity exchange run unchanged end-to-end. The relay never sees
  plaintext or private keys.
- Relay endpoint is configured under Settings → Remote Sync (`host:port`,
  default port `9443`); reference server: `scripts/sethu-relay.py`.
- Pairing itself still requires an initial local/Tailscale/manual-IP link;
  after pairing, remote reconnects use the relay automatically with backoff.

## Capability Negotiation

Post-TLS identity packets advertise `incomingCapabilities` and
`outgoingCapabilities`. Senders check the peer's advertised incoming set before
sending optional or richer service channels. `sethu.service.state` exchanges
the eight-service directory after pairing; service resolution reports
`Sethu native`, `Compatible`, `Disabled` or `Unavailable`.

## Security & Limits

- TLS mutual authentication with self-signed RSA-2048 certificates (`CN=deviceId`)
  and TOFU/pinning during pairing.
- Unpaired links accept only `sethu.identity` and `sethu.pair` exchange.
- File prefixes are sanitized against path traversal; payload sizes are bounded;
  media thumbnails are validated JPEG/PNG up to 256 KiB; feed history is capped
  at 200 items, replies at 40 per notification and thumbnails at 48 items / 6 MiB
  with LRU eviction and purge on forget/clear.
