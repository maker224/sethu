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
        if (!type.matches("kdeconnect(\\.[a-z_]+)+")) {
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
