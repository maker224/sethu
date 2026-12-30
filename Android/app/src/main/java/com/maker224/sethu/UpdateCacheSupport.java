package com.maker224.sethu;

/**
 * Pure decision helpers for the in-app update cache. Once the installed app
 * reaches or passes the cached update version, the downloaded APK and cache
 * prefs are deleted automatically so old update files never accumulate.
 */
final class UpdateCacheSupport {
    private UpdateCacheSupport() {}

    static boolean shouldDeleteCachedApk(String installedVersion, String cachedVersion) {
        if (cachedVersion == null || cachedVersion.trim().isEmpty()) return true;
        if (installedVersion == null || installedVersion.trim().isEmpty()) return false;
        try {
            return UpdateChecker.compareVersions(installedVersion, cachedVersion) >= 0;
        } catch (Exception ignored) {
            return installedVersion.trim().equals(cachedVersion.trim());
        }
    }
}
