package com.maker224.sethu;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

public final class LockSupportTest {
    @Test
    public void channelPrefersAccessibilityOnAndroid9ThenAdminFallback() {
        assertEquals(LockSupport.CHANNEL_ACCESSIBILITY,
                LockSupport.chooseChannel(28, true, false));
        assertEquals(LockSupport.CHANNEL_ACCESSIBILITY,
                LockSupport.chooseChannel(34, true, true));
        assertEquals(LockSupport.CHANNEL_DEVICE_ADMIN,
                LockSupport.chooseChannel(34, false, true));
        // Android 8.1 cannot perform GLOBAL_ACTION_LOCK_SCREEN; Device Admin works.
        assertEquals(LockSupport.CHANNEL_DEVICE_ADMIN,
                LockSupport.chooseChannel(27, true, true));
        assertEquals(LockSupport.CHANNEL_NONE,
                LockSupport.chooseChannel(34, false, false));
        assertEquals(LockSupport.CHANNEL_NONE,
                LockSupport.chooseChannel(27, false, false));
        assertFalse(LockSupport.permissionReady(false, false));
        assertTrue(LockSupport.permissionReady(true, false));
        assertTrue(LockSupport.permissionReady(false, true));
    }

    @Test
    public void permissionRequiredMessageNamesMacPeerDevice() {
        assertEquals("Enable Lock Screen permission on CPH1933",
                LockSupport.permissionRequiredMessage("CPH1933"));
        assertEquals("Enable Lock Screen permission on the phone",
                LockSupport.permissionRequiredMessage("  "));
        assertEquals(LockSupport.ERROR_PERMISSION_REQUIRED, "permission_required");
        assertTrue(LockSupport.phonePermissionPrompt().contains("Lock Screen permission"));
        assertTrue(LockSupport.phoneLockSuccessMessage(LockSupport.CHANNEL_ACCESSIBILITY)
                .contains("accessibility"));
        assertTrue(LockSupport.phoneLockSuccessMessage(LockSupport.CHANNEL_DEVICE_ADMIN)
                .contains("Device Admin"));
    }
}
