package com.maker224.sethu;

import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Iterator;
import java.util.List;

/** Safe built-in run commands offered to the paired Mac. */
final class RunCommandSupport {
    static final String KEY_RING = "ring";
    static final String KEY_VIBRATE = "vibrate";

    private RunCommandSupport() {}

    static String commandListJson() throws Exception {
        JSONObject commands = new JSONObject();
        JSONObject ring = new JSONObject();
        ring.put("name", "Ring phone");
        ring.put("command", KEY_RING);
        commands.put(KEY_RING, ring);
        JSONObject vibrate = new JSONObject();
        vibrate.put("name", "Vibrate");
        vibrate.put("command", KEY_VIBRATE);
        commands.put(KEY_VIBRATE, vibrate);
        return commands.toString();
    }

    static List<String> parseCommandNames(String json) {
        List<String> names = new ArrayList<>();
        if (json == null || json.trim().isEmpty()) return names;
        try {
            JSONObject commands = new JSONObject(json);
            Iterator<String> keys = commands.keys();
            while (keys.hasNext()) {
                String key = keys.next();
                JSONObject entry = commands.optJSONObject(key);
                String name = entry == null ? "" : entry.optString("name", "");
                names.add(name.isEmpty() ? key : name);
            }
        } catch (Exception ignored) {
        }
        return names;
    }
}
