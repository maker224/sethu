package com.maker224.sethu;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import org.junit.Test;

import java.nio.charset.StandardCharsets;

/** JVM unit tests for the Android protocol primitives. */
public final class ProtocolUnitTest {
    @Test
    public void pairingCodeOrdersKeysLargerFirstAndUsesTimestamp() throws Exception {
        byte[] a = new byte[] { 1, 2, 3 };
        byte[] b = new byte[] { 4, 5 };
        // Larger key first ([4,5] > [1,2,3]), then decimal timestamp.
        assertEquals("02A5AF35", SethuCrypto.pairingCode(a, b, 1700000000L));
        assertEquals("02A5AF35", SethuCrypto.pairingCode(b, a, 1700000000L));
    }

    @Test
    public void pairingCodeHandlesUnsignedByteComparison() throws Exception {
        byte[] a = new byte[] { (byte) 0x80, 0x01 };
        byte[] b = new byte[] { 0x7F, (byte) 0xFF };
        // Unsigned 0x80... is larger than 0x7F...
        String expected = SethuCrypto.pairingCode(a, b, 1234567890L);
        assertEquals("8649933B", expected);
        assertEquals(expected, SethuCrypto.pairingCode(b, a, 1234567890L));
    }

    @Test
    public void manualHostValidationNormalizesAndRejectsBadInput() {
        assertEquals("192.168.1.50", SethuCore.normalizeManualHost(" 192.168.1.50 "));
        assertEquals("192.168.1.50", SethuCore.normalizeManualHost("192.168.1.50:1716"));
        assertEquals("192.168.1.50:1800", SethuCore.normalizeManualHost("192.168.1.50:1800"));
        assertEquals("fe80::1", SethuCore.normalizeManualHost("[fe80::1]"));
        assertEquals("[fe80::1]:1800", SethuCore.normalizeManualHost("[fe80::1]:1800"));
        assertEquals("fe80::1", SethuCore.normalizeManualHost("fe80::1"));
        assertEquals("my-mac.local", SethuCore.normalizeManualHost("my-mac.local"));
        for (String bad : new String[] {
                null, "", "   ", "two words", "host/path", "user@host",
                "host:0", "host:65536", "host:abc", "host:", "[fe80::1",
                "-badhost", "bad_host"
        }) {
            assertNull("expected invalid manual host: " + bad, SethuCore.normalizeManualHost(bad));
        }
    }

    @Test
    public void deviceIdentitySanitizesNamesAndValidatesDeviceIds() {
        assertEquals("My Pixel 8", DeviceIdentity.sanitizeName("  My, Pixel: 8!! "));
        String longName = DeviceIdentity.sanitizeName("1234567890123456789012345678901234567890");
        assertEquals(32, longName.length());
        assertEquals("Sethu Android", DeviceIdentity.sanitizeName("!!!"));
        assertTrue(SethuCore.isValidDeviceId("0123456789abcdef0123456789abcdef"));
        assertTrue(SethuCore.isValidDeviceId("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-"));
        assertFalse(SethuCore.isValidDeviceId("too-short"));
        assertFalse(SethuCore.isValidDeviceId("0123456789abcdef0123456789abcdef!"));
        assertFalse(SethuCore.isValidDeviceId("0123456789abcdef0123456789abcde "));
        assertFalse(SethuCore.isValidDeviceId(""));
    }

    @Test
    public void networkPacketRoundTripsBodyAndPayloadMetadata() throws Exception {
        JSONObject body = new JSONObject();
        body.put("pair", true);
        body.put("timestamp", 1700000000L);
        body.put("note", "héllo\nworld");
        NetworkPacket packet = new NetworkPacket(42L, NetworkPacket.TYPE_PAIR, body);
        packet.payloadSize = 12345L;
        packet.payloadTransferInfo = new JSONObject().put("port", 1739);
        String line = packet.encodeLine();
        assertTrue(line.endsWith("\n"));
        NetworkPacket decoded = NetworkPacket.parse(line.trim());
        assertEquals(42L, decoded.id);
        assertEquals(NetworkPacket.TYPE_PAIR, decoded.type);
        assertTrue(decoded.body.getBoolean("pair"));
        assertEquals(1700000000L, decoded.body.getLong("timestamp"));
        assertEquals("héllo\nworld", decoded.body.getString("note"));
        assertEquals(Long.valueOf(12345L), decoded.payloadSize);
        assertEquals(1739, decoded.payloadTransferInfo.getInt("port"));
    }

    @Test
    public void networkPacketRejectsMalformedOrUnexpectedTypes() {
        for (String bad : new String[] {
                "not json",
                "{\"id\":1}",
                "{\"id\":1,\"type\":\"evil.packet\",\"body\":{}}",
                "{\"id\":1,\"type\":\"sethu.pair.PAIR\",\"body\":{}}",
                "{\"id\":1,\"type\":\"sethu..pair\",\"body\":{}}",
                "{\"id\":1,\"type\":\"kdeconnect.other\",\"body\":{}}"
        }) {
            try {
                NetworkPacket.parse(bad);
                fail("expected rejection for: " + bad);
            } catch (JSONException expected) {
                // expected
            }
        }
    }

    @Test
    public void networkPacketAcceptsLegacyLockRequestFallback() throws Exception {
        JSONObject body = new JSONObject();
        body.put("setLocked", true);
        NetworkPacket packet = new NetworkPacket(7L, NetworkPacket.TYPE_LEGACY_LOCK_REQUEST, body);
        NetworkPacket decoded = NetworkPacket.parse(packet.encodeLine().trim());
        assertEquals(NetworkPacket.TYPE_LEGACY_LOCK_REQUEST, decoded.type);
        assertTrue(decoded.body.getBoolean("setLocked"));
        NetworkPacket state = NetworkPacket.parse("{\"id\":8,\"type\":\"kdeconnect.lock\",\"body\":{}}");
        assertEquals(NetworkPacket.TYPE_LEGACY_LOCK, state.type);
    }

    @Test
    public void identityAndPairPacketsUseProtocolVersion8Fields() throws Exception {
        DeviceIdentity identity = new DeviceIdentity(
                "0123456789abcdef0123456789abcdef", "Sethu Phone", 1716);
        NetworkPacket broadcast = identity.broadcastIdentityPacket();
        assertEquals(NetworkPacket.TYPE_IDENTITY, broadcast.type);
        assertEquals(DeviceIdentity.PROTOCOL_VERSION, broadcast.body.getInt("protocolVersion"));
        assertEquals("Sethu Phone", broadcast.body.getString("deviceName"));
        assertEquals("phone", broadcast.body.getString("deviceType"));
        assertEquals(1716, broadcast.body.getInt("tcpPort"));
        JSONArray incoming = broadcast.body.getJSONArray("incomingCapabilities");
        assertTrue(incoming.length() > 0);

        NetworkPacket pre = identity.targetedIdentityPacket(
                "fedcba9876543210fedcba9876543210", 8);
        assertEquals("fedcba9876543210fedcba9876543210", pre.body.getString("targetDeviceId"));
        assertEquals(8, pre.body.getInt("targetProtocolVersion"));
        assertFalse(pre.body.has("tcpPort"));

        JSONObject postBody = new JSONObject(broadcast.encodeLine().trim()).getJSONObject("body");
        DeviceIdentity parsed = DeviceIdentity.parsePostTls(postBody);
        assertEquals("0123456789abcdef0123456789abcdef", parsed.deviceId);
        assertEquals("Sethu Phone", parsed.deviceName);
        assertEquals("phone", parsed.deviceType);
        assertEquals(DeviceIdentity.PROTOCOL_VERSION, parsed.protocolVersion);
    }

    @Test
    public void sanitizedNameHasNoNewlinesOrControlCharacters() {
        String cleaned = DeviceIdentity.sanitizeName("Line1\nLine2\tTabbed");
        assertNotNull(cleaned);
        assertFalse(cleaned.contains("\n"));
        assertFalse(cleaned.contains("\t"));
        assertTrue(cleaned.length() > 0);
    }

    @Test
    public void packetBodyDefaultsToEmptyObjectAndEncodesNewlineTerminatedUtf8() throws Exception {
        NetworkPacket packet = NetworkPacket.parse("{\"id\":7,\"type\":\"sethu.link.ping\"}");
        assertEquals(7L, packet.id);
        assertNotNull(packet.body);
        assertEquals(0, packet.body.length());
        String line = packet.encodeLine();
        assertTrue(line.endsWith("\n"));
        JSONObject reparsed = new JSONObject(line.trim());
        assertEquals("sethu.link.ping", reparsed.getString("type"));
        assertEquals(7L, reparsed.getLong("id"));
    }
}
