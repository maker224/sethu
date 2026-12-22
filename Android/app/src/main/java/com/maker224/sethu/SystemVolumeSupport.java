package com.maker224.sethu;

import android.content.Context;
import android.media.AudioManager;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.util.HashMap;
import java.util.Map;

/**
 * Maps KDE Connect system volume sinks onto Android AudioManager streams.
 * Sink names are stable ("Music", "Ring", "Alarm", ...) so the paired Mac can
 * display and control them.
 */
final class SystemVolumeSupport {
    static final String[] STREAM_NAMES = new String[] {
            "Music", "Ring", "Alarm", "Notification", "Call", "System"
    };
    static final String[] STREAM_DESCRIPTIONS = new String[] {
            "Media volume", "Ringer volume", "Alarm volume",
            "Notification volume", "Call volume", "System volume"
    };
    private static final int[] STREAMS = new int[] {
            AudioManager.STREAM_MUSIC,
            AudioManager.STREAM_RING,
            AudioManager.STREAM_ALARM,
            AudioManager.STREAM_NOTIFICATION,
            AudioManager.STREAM_VOICE_CALL,
            AudioManager.STREAM_SYSTEM
    };

    private final Context app;
    private final Map<String, Integer> lastNonZeroVolumes = new HashMap<>();

    SystemVolumeSupport(Context context) {
        this.app = context.getApplicationContext();
    }

    static int streamForName(String name) {
        if (name == null) return -1;
        String trimmed = name.trim();
        for (int i = 0; i < STREAM_NAMES.length; i++) {
            if (STREAM_NAMES[i].equalsIgnoreCase(trimmed)) return STREAMS[i];
        }
        return -1;
    }

    private static int indexForName(String name) {
        if (name == null) return -1;
        String trimmed = name.trim();
        for (int i = 0; i < STREAM_NAMES.length; i++) {
            if (STREAM_NAMES[i].equalsIgnoreCase(trimmed)) return i;
        }
        return -1;
    }

    JSONArray sinkList() {
        JSONArray sinks = new JSONArray();
        AudioManager audio = (AudioManager) app.getSystemService(Context.AUDIO_SERVICE);
        if (audio == null) return sinks;
        for (int i = 0; i < STREAMS.length; i++) {
            try {
                int stream = STREAMS[i];
                int maxVolume = audio.getStreamMaxVolume(stream);
                int volume = audio.getStreamVolume(stream);
                if (maxVolume <= 0) continue;
                if (volume < 0) volume = 0;
                if (volume > maxVolume) volume = maxVolume;
                JSONObject sink = new JSONObject();
                sink.put("name", STREAM_NAMES[i]);
                sink.put("description", STREAM_DESCRIPTIONS[i]);
                sink.put("muted", volume == 0);
                sink.put("volume", volume);
                sink.put("maxVolume", maxVolume);
                sink.put("enabled", i == 0);
                sinks.put(sink);
            } catch (Exception ignored) {
            }
        }
        return sinks;
    }

    JSONObject sinkListBody() throws JSONException {
        JSONObject body = new JSONObject();
        body.put("sinkList", sinkList());
        return body;
    }

    /** Applies a volume/mute request. Returns true when any stream was changed. */
    synchronized boolean applyRequest(JSONObject body) {
        if (body == null) return false;
        String name = body.optString("name", "");
        int index = indexForName(name);
        if (index < 0) return false;
        int stream = STREAMS[index];
        String canonicalName = STREAM_NAMES[index];
        AudioManager audio = (AudioManager) app.getSystemService(Context.AUDIO_SERVICE);
        if (audio == null) return false;
        boolean changed = false;
        int maxVolume;
        int currentVolume;
        try {
            maxVolume = audio.getStreamMaxVolume(stream);
            currentVolume = audio.getStreamVolume(stream);
        } catch (Exception e) {
            return false;
        }
        if (maxVolume <= 0) return false;
        if (body.has("volume") && !body.isNull("volume")) {
            int requested = body.optInt("volume", currentVolume);
            int clamped = Math.max(0, Math.min(maxVolume, requested));
            try {
                audio.setStreamVolume(stream, clamped, 0);
                if (clamped > 0) lastNonZeroVolumes.put(canonicalName, clamped);
                changed = true;
            } catch (Exception ignored) {
            }
        }
        if (body.has("muted") && !body.isNull("muted")) {
            boolean muted = body.optBoolean("muted", false);
            try {
                int current = audio.getStreamVolume(stream);
                if (muted && current > 0) {
                    lastNonZeroVolumes.put(canonicalName, current);
                    audio.setStreamVolume(stream, 0, 0);
                    changed = true;
                } else if (!muted && current == 0) {
                    Integer saved = lastNonZeroVolumes.get(canonicalName);
                    int restore = saved == null ? Math.max(1, maxVolume / 3) : saved;
                    restore = Math.max(1, Math.min(maxVolume, restore));
                    audio.setStreamVolume(stream, restore, 0);
                    changed = true;
                }
            } catch (Exception ignored) {
            }
        }
        return changed;
    }
}
