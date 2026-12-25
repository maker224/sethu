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
