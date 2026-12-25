package com.maker224.sethu;

import org.json.JSONException;
import org.json.JSONObject;

public final class NetworkPacket {
    public static final String TYPE_IDENTITY = "kdeconnect.identity";
    public static final String TYPE_PAIR = "kdeconnect.pair";
    public static final String TYPE_PING = "kdeconnect.ping";
    public static final String TYPE_BATTERY = "kdeconnect.battery";
    public static final String TYPE_BATTERY_REQUEST = "kdeconnect.battery.request";
    public static final String TYPE_CLIPBOARD = "kdeconnect.clipboard";
    public static final String TYPE_CLIPBOARD_CONNECT = "kdeconnect.clipboard.connect";
    public static final String TYPE_NOTIFICATION = "kdeconnect.notification";
    public static final String TYPE_NOTIFICATION_REQUEST = "kdeconnect.notification.request";
    public static final String TYPE_NOTIFICATION_REPLY = "kdeconnect.notification.reply";
    public static final String TYPE_NOTIFICATION_ACTION = "kdeconnect.notification.action";
    public static final String TYPE_FIND_MY_PHONE = "kdeconnect.findmyphone.request";
    public static final String TYPE_TELEPHONY = "kdeconnect.telephony";
    public static final String TYPE_TELEPHONY_REQUEST_MUTE = "kdeconnect.telephony.request_mute";
    public static final String TYPE_LOCK = "kdeconnect.lock";
    public static final String TYPE_LOCK_REQUEST = "kdeconnect.lock.request";
    public static final String TYPE_CONNECTIVITY_REPORT = "kdeconnect.connectivity_report";
    public static final String TYPE_CONNECTIVITY_REPORT_REQUEST = "kdeconnect.connectivity_report.request";
    public static final String TYPE_SYSTEM_VOLUME = "kdeconnect.systemvolume";
    public static final String TYPE_SYSTEM_VOLUME_REQUEST = "kdeconnect.systemvolume.request";
    public static final String TYPE_CONTACTS_REQUEST_ALL_UIDS_TIMESTAMPS =
            "kdeconnect.contacts.request_all_uids_timestamps";
    public static final String TYPE_CONTACTS_REQUEST_VCARDS_BY_UID =
            "kdeconnect.contacts.request_vcards_by_uid";
    public static final String TYPE_CONTACTS_RESPONSE_UIDS_TIMESTAMPS =
            "kdeconnect.contacts.response_uids_timestamps";
    public static final String TYPE_CONTACTS_RESPONSE_VCARDS =
            "kdeconnect.contacts.response_vcards";
    public static final String TYPE_SMS_MESSAGES = "kdeconnect.sms.messages";
    public static final String TYPE_SMS_REQUEST = "kdeconnect.sms.request";
    public static final String TYPE_SMS_REQUEST_CONVERSATIONS = "kdeconnect.sms.request_conversations";
    public static final String TYPE_SMS_REQUEST_CONVERSATION = "kdeconnect.sms.request_conversation";
    public static final String TYPE_SMS_REQUEST_ATTACHMENT = "kdeconnect.sms.request_attachment";
    public static final String TYPE_SMS_ATTACHMENT_FILE = "kdeconnect.sms.attachment_file";
    public static final String TYPE_MPRIS = "kdeconnect.mpris";
    public static final String TYPE_MPRIS_REQUEST = "kdeconnect.mpris.request";
    public static final String TYPE_RUN_COMMAND = "kdeconnect.runcommand";
    public static final String TYPE_RUN_COMMAND_REQUEST = "kdeconnect.runcommand.request";
    public static final String TYPE_RUN_COMMAND_OUTPUT = "kdeconnect.runcommand.output";
    public static final String TYPE_MOUSEPAD_REQUEST = "kdeconnect.mousepad.request";
    public static final String TYPE_MOUSEPAD_ECHO = "kdeconnect.mousepad.echo";
    public static final String TYPE_MOUSEPAD_KEYBOARD_STATE = "kdeconnect.mousepad.keyboardstate";
    public static final String TYPE_SHARE_REQUEST = "kdeconnect.share.request";
    public static final String TYPE_SHARE_REQUEST_UPDATE = "kdeconnect.share.request.update";
    public static final String TYPE_PRESENTER = "kdeconnect.presenter";
    public static final String TYPE_DIGITIZER = "kdeconnect.digitizer";
    public static final String TYPE_DIGITIZER_SESSION = "kdeconnect.digitizer.session";
    public static final String TYPE_SFTP = "kdeconnect.sftp";
    public static final String TYPE_SFTP_REQUEST = "kdeconnect.sftp.request";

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
        if (!type.matches("(kdeconnect(\\.[a-z][a-z0-9_]*)+|sethu(\\.[A-Za-z][A-Za-z0-9_]*)+)")) {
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
