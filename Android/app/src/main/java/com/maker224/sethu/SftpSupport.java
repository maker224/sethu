package com.maker224.sethu;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.File;
import java.io.IOException;
import java.net.Inet4Address;
import java.net.InetAddress;
import java.net.InterfaceAddress;
import java.net.NetworkInterface;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Enumeration;
import java.util.List;
import java.util.Locale;

/**
 * Pure Java helpers for the Android SFTP server plugin: credential
 * generation, packet body builders and filesystem root validation. Kept free
 * of Android dependencies so the logic can be unit-tested on the JVM.
 */
final class SftpSupport {
    /** SFTP credentials are time-limited; a new request starts a new session. */
    static final long SESSION_TIMEOUT_MS = 30L * 60L * 1000L;
    static final int PASSWORD_LENGTH = 24;
    static final int USERNAME_RANDOM_HEX_LENGTH = 8;
    static final String USERNAME_PREFIX = "sethu-";
    static final String VIRTUAL_PATH = "/";
    static final String DOWNLOADS_PATH_NAME = "Sethu Downloads";
    static final String FULL_STORAGE_PATH_NAME = "Internal shared storage";
    static final String HOST_KEY_FILE_NAME = "sftp_host_key.txt";

    private static final String PASSWORD_ALPHABET =
            "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789";

    private SftpSupport() {}

    static final class Credentials {
        final String username;
        final String password;

        Credentials(String username, String password) {
            this.username = username == null ? "" : username;
            this.password = password == null ? "" : password;
        }

        boolean matches(String candidateUser, String candidatePassword) {
            if (candidateUser == null || candidatePassword == null) return false;
            boolean userOk = constantTimeEquals(username, candidateUser);
            boolean passOk = constantTimeEquals(password, candidatePassword);
            return userOk && passOk;
        }
    }

    static Credentials generateCredentials(SecureRandom random) {
        SecureRandom source = random == null ? new SecureRandom() : random;
        byte[] userBytes = new byte[Math.max(1, USERNAME_RANDOM_HEX_LENGTH / 2)];
        source.nextBytes(userBytes);
        StringBuilder user = new StringBuilder(USERNAME_PREFIX);
        for (byte value : userBytes) {
            user.append(String.format(Locale.US, "%02x", value & 0xFF));
        }
        StringBuilder password = new StringBuilder(PASSWORD_LENGTH);
        for (int i = 0; i < PASSWORD_LENGTH; i++) {
            int index = source.nextInt(PASSWORD_ALPHABET.length());
            password.append(PASSWORD_ALPHABET.charAt(index));
        }
        return new Credentials(user.toString(), password.toString());
    }

    static boolean constantTimeEquals(String expected, String actual) {
        if (expected == null || actual == null) return false;
        byte[] expectedBytes = expected.getBytes(StandardCharsets.UTF_8);
        byte[] actualBytes = actual.getBytes(StandardCharsets.UTF_8);
        return MessageDigest.isEqual(expectedBytes, actualBytes);
    }

    /**
     * Ensures the shared directory exists and returns its canonical directory.
     * Refuses an existing non-directory path.
     */
    static File validateRootDirectory(File directory) throws IOException {
        if (directory == null) throw new IOException("SFTP root directory is not configured");
        if (directory.exists() && !directory.isDirectory()) {
            throw new IOException("SFTP root is not a directory");
        }
        if (!directory.exists() && !directory.mkdirs() && !directory.isDirectory()) {
            throw new IOException("Could not create SFTP root directory");
        }
        File canonical = directory.getCanonicalFile();
        if (!canonical.isDirectory()) {
            throw new IOException("SFTP root is not a directory");
        }
        return canonical;
    }

    static JSONObject buildResponseBody(String ip, int port, Credentials credentials,
                                        String path, List<String> multiPaths, List<String> pathNames)
            throws JSONException {
        if (ip == null || ip.trim().isEmpty()) {
            throw new IllegalArgumentException("SFTP ip is required");
        }
        if (port <= 0 || port > 65535) {
            throw new IllegalArgumentException("Invalid SFTP port");
        }
        if (credentials == null || credentials.username.isEmpty() || credentials.password.isEmpty()) {
            throw new IllegalArgumentException("SFTP credentials are required");
        }
        String effectivePath = path == null || path.trim().isEmpty() ? VIRTUAL_PATH : path;
        if (!effectivePath.startsWith("/")) effectivePath = "/" + effectivePath;
        JSONObject body = new JSONObject();
        body.put("ip", ip.trim());
        body.put("port", port);
        body.put("user", credentials.username);
        body.put("password", credentials.password);
        body.put("path", effectivePath);
        JSONArray paths = new JSONArray();
        if (multiPaths != null) {
            for (String value : multiPaths) {
                if (value != null && !value.isEmpty()) paths.put(value);
            }
        }
        if (paths.length() == 0) paths.put(effectivePath);
        body.put("multiPaths", paths);
        if (pathNames != null) {
            JSONArray names = new JSONArray();
            for (String value : pathNames) {
                if (value != null && !value.isEmpty()) names.put(value);
            }
            if (names.length() > 0) body.put("pathNames", names);
        }
        return body;
    }

    /**
     * Chooses the SFTP filesystem root: full shared storage when the user has
     * granted it, otherwise the app-scoped Downloads directory.
     */
    static File selectRootDirectory(File fullStorageRoot, boolean fullStorageGranted,
                                    File appScopedDownloads) {
        if (fullStorageGranted && fullStorageRoot != null) return fullStorageRoot;
        return appScopedDownloads;
    }

    static JSONObject buildResponseBody(String ip, int port, Credentials credentials)
            throws JSONException {
        return buildResponseBody(ip, port, credentials, false);
    }

    static JSONObject buildResponseBody(String ip, int port, Credentials credentials,
                                        boolean fullStorageAccess) throws JSONException {
        return buildResponseBody(
                ip,
                port,
                credentials,
                VIRTUAL_PATH,
                Collections.singletonList(VIRTUAL_PATH),
                Collections.singletonList(fullStorageAccess
                        ? FULL_STORAGE_PATH_NAME : DOWNLOADS_PATH_NAME));
    }

    static JSONObject buildErrorBody(String message) throws JSONException {
        JSONObject body = new JSONObject();
        body.put("errorMessage", message == null || message.trim().isEmpty()
                ? "SFTP is unavailable" : message.trim());
        return body;
    }

    /**
     * Finds a reachable LAN IPv4 address for the phone. Prefers a site-local
     * Wi-Fi/Ethernet address and falls back to any non-loopback IPv4 address.
     */
    static String findLanIpv4Address() {
        String siteLocalFallback = null;
        String anyFallback = null;
        try {
            Enumeration<NetworkInterface> interfaces = NetworkInterface.getNetworkInterfaces();
            if (interfaces == null) return null;
            List<NetworkInterface> candidates = new ArrayList<>();
            while (interfaces.hasMoreElements()) {
                NetworkInterface iface = interfaces.nextElement();
                if (iface == null) continue;
                try {
                    if (!iface.isUp() || iface.isLoopback()) continue;
                } catch (Exception e) {
                    continue;
                }
                candidates.add(iface);
            }
            Collections.sort(candidates, (a, b) -> {
                int pa = lanPriority(a);
                int pb = lanPriority(b);
                if (pa != pb) return pa - pb;
                String na = a.getName() == null ? "" : a.getName();
                String nb = b.getName() == null ? "" : b.getName();
                return na.compareTo(nb);
            });
            for (NetworkInterface iface : candidates) {
                List<InterfaceAddress> addresses;
                try {
                    addresses = iface.getInterfaceAddresses();
                } catch (Exception e) {
                    continue;
                }
                if (addresses == null) continue;
                for (InterfaceAddress interfaceAddress : addresses) {
                    if (interfaceAddress == null) continue;
                    InetAddress address = interfaceAddress.getAddress();
                    if (!(address instanceof Inet4Address)) continue;
                    if (address.isLoopbackAddress() || address.isLinkLocalAddress()
                            || address.isAnyLocalAddress()) {
                        continue;
                    }
                    String host = address.getHostAddress();
                    if (host == null || host.isEmpty()) continue;
                    if (address.isSiteLocalAddress()) {
                        if (lanPriority(iface) == 0) return host;
                        if (siteLocalFallback == null) siteLocalFallback = host;
                    } else if (anyFallback == null) {
                        anyFallback = host;
                    }
                }
            }
        } catch (Exception ignored) {
        }
        return siteLocalFallback != null ? siteLocalFallback : anyFallback;
    }

    private static int lanPriority(NetworkInterface iface) {
        String name = iface == null || iface.getName() == null
                ? "" : iface.getName().toLowerCase(Locale.US);
        if (name.startsWith("wlan") || name.startsWith("wifi") || name.startsWith("eth")
                || name.startsWith("en") || name.contains("ap")) {
            return 0;
        }
        if (name.startsWith("rmnet") || name.startsWith("ccmni") || name.startsWith("tun")
                || name.startsWith("ppp") || name.startsWith("dummy")) {
            return 2;
        }
        return 1;
    }
}
