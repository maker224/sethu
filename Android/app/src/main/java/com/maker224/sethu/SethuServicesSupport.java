package com.maker224.sethu;

import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * Sethu's own service catalog for Android. Maps every Sethu core channel into
 * eight Sethu services with native/compatible/disabled/unavailable negotiation;
 * richer continuity extensions layer on the same Sethu envelope.
 */
final class SethuServicesSupport {
    static final String MODE_NATIVE = "native";
    static final String MODE_COMPATIBLE = "compatible";
    static final String MODE_DISABLED = "disabled";
    static final String MODE_UNAVAILABLE = "unavailable";

    static final class Definition {
        final String id;
        final String name;
        final String tagline;
        final String summary;
        final String badge;
        final String surfaceId;
        final String surfaceTitle;
        final List<String> pluginIds;
        final List<String> nativePackets;
        final List<String> legacyPackets;
        final String safetyNote;

        Definition(String id, String name, String tagline, String summary, String badge,
                   String surfaceId, String surfaceTitle, List<String> pluginIds,
                   List<String> nativePackets, List<String> legacyPackets, String safetyNote) {
            this.id = id;
            this.name = name;
            this.tagline = tagline;
            this.summary = summary;
            this.badge = badge;
            this.surfaceId = surfaceId;
            this.surfaceTitle = surfaceTitle;
            this.pluginIds = Collections.unmodifiableList(pluginIds);
            this.nativePackets = Collections.unmodifiableList(nativePackets);
            this.legacyPackets = Collections.unmodifiableList(legacyPackets);
            this.safetyNote = safetyNote == null ? "" : safetyNote;
        }
    }

    static final class Status {
        final Definition service;
        final String mode;
        final boolean enabled;
        final List<String> nativeMatches;
        final List<String> legacyMatches;
        final int activeChannelCount;
        final boolean remoteAnnouncedNative;

        Status(Definition service, String mode, boolean enabled, List<String> nativeMatches,
               List<String> legacyMatches, int activeChannelCount, boolean remoteAnnouncedNative) {
            this.service = service;
            this.mode = mode;
            this.enabled = enabled;
            this.nativeMatches = Collections.unmodifiableList(nativeMatches);
            this.legacyMatches = Collections.unmodifiableList(legacyMatches);
            this.activeChannelCount = activeChannelCount;
            this.remoteAnnouncedNative = remoteAnnouncedNative;
        }

        String modeTitle() {
            if (MODE_NATIVE.equals(mode)) return "Sethu native";
            if (MODE_COMPATIBLE.equals(mode)) return "Compatible";
            if (MODE_DISABLED.equals(mode)) return "Disabled";
            return "Unavailable";
        }

        String modeDetail() {
            if (MODE_NATIVE.equals(mode)) return "Using Sethu's encrypted service envelope";
            if (MODE_COMPATIBLE.equals(mode)) return "Using Sethu core compatibility channels";
            if (MODE_DISABLED.equals(mode)) return "Turned off for this device";
            return "Peer does not advertise this service";
        }
    }

    private static final List<Definition> DEFINITIONS = buildDefinitions();

    private SethuServicesSupport() {}

    private static Definition def(String id, String name, String tagline, String summary, String badge,
                                  String surfaceId, String surfaceTitle, List<String> pluginIds,
                                  List<String> nativePackets, List<String> legacyPackets, String safetyNote) {
        return new Definition(id, name, tagline, summary, badge, surfaceId, surfaceTitle,
                pluginIds, nativePackets, legacyPackets, safetyNote);
    }

    private static List<Definition> buildDefinitions() {
        List<Definition> list = new ArrayList<>();
        list.add(def("link", "Sethu Link", "Trusted discovery, pairing and presence",
                "Owns discovery, pairing trust, the encrypted LAN link and presence checks. Sethu peers exchange their service directory here; Sethu core ping remains the fallback for older Sethu peers.",
                "L", "bridge", "Bridge",
                Arrays.asList("ping"),
                Arrays.asList(NetworkPacket.TYPE_SETHU_SERVICE_STATE),
                Arrays.asList(NetworkPacket.TYPE_PING),
                null));
        list.add(def("vitals", "Sethu Vitals", "Battery, signal, connectivity and keep-awake",
                "Brings both devices' battery, cellular signal, network health and display keep-awake into one live bridge telemetry service.",
                "V", "bridge", "Bridge",
                Arrays.asList("battery", "connectivity_report", "screensaver_inhibit"),
                Arrays.asList(NetworkPacket.TYPE_SETHU_BRIDGE_METRICS),
                Arrays.asList(NetworkPacket.TYPE_BATTERY, NetworkPacket.TYPE_BATTERY_REQUEST,
                        NetworkPacket.TYPE_CONNECTIVITY_REPORT, NetworkPacket.TYPE_CONNECTIVITY_REPORT_REQUEST),
                null));
        list.add(def("clipboard", "Sethu Clipboard", "Synced clipboard timeline and OTP autofill",
                "Unifies live clipboard sync, the private 20-item Pasteboard Timeline and detected verification codes with one-tap copy and auto-clear.",
                "C", "bridge", "Bridge",
                Arrays.asList("clipboard"),
                Arrays.asList(NetworkPacket.TYPE_SETHU_PASTEBOARD_HISTORY, NetworkPacket.TYPE_SETHU_OTP),
                Arrays.asList(NetworkPacket.TYPE_CLIPBOARD, NetworkPacket.TYPE_CLIPBOARD_CONNECT),
                null));
        list.add(def("vault", "Sethu Vault", "Encrypted files, drops, SFTP and synced folders",
                "Owns chunked resumable drops, text and link sharing, Drop Shelf, Vault previews, SFTP browsing and Drop Folder sync behind one encrypted file service.",
                "D", "drop", "Drop",
                Arrays.asList("share", "sftp"),
                Arrays.asList(NetworkPacket.TYPE_SHARE_REQUEST, NetworkPacket.TYPE_SHARE_REQUEST_UPDATE),
                Arrays.asList(NetworkPacket.TYPE_SFTP, NetworkPacket.TYPE_SFTP_REQUEST),
                null));
        list.add(def("feed", "Sethu Feed", "Mirrored notifications, media previews and SMS",
                "Groups mirrored notifications by app and conversation, streams inline media previews, handles quick replies and brings SMS conversations into the same Focus Feed.",
                "F", "feed", "Feed",
                Arrays.asList("notifications", "sms"),
                Arrays.asList(NetworkPacket.TYPE_SETHU_NOTIFICATION_MEDIA, NetworkPacket.TYPE_SETHU_OTP),
                Arrays.asList(NetworkPacket.TYPE_NOTIFICATION, NetworkPacket.TYPE_NOTIFICATION_ACTION,
                        NetworkPacket.TYPE_NOTIFICATION_REPLY, NetworkPacket.TYPE_NOTIFICATION_REQUEST,
                        NetworkPacket.TYPE_SMS_MESSAGES, NetworkPacket.TYPE_SMS_REQUEST,
                        NetworkPacket.TYPE_SMS_REQUEST_CONVERSATIONS, NetworkPacket.TYPE_SMS_REQUEST_CONVERSATION,
                        NetworkPacket.TYPE_SMS_REQUEST_ATTACHMENT, NetworkPacket.TYPE_SMS_ATTACHMENT_FILE),
                null));
        list.add(def("people", "Sethu People", "Contacts, call activity and call etiquette",
                "Combines synced contacts, caller identification, incoming call state and call-time media behavior so both devices behave like one phone system.",
                "P", "feed", "Feed",
                Arrays.asList("contacts", "telephony", "pausemusic"),
                Arrays.asList(NetworkPacket.TYPE_SETHU_AUTOMATION_EVENT),
                Arrays.asList(NetworkPacket.TYPE_CONTACTS_REQUEST_ALL_UIDS_TIMESTAMPS,
                        NetworkPacket.TYPE_CONTACTS_REQUEST_VCARDS_BY_UID,
                        NetworkPacket.TYPE_CONTACTS_RESPONSE_UIDS_TIMESTAMPS,
                        NetworkPacket.TYPE_CONTACTS_RESPONSE_VCARDS,
                        NetworkPacket.TYPE_TELEPHONY, NetworkPacket.TYPE_TELEPHONY_REQUEST_MUTE),
                null));
        list.add(def("studio", "Sethu Studio", "Media, volume, remote input, presentation and Action Deck",
                "Powers the Adaptive Studio Remote: active-app context morphing, media transport, system volume, trackpad and keyboard, presenter laser, drawing canvas and allowlisted Action Deck commands with live streaming output.",
                "S", "remote", "Remote",
                Arrays.asList("mpris", "systemvolume", "mousepad", "presenter", "digitizer", "contextbridge", "runcommand"),
                Arrays.asList(NetworkPacket.TYPE_SETHU_CONTEXT_ACTIVE_APP, NetworkPacket.TYPE_SETHU_RUN_COMMAND_CANCEL),
                Arrays.asList(NetworkPacket.TYPE_MPRIS, NetworkPacket.TYPE_MPRIS_REQUEST,
                        NetworkPacket.TYPE_SYSTEM_VOLUME, NetworkPacket.TYPE_SYSTEM_VOLUME_REQUEST,
                        NetworkPacket.TYPE_MOUSEPAD_REQUEST, NetworkPacket.TYPE_MOUSEPAD_ECHO,
                        NetworkPacket.TYPE_MOUSEPAD_KEYBOARD_STATE, NetworkPacket.TYPE_PRESENTER,
                        NetworkPacket.TYPE_DIGITIZER, NetworkPacket.TYPE_DIGITIZER_SESSION,
                        NetworkPacket.TYPE_RUN_COMMAND, NetworkPacket.TYPE_RUN_COMMAND_REQUEST,
                        NetworkPacket.TYPE_RUN_COMMAND_OUTPUT),
                null));
        list.add(def("sentinel", "Sethu Sentinel", "Find phone, lock, Step Away and Context Rules",
                "Protects both devices with Find Phone, remote lock, one-tap Step Away, LAN-drop auto-lock, DND mirroring and opt-in call auto-mute.",
                "G", "safety", "Safety",
                Arrays.asList("findmyphone", "lockdevice", "automation"),
                Arrays.asList(NetworkPacket.TYPE_SETHU_AUTOMATION_EVENT, NetworkPacket.TYPE_SETHU_BRIDGE_METRICS),
                Arrays.asList(NetworkPacket.TYPE_FIND_MY_PHONE, NetworkPacket.TYPE_LOCK, NetworkPacket.TYPE_LOCK_REQUEST),
                "Destructive or system-level rules are opt-in, off by default and logged in Context Rules activity."));
        return Collections.unmodifiableList(list);
    }

    static List<Definition> definitions() {
        return DEFINITIONS;
    }

    static Definition definition(String id) {
        if (id == null) return null;
        for (Definition d : DEFINITIONS) if (id.equals(d.id)) return d;
        return null;
    }

    static Set<String> allPluginIds() {
        Set<String> ids = new HashSet<>();
        for (Definition d : DEFINITIONS) ids.addAll(d.pluginIds);
        return ids;
    }

    static Map<String, String> announcementModes() {
        Map<String, String> modes = new LinkedHashMap<>();
        for (Definition d : DEFINITIONS) modes.put(d.id, MODE_NATIVE);
        return modes;
    }

    static JSONObject buildAnnouncementJson(long timestampMs) {
        return buildAnnouncementJson(timestampMs, Collections.emptyMap());
    }

    static JSONObject buildAnnouncementJson(long timestampMs, Map<String, String> access) {
        JSONObject body = new JSONObject();
        try {
            JSONObject services = new JSONObject();
            for (Map.Entry<String, String> entry : announcementModes().entrySet()) {
                services.put(entry.getKey(), entry.getValue());
            }
            body.put("services", services);
            if (access != null && !access.isEmpty()) {
                JSONObject accessObject = new JSONObject();
                for (Map.Entry<String, String> entry : access.entrySet()) {
                    if (entry.getKey() == null || entry.getValue() == null) continue;
                    if (entry.getKey().isEmpty() || entry.getValue().isEmpty()) continue;
                    accessObject.put(entry.getKey(), entry.getValue());
                }
                body.put("access", accessObject);
            }
            body.put("timestampMs", timestampMs);
        } catch (Exception ignored) {}
        return body;
    }

    static Map<String, String> parseAccess(JSONObject body) {
        Map<String, String> result = new LinkedHashMap<>();
        if (body == null) return result;
        JSONObject access = body.optJSONObject("access");
        if (access == null) return result;
        java.util.Iterator<String> keys = access.keys();
        while (keys.hasNext()) {
            String key = keys.next();
            String value = access.optString(key, "");
            if (key != null && !key.isEmpty() && !value.isEmpty()) result.put(key, value);
        }
        return result;
    }

    static Map<String, String> parseAnnouncement(JSONObject body) {
        Map<String, String> result = new LinkedHashMap<>();
        if (body == null) return result;
        JSONObject services = body.optJSONObject("services");
        if (services == null) return result;
        java.util.Iterator<String> keys = services.keys();
        while (keys.hasNext()) {
            String key = keys.next();
            String mode = services.optString(key, "");
            if (key != null && !key.isEmpty() && !mode.isEmpty()) result.put(key, mode);
        }
        return result;
    }

    static List<Status> resolve(Set<String> peerCapabilities, boolean connected) {
        return resolve(peerCapabilities, connected, Collections.emptySet(), Collections.emptySet());
    }

    static List<Status> resolve(Set<String> peerCapabilities, boolean connected,
                                Set<String> remoteNativeServices, Set<String> disabledServiceIds) {
        Set<String> caps = peerCapabilities == null ? Collections.emptySet() : peerCapabilities;
        Set<String> remote = remoteNativeServices == null ? Collections.emptySet() : remoteNativeServices;
        Set<String> disabled = disabledServiceIds == null ? Collections.emptySet() : disabledServiceIds;
        List<Status> statuses = new ArrayList<>();
        for (Definition service : DEFINITIONS) {
            boolean enabled = !disabled.contains(service.id);
            List<String> nativeMatches = new ArrayList<>();
            for (String type : service.nativePackets) {
                if (caps.contains(type)) nativeMatches.add(type);
            }
            List<String> legacyMatches = new ArrayList<>();
            for (String type : service.legacyPackets) {
                if (caps.contains(type)) legacyMatches.add(type);
            }
            boolean remoteNative = remote.contains(service.id);
            String mode;
            if (!enabled) mode = MODE_DISABLED;
            else if (!nativeMatches.isEmpty() || remoteNative) mode = MODE_NATIVE;
            else if (!legacyMatches.isEmpty()) mode = MODE_COMPATIBLE;
            else if (connected && "link".equals(service.id) && caps.contains(NetworkPacket.TYPE_PING)) mode = MODE_COMPATIBLE;
            else mode = MODE_UNAVAILABLE;
            int active = Math.max(nativeMatches.size(), legacyMatches.size());
            statuses.add(new Status(service, mode, enabled, nativeMatches, legacyMatches, active, remoteNative));
        }
        return statuses;
    }
}
