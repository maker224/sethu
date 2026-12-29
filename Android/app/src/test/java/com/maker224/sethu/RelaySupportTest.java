package com.maker224.sethu;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/** Pure JVM tests for the optional cross-network relay protocol helper. */
public final class RelaySupportTest {
    @Test
    public void parsesRelayEndpoints() {
        RelaySupport.Endpoint endpoint = RelaySupport.parseEndpoint("relay://Relay.Example.com:9443/");
        assertNotNull(endpoint);
        assertEquals("Relay.Example.com", endpoint.host);
        assertEquals(9443, endpoint.port);
        assertEquals("Relay.Example.com:9443", endpoint.display());

        assertEquals(RelaySupport.DEFAULT_PORT, RelaySupport.parseEndpoint("relay.example.com").port);
        assertEquals(9443, RelaySupport.parseEndpoint("[2001:db8::1]:9443").port);
        assertEquals("2001:db8::1", RelaySupport.parseEndpoint("[2001:db8::1]:9443").host);
        assertNull(RelaySupport.parseEndpoint("bad host"));
        assertNull(RelaySupport.parseEndpoint("relay.example.com:0"));
        assertNull(RelaySupport.parseEndpoint("relay.example.com:99999"));
        assertNull(RelaySupport.parseEndpoint(""));
        assertNull(RelaySupport.parseEndpoint(null));
    }

    @Test
    public void pairKeyRoleAndPreambleAreDeterministicAndSymmetric() {
        String key1 = RelaySupport.pairKey("device-a", "device-b", "spki-a", "spki-b");
        String key2 = RelaySupport.pairKey("device-b", "device-a", "spki-b", "spki-a");
        assertEquals(key1, key2);
        assertEquals(64, key1.length());
        assertTrue(key1.matches("[0-9a-f]{64}"));
        assertNotEquals(key1, RelaySupport.pairKey("device-a", "device-c", "spki-a", "spki-c"));

        assertEquals("initiator", RelaySupport.role("device-a", "device-b"));
        assertEquals("acceptor", RelaySupport.role("device-b", "device-a"));
        assertNotEquals(RelaySupport.role("device-a", "device-b"), RelaySupport.role("device-b", "device-a"));

        String line = new String(RelaySupport.preamble(key1, "initiator"), java.nio.charset.StandardCharsets.UTF_8);
        assertEquals("SETHU-RELAY 1 " + key1 + " initiator\n", line);
    }
}
