package com.maker224.sethu;

/**
 * Pure LAN auto-connect policy.
 *
 * <p>The lexicographically smaller device ID dials immediately for paired
 * devices so both sides do not normally open simultaneous sockets. Some
 * networks/devices block inbound connections to the phone (VPN, guest Wi-Fi,
 * AP isolation, vendor firewall) while still allowing phone-initiated outbound
 * connections to the Mac. To keep pairing/connection working in that case, the
 * non-preferred side falls back to dialing after a short delay if no link has
 * been established; the existing deterministic preferred-link replacement
 * resolves the two sockets safely if both sides do connect.</p>
 */
final class ConnectSupport {
    static final long PAIRED_FALLBACK_DELAY_MS = 6_000L;
    static final long UNPAIRED_FALLBACK_DELAY_MS = 4_000L;

    private ConnectSupport() {}

    static boolean isPreferredInitiator(String localDeviceId, String peerDeviceId) {
        String local = localDeviceId == null ? "" : localDeviceId;
        String peer = peerDeviceId == null ? "" : peerDeviceId;
        return local.compareTo(peer) < 0;
    }

    static boolean shouldDialLan(String localDeviceId, String peerDeviceId,
                                 boolean paired, long firstSeenAgeMs) {
        if (paired && isPreferredInitiator(localDeviceId, peerDeviceId)) return true;
        long delay = paired ? PAIRED_FALLBACK_DELAY_MS : UNPAIRED_FALLBACK_DELAY_MS;
        return firstSeenAgeMs >= delay;
    }
}
