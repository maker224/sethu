package com.maker224.sethu;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.json.JSONObject;
import org.junit.Test;

public final class GuestDropTunnelTest {
    @Test
    public void guestDropTokensValidateAndAreRandom() {
        String a = GuestDropSupport.generateToken();
        String b = GuestDropSupport.generateToken();
        assertEquals(32, a.length());
        assertFalse(a.equals(b));
        assertTrue(GuestDropSupport.isValidToken(a, a));
        assertFalse(GuestDropSupport.isValidToken(a, b));
        assertFalse(GuestDropSupport.isValidToken(a, null));
        assertFalse(GuestDropSupport.isValidToken(a, a.substring(1)));
    }

    @Test
    public void guestDropRejectsPathTraversalAndUnsafeNames() {
        assertEquals("photo.jpg", GuestDropSupport.sanitizeFilename(" photo.jpg "));
        assertEquals("Sethu notes 2026.pdf", GuestDropSupport.sanitizeFilename("Sethu notes 2026.pdf"));
        assertNull(GuestDropSupport.sanitizeFilename("../secret.txt"));
        assertNull(GuestDropSupport.sanitizeFilename("..\\secret.txt"));
        assertNull(GuestDropSupport.sanitizeFilename("/etc/passwd"));
        assertNull(GuestDropSupport.sanitizeFilename("C:\\Windows\\win.ini"));
        assertNull(GuestDropSupport.sanitizeFilename("."));
        assertNull(GuestDropSupport.sanitizeFilename(".hidden"));
        assertNull(GuestDropSupport.sanitizeFilename("bad\u0000name"));
        String longName = new String(new char[200]).replace('\0', 'a');
        assertNull(GuestDropSupport.sanitizeFilename(longName));
    }

    @Test
    public void guestDropIdleTimeoutAutoShutdownPolicy() {
        long start = 1_000_000L;
        assertFalse(GuestDropSupport.isExpired(start, start, GuestDropSupport.IDLE_TIMEOUT_MS));
        assertFalse(GuestDropSupport.isExpired(start, start + GuestDropSupport.IDLE_TIMEOUT_MS - 1, GuestDropSupport.IDLE_TIMEOUT_MS));
        assertTrue(GuestDropSupport.isExpired(start, start + GuestDropSupport.IDLE_TIMEOUT_MS, GuestDropSupport.IDLE_TIMEOUT_MS));
        assertTrue(GuestDropSupport.isExpired(start, start + 10, 5));
        assertTrue(GuestDropSupport.isExpired(0, start, GuestDropSupport.IDLE_TIMEOUT_MS));
    }

    @Test
    public void tunnelAnnouncementStateSyncsAndTearsDown() throws Exception {
        TunnelSupport.State current = new TunnelSupport.State();
        JSONObject announce = new JSONObject()
                .put("tunnelId", "t1").put("label", "Sethu Web").put("port", 5173)
                .put("url", "http://192.168.0.104:54321/?t=abc").put("active", true);
        current = TunnelSupport.applyAnnouncement(current, announce);
        assertTrue(current.active);
        assertEquals("t1", current.id);
        assertEquals(5173, current.port);
        assertEquals("Sethu Web", current.label);
        assertTrue(current.url.startsWith("http://192.168.0.104:54321/"));

        // A stale teardown for another tunnel id must not clear the active one.
        TunnelSupport.State stale = TunnelSupport.applyAnnouncement(current,
                new JSONObject().put("tunnelId", "other").put("active", false));
        assertTrue(stale.active);
        assertEquals("t1", stale.id);

        TunnelSupport.State stopped = TunnelSupport.applyAnnouncement(current,
                new JSONObject().put("tunnelId", "t1").put("active", false));
        assertFalse(stopped.active);
        assertEquals("", stopped.url);

        // Invalid / unsupported announcements degrade cleanly.
        assertFalse(TunnelSupport.applyAnnouncement(new TunnelSupport.State(),
                new JSONObject().put("tunnelId", "bad").put("port", 3000)
                        .put("url", "javascript:alert(1)").put("active", true)).active);
        assertFalse(TunnelSupport.applyAnnouncement(new TunnelSupport.State(),
                new JSONObject().put("tunnelId", "bad").put("port", 0)
                        .put("url", "http://192.168.0.2:8000/").put("active", true)).active);
        assertTrue(TunnelSupport.isValidUrl("https://example.com"));
        assertFalse(TunnelSupport.isValidUrl("file:///tmp/x"));
    }
}
