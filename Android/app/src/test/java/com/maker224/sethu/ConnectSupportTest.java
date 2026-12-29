package com.maker224.sethu;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

public final class ConnectSupportTest {
    @Test
    public void preferredPairedInitiatorDialsImmediately() {
        assertTrue(ConnectSupport.isPreferredInitiator("aaa", "zzz"));
        assertTrue(ConnectSupport.shouldDialLan("aaa", "zzz", true, 0L));
        assertFalse(ConnectSupport.shouldDialLan("zzz", "aaa", true, 0L));
    }

    @Test
    public void nonPreferredPairedSideFallsBackAfterDelay() {
        assertFalse(ConnectSupport.shouldDialLan("zzz", "aaa", true, 5_999L));
        assertTrue(ConnectSupport.shouldDialLan("zzz", "aaa", true, 6_000L));
    }

    @Test
    public void unpairedDiscoveryCanInitiateAfterShortDelay() {
        // Freshly reinstalled Android identity: Mac cannot reach inbound TCP,
        // so Android must be allowed to dial the discovered Mac after 4s.
        assertFalse(ConnectSupport.shouldDialLan("zzz", "aaa", false, 3_999L));
        assertTrue(ConnectSupport.shouldDialLan("zzz", "aaa", false, 4_000L));
        // Even when the phone is the preferred ID, unpaired discovery waits
        // briefly so the desktop has the first chance to connect on normal LANs.
        assertFalse(ConnectSupport.shouldDialLan("aaa", "zzz", false, 3_999L));
        assertTrue(ConnectSupport.shouldDialLan("aaa", "zzz", false, 4_000L));
    }
}
