package com.maker224.sethu;

import org.json.JSONException;
import org.json.JSONObject;

public final class NetworkPacket {
    public static final String TYPE_IDENTITY = "sethu.identity";
    public static final String TYPE_PAIR = "sethu.pair";
    public static final String TYPE_PING = "sethu.link.ping";
    public static final String TYPE_BATTERY = "sethu.vitals.battery";
    public static final String TYPE_BATTERY_REQUEST = "sethu.vitals.battery.request";
    public static final String TYPE_CLIPBOARD = "sethu.clipboard.sync";
    public static final String TYPE_CLIPBOARD_CONNECT = "sethu.clipboard.connect";
    public static final String TYPE_NOTIFICATION = "sethu.feed.notification";
    public static final String TYPE_NOTIFICATION_REQUEST = "sethu.feed.notification.request";
    public static final String TYPE_NOTIFICATION_REPLY = "sethu.feed.notification.reply";
    public static final String TYPE_NOTIFICATION_ACTION = "sethu.feed.notification.action";
    public static final String TYPE_FIND_MY_PHONE = "sethu.sentinel.findmyphone.request";
    public static final String TYPE_TELEPHONY = "sethu.people.telephony";
    public static final String TYPE_TELEPHONY_REQUEST_MUTE = "sethu.people.telephony.request_mute";
    public static final String TYPE_LOCK = "sethu.sentinel.lock";
    public static final String TYPE_LOCK_REQUEST = "sethu.sentinel.lock.request";
    public static final String TYPE_CONNECTIVITY_REPORT = "sethu.vitals.connectivity";
    public static final String TYPE_CONNECTIVITY_REPORT_REQUEST = "sethu.vitals.connectivity.request";
    public static final String TYPE_SYSTEM_VOLUME = "sethu.studio.systemvolume";
    public static final String TYPE_SYSTEM_VOLUME_REQUEST = "sethu.studio.systemvolume.request";
    public static final String TYPE_CONTACTS_REQUEST_ALL_UIDS_TIMESTAMPS =
            "sethu.people.contacts.request_all_uids_timestamps";
    public static final String TYPE_CONTACTS_REQUEST_VCARDS_BY_UID =
            "sethu.people.contacts.request_vcards_by_uid";
    public static final String TYPE_CONTACTS_RESPONSE_UIDS_TIMESTAMPS =
            "sethu.people.contacts.response_uids_timestamps";
    public static final String TYPE_CONTACTS_RESPONSE_VCARDS =
            "sethu.people.contacts.response_vcards";
    public static final String TYPE_SMS_MESSAGES = "sethu.feed.sms.messages";
    public static final String TYPE_SMS_REQUEST = "sethu.feed.sms.request";
    public static final String TYPE_SMS_REQUEST_CONVERSATIONS = "sethu.feed.sms.request_conversations";
    public static final String TYPE_SMS_REQUEST_CONVERSATION = "sethu.feed.sms.request_conversation";
    public static final String TYPE_SMS_REQUEST_ATTACHMENT = "sethu.feed.sms.request_attachment";
    public static final String TYPE_SMS_ATTACHMENT_FILE = "sethu.feed.sms.attachment_file";
    public static final String TYPE_MPRIS = "sethu.studio.mpris";
    public static final String TYPE_MPRIS_REQUEST = "sethu.studio.mpris.request";
    public static final String TYPE_RUN_COMMAND = "sethu.studio.runcommand";
    public static final String TYPE_RUN_COMMAND_REQUEST = "sethu.studio.runcommand.request";
    public static final String TYPE_RUN_COMMAND_OUTPUT = "sethu.studio.runcommand.output";
    public static final String TYPE_MOUSEPAD_REQUEST = "sethu.studio.mousepad.request";
    public static final String TYPE_MOUSEPAD_ECHO = "sethu.studio.mousepad.echo";
    public static final String TYPE_MOUSEPAD_KEYBOARD_STATE = "sethu.studio.mousepad.keyboardstate";
    public static final String TYPE_SHARE_REQUEST = "sethu.vault.share.request";
    public static final String TYPE_SHARE_REQUEST_UPDATE = "sethu.vault.share.request.update";
    public static final String TYPE_SHARE_RECEIVED = "sethu.vault.share.received";
    public static final String TYPE_LEGACY_LOCK = LegacyCompatAdapter.TYPE_LEGACY_LOCK;
    public static final String TYPE_LEGACY_LOCK_REQUEST = LegacyCompatAdapter.TYPE_LEGACY_LOCK_REQUEST;
    public static final String TYPE_PRESENTER = "sethu.studio.presenter";
    public static final String TYPE_DIGITIZER = "sethu.studio.digitizer";
    public static final String TYPE_DIGITIZER_SESSION = "sethu.studio.digitizer.session";
    public static final String TYPE_SFTP = "sethu.vault.sftp";
    public static final String TYPE_SFTP_REQUEST = "sethu.vault.sftp.request";

    // Sethu continuity extensions (used when both peers advertise them).
    public static final String TYPE_SETHU_PASTEBOARD_HISTORY = "sethu.pasteboard.history";
    public static final String TYPE_SETHU_OTP = "sethu.otp";
    public static final String TYPE_SETHU_CONTEXT_ACTIVE_APP = "sethu.context.activeApp";
    public static final String TYPE_SETHU_VAULT_SYNC = "sethu.vault.sync";
    public static final String TYPE_SETHU_AUTOMATION_EVENT = "sethu.automation.event";
    public static final String TYPE_SETHU_BRIDGE_METRICS = "sethu.bridge.metrics";
    public static final String TYPE_SETHU_NOTIFICATION_MEDIA = "sethu.notification.media";
    public static final String TYPE_SETHU_SERVICE_STATE = "sethu.service.state";
    public static final String TYPE_SETHU_RUN_COMMAND_CANCEL = "sethu.runcommand.cancel";
    public static final String TYPE_HANDOFF_ITEM = "sethu.handoff.item";
    public static final String TYPE_HANDOFF_ACK = "sethu.handoff.ack";
    public static final String TYPE_HANDOFF_SYNC = "sethu.handoff.sync";
    public static final String TYPE_BROWSER_HANDOFF = SethuProtocolV1.BROWSER_HANDOFF;
    public static final String TYPE_SCANNER_REQUEST = SethuProtocolV1.SCANNER_REQUEST;
    public static final String TYPE_SCANNER_STATUS = SethuProtocolV1.SCANNER_STATUS;
    public static final String TYPE_SCANNER_RESULT = SethuProtocolV1.SCANNER_RESULT;
    public static final String TYPE_PRIVATE_VAULT_SYNC = SethuProtocolV1.PRIVATE_VAULT_SYNC;
    public static final String TYPE_AUTH_REQUEST = SethuProtocolV1.AUTH_REQUEST;
    public static final String TYPE_AUTH_RESPONSE = SethuProtocolV1.AUTH_RESPONSE;
    public static final String TYPE_MEDIA_CAMERA_START = SethuProtocolV1.MEDIA_CAMERA_START;
    public static final String TYPE_MEDIA_CAMERA_CONTROL = SethuProtocolV1.MEDIA_CAMERA_CONTROL;
    public static final String TYPE_MEDIA_CAMERA_STOP = SethuProtocolV1.MEDIA_CAMERA_STOP;
    public static final String TYPE_MEDIA_CAMERA_FRAME = SethuProtocolV1.MEDIA_CAMERA_FRAME;
    public static final String TYPE_MEDIA_CAMERA_STATUS = SethuProtocolV1.MEDIA_CAMERA_STATUS;
    public static final String TYPE_INPUT_POINTER = SethuProtocolV1.INPUT_POINTER;
    public static final String TYPE_INPUT_KEY = SethuProtocolV1.INPUT_KEY;
    public static final String TYPE_INPUT_CONTROL = SethuProtocolV1.INPUT_CONTROL;
    public static final String TYPE_PROXIMITY_RSSI = SethuProtocolV1.PROXIMITY_RSSI;
    public static final String TYPE_PROXIMITY_ENABLE = SethuProtocolV1.PROXIMITY_ENABLE;
    public static final String TYPE_AUDIO_BRIDGE_CONTROL = SethuProtocolV1.AUDIO_BRIDGE_CONTROL;
    public static final String TYPE_AUDIO_BRIDGE_STATE = SethuProtocolV1.AUDIO_BRIDGE_STATE;
    public static final String TYPE_SETHU_DEV_TUNNEL_ANNOUNCE = SethuProtocolV1.TUNNEL_ANNOUNCE;

    public long id;
    public String type;
    public JSONObject body;
    public Long payloadSize;
    public JSONObject payloadTransferInfo;

    public NetworkPacket(long id, String type, JSONObject body) {
        this.id = id;
        this.type = type;
        this.body = body == null ? new JSONObject() : body;
    }

    public static NetworkPacket create(String type, JSONObject body) {
        return new NetworkPacket(System.currentTimeMillis(), type, body);
    }

    public static NetworkPacket parse(String line) throws JSONException {
        JSONObject root = new JSONObject(line);
        String type = root.getString("type");
        boolean legacyLock = LegacyCompatAdapter.isLegacyType(type);
        if (!legacyLock && !type.matches("sethu(\\.[a-z][A-Za-z0-9_]*)+")) {
            throw new JSONException("invalid packet type: " + type);
        }
        long id = root.optLong("id", 0L);
        JSONObject body = root.optJSONObject("body");
        if (body == null) body = new JSONObject();
        NetworkPacket packet = new NetworkPacket(id, type, body);
        if (root.has("payloadSize") && !root.isNull("payloadSize")) {
            packet.payloadSize = root.optLong("payloadSize");
        }
        packet.payloadTransferInfo = root.optJSONObject("payloadTransferInfo");
        return packet;
    }

    public String encodeLine() throws JSONException {
        JSONObject root = new JSONObject();
        root.put("id", id);
        root.put("type", type);
        root.put("body", body);
        if (payloadSize != null) root.put("payloadSize", payloadSize);
        if (payloadTransferInfo != null) root.put("payloadTransferInfo", payloadTransferInfo);
        return root.toString() + "\n";
    }
}
