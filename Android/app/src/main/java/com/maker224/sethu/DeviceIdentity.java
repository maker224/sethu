package com.maker224.sethu;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

public final class DeviceIdentity {
    public static final int PROTOCOL_VERSION = 8;

    public static final String[] INCOMING_CAPABILITIES = new String[] {
            "kdeconnect.ping",
            "kdeconnect.battery",
            "kdeconnect.battery.request",
            "kdeconnect.clipboard",
            "kdeconnect.clipboard.connect",
            "kdeconnect.notification",
            "kdeconnect.notification.request",
            "kdeconnect.notification.reply",
            "kdeconnect.notification.action",
            "kdeconnect.findmyphone.request",
            "kdeconnect.telephony.request_mute",
            "kdeconnect.lock.request",
            "kdeconnect.systemvolume",
            "kdeconnect.systemvolume.request",
            "kdeconnect.contacts.request_all_uids_timestamps",
            "kdeconnect.contacts.request_vcards_by_uid",
            "kdeconnect.contacts.response_uids_timestamps",
            "kdeconnect.contacts.response_vcards",
            "kdeconnect.sms.request_conversations",
            "kdeconnect.sms.request_conversation",
            "kdeconnect.sms.request",
            "kdeconnect.sms.messages",
            "kdeconnect.sms.request_attachment",
            "kdeconnect.sms.attachment_file",
            "kdeconnect.mpris",
            "kdeconnect.mpris.request",
            "kdeconnect.runcommand",
            "kdeconnect.runcommand.request",
            "kdeconnect.mousepad.request",
            "kdeconnect.mousepad.echo",
            "kdeconnect.mousepad.keyboardstate",
            "kdeconnect.share.request",
            "kdeconnect.share.request.update",
            "kdeconnect.sethu.payload.inverted",
            "sethu.pasteboard.history",
            "sethu.otp",
            "sethu.context.activeApp",
            "sethu.vault.sync",
            "sethu.automation.event",
            "sethu.bridge.metrics",
            "sethu.notification.media",
            "sethu.service.state",
            "sethu.runcommand.cancel",
            "kdeconnect.presenter",
            "kdeconnect.digitizer",
            "kdeconnect.digitizer.session",
            "kdeconnect.sftp",
            "kdeconnect.sftp.request",
            "kdeconnect.connectivity_report",
            "kdeconnect.connectivity_report.request"
    };

    public static final String[] OUTGOING_CAPABILITIES = new String[] {
            "kdeconnect.ping",
            "kdeconnect.battery",
            "kdeconnect.clipboard",
            "kdeconnect.clipboard.connect",
            "kdeconnect.notification",
            "kdeconnect.notification.request",
            "kdeconnect.notification.reply",
            "kdeconnect.notification.action",
            "kdeconnect.findmyphone.request",
            "kdeconnect.telephony",
            "kdeconnect.lock",
            "kdeconnect.systemvolume",
            "kdeconnect.systemvolume.request",
            "kdeconnect.contacts.request_all_uids_timestamps",
            "kdeconnect.contacts.request_vcards_by_uid",
            "kdeconnect.contacts.response_uids_timestamps",
            "kdeconnect.contacts.response_vcards",
            "kdeconnect.sms.request_conversations",
            "kdeconnect.sms.request_conversation",
            "kdeconnect.sms.request",
            "kdeconnect.sms.messages",
            "kdeconnect.sms.request_attachment",
            "kdeconnect.sms.attachment_file",
            "kdeconnect.mpris",
            "kdeconnect.mpris.request",
            "kdeconnect.runcommand",
            "kdeconnect.runcommand.request",
            "kdeconnect.mousepad.request",
            "kdeconnect.mousepad.echo",
            "kdeconnect.mousepad.keyboardstate",
            "kdeconnect.share.request",
            "kdeconnect.share.request.update",
            "kdeconnect.sethu.payload.inverted",
            "sethu.pasteboard.history",
            "sethu.otp",
            "sethu.context.activeApp",
            "sethu.vault.sync",
            "sethu.automation.event",
            "sethu.bridge.metrics",
            "sethu.notification.media",
            "sethu.service.state",
            "sethu.runcommand.cancel",
            "kdeconnect.presenter",
            "kdeconnect.digitizer",
            "kdeconnect.digitizer.session",
            "kdeconnect.sftp",
            "kdeconnect.sftp.request",
            "kdeconnect.connectivity_report",
            "kdeconnect.connectivity_report.request"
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
        body.put("incomingCapabilities", jsonArray(INCOMING_CAPABILITIES));
        body.put("outgoingCapabilities", jsonArray(OUTGOING_CAPABILITIES));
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
