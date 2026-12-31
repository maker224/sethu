package com.maker224.sethu;

import java.util.Arrays;
import java.util.Collections;
import java.util.List;

/** Sethu Native Protocol (sethu.v1): self-owned identity, discovery and capability namespace. */
public final class SethuProtocolV1 {
    public static final String IDENTIFIER = "sethu.v1";
    public static final String DISPLAY_NAME = "Sethu Native Protocol";
    public static final String MDNS_SERVICE = "_sethu._tcp";
    public static final String LEGACY_MDNS_SERVICE = "_sethu._udp";
    public static final int TCP_PORT = 1716;

    public static final String BROWSER_HANDOFF = "sethu.browser.handoff";
    public static final String GUEST_DROP_OFFER = "sethu.guestdrop.offer";
    public static final String GUEST_DROP_REVOKE = "sethu.guestdrop.revoke";
    public static final String TUNNEL_REQUEST = "sethu.dev.tunnel.request";
    public static final String TUNNEL_RESPONSE = "sethu.dev.tunnel.response";
    public static final String TUNNEL_OFFER = "sethu.dev.tunnel.offer";
    public static final String TUNNEL_ANNOUNCE = "sethu.dev.tunnel.announce";
    public static final String SCANNER = "sethu.scanner";
    public static final String SCANNER_REQUEST = "sethu.scanner.request";
    public static final String SCANNER_STATUS = "sethu.scanner.status";
    public static final String SCANNER_RESULT = "sethu.scanner.result";
    public static final String SCANNER_PAGE = "sethu.scanner.page";
    public static final String PRIVATE_VAULT = "sethu.vault.private";
    public static final String PRIVATE_VAULT_REQUEST = "sethu.vault.private.request";
    public static final String PRIVATE_VAULT_CHUNK = "sethu.vault.private.chunk";
    public static final String PRIVATE_VAULT_SYNC = "sethu.vault.private.sync";
    public static final String AUTH_APPROVE = "sethu.auth.approve";
    public static final String AUTH_APPROVE_REQUEST = "sethu.auth.approve.request";
    public static final String AUTH_APPROVE_RESULT = "sethu.auth.approve.result";
    public static final String AUTH_REQUEST = "sethu.auth.request";
    public static final String AUTH_RESPONSE = "sethu.auth.response";
    public static final String MEDIA_CAMERA_OFFER = "sethu.media.camera.offer";
    public static final String MEDIA_CAMERA_CONTROL = "sethu.media.camera.control";
    public static final String MEDIA_CAMERA_FRAME = "sethu.media.camera.frame";
    public static final String INPUT_SEAMLESS_POINTER = "sethu.input.seamless.pointer";
    public static final String INPUT_SEAMLESS_KEY = "sethu.input.seamless.key";
    public static final String PROXIMITY_SIGNAL = "sethu.proximity.signal";
    public static final String AUDIO_BRIDGE_OFFER = "sethu.audio.bridge.offer";

    public static final List<String> ALL_CAPABILITIES = Collections.unmodifiableList(Arrays.asList(
            BROWSER_HANDOFF, GUEST_DROP_OFFER, GUEST_DROP_REVOKE,
            TUNNEL_REQUEST, TUNNEL_RESPONSE, TUNNEL_OFFER, TUNNEL_ANNOUNCE,
            SCANNER, SCANNER_REQUEST, SCANNER_STATUS, SCANNER_RESULT, SCANNER_PAGE,
            PRIVATE_VAULT, PRIVATE_VAULT_REQUEST, PRIVATE_VAULT_CHUNK, PRIVATE_VAULT_SYNC,
            AUTH_APPROVE, AUTH_APPROVE_REQUEST, AUTH_APPROVE_RESULT, AUTH_REQUEST, AUTH_RESPONSE,
            MEDIA_CAMERA_OFFER, MEDIA_CAMERA_CONTROL, MEDIA_CAMERA_FRAME,
            INPUT_SEAMLESS_POINTER, INPUT_SEAMLESS_KEY,
            PROXIMITY_SIGNAL, AUDIO_BRIDGE_OFFER));

    private SethuProtocolV1() {}

    public static boolean peerSupports(String packetType, java.util.Set<String> peerCapabilities) {
        return peerCapabilities != null && peerCapabilities.contains(packetType);
    }
}
