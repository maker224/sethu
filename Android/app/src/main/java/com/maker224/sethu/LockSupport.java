package com.maker224.sethu;

/** Pure lock-permission/status helpers shared by the Android receiver and tests. */
final class LockSupport {
    static final String ERROR_PERMISSION_REQUIRED = "permission_required";
    static final String CHANNEL_ACCESSIBILITY = "accessibility";
    static final String CHANNEL_DEVICE_ADMIN = "device_admin";
    static final String CHANNEL_NONE = "none";

    private LockSupport() {}

    /**
     * Accessibility lock-screen action is preferred on Android 9+ (API 28);
     * Device Admin remains the fallback when granted.
     */
    static String chooseChannel(int sdkInt, boolean accessibilityConnected, boolean deviceAdmin) {
        if (sdkInt >= 28 && accessibilityConnected) return CHANNEL_ACCESSIBILITY;
        if (deviceAdmin) return CHANNEL_DEVICE_ADMIN;
        return CHANNEL_NONE;
    }

    static boolean permissionReady(boolean accessibilityEnabled, boolean deviceAdmin) {
        return accessibilityEnabled || deviceAdmin;
    }

    static String permissionRequiredMessage(String deviceName) {
        String name = deviceName == null ? "" : deviceName.trim();
        if (name.isEmpty()) name = "the phone";
        return "Enable Lock Screen permission on " + name;
    }

    static String phonePermissionPrompt() {
        return "Enable Sethu Lock Screen permission (Accessibility) or Device Admin to allow remote lock";
    }

    static String phoneLockSuccessMessage(String channel) {
        if (CHANNEL_ACCESSIBILITY.equals(channel)) return "Device locked using Lock Screen accessibility";
        if (CHANNEL_DEVICE_ADMIN.equals(channel)) return "Device locked using Device Admin";
        return "Device locked by remote request";
    }
}
