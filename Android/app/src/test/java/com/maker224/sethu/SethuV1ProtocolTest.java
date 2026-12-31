package com.maker224.sethu;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import java.util.HashSet;

import org.json.JSONObject;
import org.junit.Test;

public final class SethuV1ProtocolTest {
    @Test
    public void protocolV1IsSelfOwnedAndCapabilitiesAreAdditive() throws Exception {
        assertEquals("sethu.v1", SethuProtocolV1.IDENTIFIER);
        assertEquals("_sethu._tcp", SethuProtocolV1.MDNS_SERVICE);
        assertTrue(SethuProtocolV1.ALL_CAPABILITIES.contains(SethuProtocolV1.BROWSER_HANDOFF));
        assertTrue(new HashSet<>(SethuProtocolV1.ALL_CAPABILITIES).size() == SethuProtocolV1.ALL_CAPABILITIES.size());
        assertTrue(SethuProtocolV1.peerSupports(SethuProtocolV1.BROWSER_HANDOFF,
                new HashSet<>(java.util.Arrays.asList("sethu.browser.handoff"))));
        assertFalse(SethuProtocolV1.peerSupports(SethuProtocolV1.TUNNEL_REQUEST,
                new HashSet<>(java.util.Arrays.asList("sethu.browser.handoff"))));
        NetworkPacket packet = new NetworkPacket(1L, NetworkPacket.TYPE_BROWSER_HANDOFF,
                new JSONObject().put("url", "https://example.com"));
        assertTrue(NetworkPacket.parse(packet.encodeLine().trim()).type.equals("sethu.browser.handoff"));
    }

    @Test
    public void legacyCompatIsIsolatedToKdeconnectLockOnly() throws Exception {
        assertEquals(true, LegacyCompatAdapter.isLegacyType("kdeconnect.lock"));
        assertEquals(true, LegacyCompatAdapter.isLegacyType("kdeconnect.lock.request"));
        assertEquals(false, LegacyCompatAdapter.isLegacyType("kdeconnect.other"));
        JSONObject lock = new JSONObject().put("setLocked", true);
        assertEquals(true, LegacyCompatAdapter.isLockRequest("kdeconnect.lock.request", lock));
        assertEquals(false, LegacyCompatAdapter.isLockRequest("kdeconnect.lock", lock));
        NetworkPacket parsed = NetworkPacket.parse("{\"id\":2,\"type\":\"kdeconnect.lock.request\",\"body\":{\"setLocked\":true}}");
        assertEquals("kdeconnect.lock.request", parsed.type);
    }

    @Test
    public void browserHandoffValidatesUrlsAndClampsTitleAndScroll() {
        BrowserHandoffSupport ok = BrowserHandoffSupport.parse(" https://example.com/page ", " Example ", 42.5);
        assertNotNull(ok);
        assertEquals("https://example.com/page", ok.url);
        assertEquals("Example", ok.title);
        assertEquals(42.5, ok.scroll, 0.01);
        assertNull(BrowserHandoffSupport.parse("javascript:alert(1)", "x", 0));
        assertNull(BrowserHandoffSupport.parse("https://", "", 0));
        assertNull(BrowserHandoffSupport.parse(null, "", 0));
        BrowserHandoffSupport negative = BrowserHandoffSupport.parse("http://localhost:3000", "x", -5);
        assertEquals(0.0, negative.scroll, 0.001);
        String huge = new String(new char[260]).replace('\0', 'a');
        assertEquals(200, BrowserHandoffSupport.parse("https://example.com", huge, 0).title.length());
    }
}
