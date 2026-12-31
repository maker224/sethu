package com.maker224.sethu;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

public final class DeviceIdentity {
    public static final int PROTOCOL_VERSION = 8;

    public static final String[] INCOMING_CAPABILITIES = new String[] {
            "sethu.link.ping",
            "sethu.vitals.battery",
            "sethu.vitals.battery.request",
            "sethu.clipboard.sync",
            "sethu.clipboard.connect",
            "sethu.feed.notification",
            "sethu.feed.notification.request",
            "sethu.feed.notification.reply",
            "sethu.feed.notification.action",
            "sethu.sentinel.findmyphone.request",
            "sethu.people.telephony.request_mute",
            "sethu.sentinel.lock.request",
            "kdeconnect.lock.request",
            "sethu.studio.systemvolume",
            "sethu.studio.systemvolume.request",
            "sethu.people.contacts.request_all_uids_timestamps",
            "sethu.people.contacts.request_vcards_by_uid",
            "sethu.people.contacts.response_uids_timestamps",
            "sethu.people.contacts.response_vcards",
            "sethu.feed.sms.request_conversations",
            "sethu.feed.sms.request_conversation",
            "sethu.feed.sms.request",
            "sethu.feed.sms.messages",
            "sethu.feed.sms.request_attachment",
            "sethu.feed.sms.attachment_file",
            "sethu.studio.mpris",
            "sethu.studio.mpris.request",
            "sethu.studio.runcommand",
            "sethu.studio.runcommand.request",
            "sethu.studio.mousepad.request",
            "sethu.studio.mousepad.echo",
            "sethu.studio.mousepad.keyboardstate",
            "sethu.vault.share.request",
            "sethu.vault.share.request.update",
            "sethu.vault.share.received",
            "sethu.vault.payload.inverted",
            "sethu.pasteboard.history",
            "sethu.otp",
            "sethu.context.activeApp",
            "sethu.automation.event",
            "sethu.bridge.metrics",
            "sethu.notification.media",
            "sethu.service.state",
            "sethu.runcommand.cancel",
            "sethu.studio.presenter",
            "sethu.studio.digitizer",
            "sethu.studio.digitizer.session",
            "sethu.vault.sftp",
            "sethu.vault.sftp.request",
            "sethu.vitals.connectivity",
            "sethu.vitals.connectivity.request",
            "sethu.handoff.item",
            "sethu.handoff.ack",
            "sethu.handoff.sync",
            "sethu.browser.handoff",
            "sethu.dev.tunnel.announce",
            "sethu.scanner",
            "sethu.scanner.request",
            "sethu.scanner.status",
            "sethu.scanner.result",
            "sethu.scanner.page",
            "sethu.vault.private",
            "sethu.vault.private.request",
            "sethu.vault.private.chunk",
            "sethu.vault.private.sync",
            "sethu.auth.approve",
            "sethu.auth.request",
            "sethu.auth.response",
            "sethu.auth.approve.request",
            "sethu.auth.approve.result",
            "sethu.media.camera",
            "sethu.media.camera.offer",
            "sethu.media.camera.start",
            "sethu.media.camera.control",
            "sethu.media.camera.stop",
            "sethu.media.camera.frame",
            "sethu.media.camera.status",
            "sethu.input.seamless",
            "sethu.input.seamless.pointer",
            "sethu.input.seamless.key",
            "sethu.input.pointer",
            "sethu.input.key",
            "sethu.input.control",
            "sethu.proximity",
            "sethu.proximity.signal",
            "sethu.proximity.rssi",
            "sethu.proximity.enable",
            "sethu.audio.bridge",
            "sethu.audio.bridge.offer",
            "sethu.audio.bridge.control",
            "sethu.audio.bridge.state"
    };

    public static final String[] OUTGOING_CAPABILITIES = new String[] {
            "sethu.link.ping",
            "sethu.vitals.battery",
            "sethu.clipboard.sync",
            "sethu.clipboard.connect",
            "sethu.feed.notification",
            "sethu.feed.notification.request",
            "sethu.feed.notification.reply",
            "sethu.feed.notification.action",
            "sethu.sentinel.findmyphone.request",
            "sethu.people.telephony",
            "sethu.sentinel.lock",
            "sethu.sentinel.lock.request",
            "kdeconnect.lock",
            "kdeconnect.lock.request",
            "sethu.studio.systemvolume",
            "sethu.studio.systemvolume.request",
            "sethu.people.contacts.request_all_uids_timestamps",
            "sethu.people.contacts.request_vcards_by_uid",
            "sethu.people.contacts.response_uids_timestamps",
            "sethu.people.contacts.response_vcards",
            "sethu.feed.sms.request_conversations",
            "sethu.feed.sms.request_conversation",
            "sethu.feed.sms.request",
            "sethu.feed.sms.messages",
            "sethu.feed.sms.request_attachment",
            "sethu.feed.sms.attachment_file",
            "sethu.studio.mpris",
            "sethu.studio.mpris.request",
            "sethu.studio.runcommand",
            "sethu.studio.runcommand.request",
            "sethu.studio.mousepad.request",
            "sethu.studio.mousepad.echo",
            "sethu.studio.mousepad.keyboardstate",
            "sethu.vault.share.request",
            "sethu.vault.share.request.update",
            "sethu.vault.share.received",
            "sethu.vault.payload.inverted",
            "sethu.pasteboard.history",
            "sethu.otp",
            "sethu.context.activeApp",
            "sethu.automation.event",
            "sethu.bridge.metrics",
            "sethu.notification.media",
            "sethu.service.state",
            "sethu.runcommand.cancel",
            "sethu.studio.presenter",
            "sethu.studio.digitizer",
            "sethu.studio.digitizer.session",
            "sethu.vault.sftp",
            "sethu.vault.sftp.request",
            "sethu.vitals.connectivity",
            "sethu.vitals.connectivity.request",
            "sethu.handoff.item",
            "sethu.handoff.ack",
            "sethu.handoff.sync",
            "sethu.browser.handoff",
            "sethu.dev.tunnel.announce",
            "sethu.scanner",
            "sethu.scanner.request",
            "sethu.scanner.status",
            "sethu.scanner.result",
            "sethu.scanner.page",
            "sethu.vault.private",
            "sethu.vault.private.request",
            "sethu.vault.private.chunk",
            "sethu.vault.private.sync",
            "sethu.auth.approve",
            "sethu.auth.request",
            "sethu.auth.response",
            "sethu.auth.approve.request",
            "sethu.auth.approve.result",
            "sethu.media.camera",
            "sethu.media.camera.offer",
            "sethu.media.camera.start",
            "sethu.media.camera.control",
            "sethu.media.camera.stop",
            "sethu.media.camera.frame",
            "sethu.media.camera.status",
            "sethu.input.seamless",
            "sethu.input.seamless.pointer",
            "sethu.input.seamless.key",
            "sethu.input.pointer",
            "sethu.input.key",
            "sethu.input.control",
            "sethu.proximity",
            "sethu.proximity.signal",
            "sethu.proximity.rssi",
            "sethu.proximity.enable",
            "sethu.audio.bridge",
            "sethu.audio.bridge.offer",
            "sethu.audio.bridge.control",
            "sethu.audio.bridge.state"
    };

    public String deviceId;
    public String deviceName;
    public String deviceType = "phone";
    public int protocolVersion = PROTOCOL_VERSION;
    public int tcpPort = 1716;

    public DeviceIdentity(String deviceId, String deviceName, int tcpPort) {
        this.deviceId = deviceId;
        this.deviceName = sanitizeName(deviceName);
        this.tcpPort = tcpPort;
    }

    public static String sanitizeName(String raw) {
        if (raw == null) return "Sethu Android";
        String cleaned = raw.replaceAll("[\\\"',;:.!?()\\[\\]<>]", "")
                .replaceAll("\\s+", " ").trim();
        if (cleaned.length() > 32) cleaned = cleaned.substring(0, 32).trim();
        return cleaned.isEmpty() ? "Sethu Android" : cleaned;
    }

    public static JSONArray jsonArray(String[] values) throws JSONException {
        JSONArray array = new JSONArray();
        for (String value : values) array.put(value);
        return array;
    }

    public void putIdentityFields(JSONObject body, boolean includePort) throws JSONException {
        body.put("deviceId", deviceId);
        body.put("deviceName", deviceName);
        body.put("deviceType", deviceType);
        body.put("protocolVersion", protocolVersion);
        body.put("incomingCapabilities", jsonArray(DiagnosticsSafeMode.filterCapabilities(INCOMING_CAPABILITIES)));
        body.put("outgoingCapabilities", jsonArray(DiagnosticsSafeMode.filterCapabilities(OUTGOING_CAPABILITIES)));
        if (includePort) body.put("tcpPort", tcpPort);
    }

    public NetworkPacket postTlsIdentityPacket() throws JSONException {
        JSONObject body = new JSONObject();
        putIdentityFields(body, false);
        return NetworkPacket.create(NetworkPacket.TYPE_IDENTITY, body);
    }

    public NetworkPacket broadcastIdentityPacket() throws JSONException {
        JSONObject body = new JSONObject();
        putIdentityFields(body, true);
        return NetworkPacket.create(NetworkPacket.TYPE_IDENTITY, body);
    }

    public NetworkPacket targetedIdentityPacket(String targetDeviceId, int targetProtocolVersion) throws JSONException {
        JSONObject body = new JSONObject();
        putIdentityFields(body, false);
        body.put("targetDeviceId", targetDeviceId);
        body.put("targetProtocolVersion", targetProtocolVersion);
        return NetworkPacket.create(NetworkPacket.TYPE_IDENTITY, body);
    }

    public static DeviceIdentity parsePostTls(JSONObject body) throws JSONException {
        String id = body.getString("deviceId");
        String name = sanitizeName(body.optString("deviceName", id));
        String type = body.optString("deviceType", "desktop");
        int protocol = body.optInt("protocolVersion", PROTOCOL_VERSION);
        int port = body.optInt("tcpPort", 1716);
        DeviceIdentity identity = new DeviceIdentity(id, name, port);
        identity.deviceType = type;
        identity.protocolVersion = protocol;
        return identity;
    }
}
