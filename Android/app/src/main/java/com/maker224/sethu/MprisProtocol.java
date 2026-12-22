package com.maker224.sethu;

import org.json.JSONObject;

import java.util.Iterator;
import java.util.List;
import java.util.Locale;

/**
 * Pure Java parsing/selection helpers for the MPRIS plugin. Kept free of
 * Android framework classes so request casing and shuffle/loop fallbacks can
 * be unit-tested on the JVM against the exact keys the macOS plugin sends.
 */
final class MprisProtocol {
    static final String LOOP_NONE = "None";
    static final String LOOP_TRACK = "Track";
    static final String LOOP_PLAYLIST = "Playlist";

    private MprisProtocol() {}

    /** Parsed `kdeconnect.mpris.request` body (nullable fields mean "absent"). */
    static final class Request {
        final String player;
        final Boolean requestPlayerList;
        final Boolean requestNowPlaying;
        final Boolean requestVolume;
        final String action;
        final Long seekMicroseconds;
        final Long setPositionMs;
        final Integer setVolume;
        final Boolean setShuffle;
        final String setLoopStatus;
        final String albumArtUrl;

        Request(
                String player,
                Boolean requestPlayerList,
                Boolean requestNowPlaying,
                Boolean requestVolume,
                String action,
                Long seekMicroseconds,
                Long setPositionMs,
                Integer setVolume,
                Boolean setShuffle,
                String setLoopStatus,
                String albumArtUrl) {
            this.player = player == null ? "" : player;
            this.requestPlayerList = requestPlayerList;
            this.requestNowPlaying = requestNowPlaying;
            this.requestVolume = requestVolume;
            this.action = action;
            this.seekMicroseconds = seekMicroseconds;
            this.setPositionMs = setPositionMs;
            this.setVolume = setVolume;
            this.setShuffle = setShuffle;
            this.setLoopStatus = setLoopStatus;
            this.albumArtUrl = albumArtUrl;
        }

        boolean wantsRequestPlayerList() {
            return Boolean.TRUE.equals(requestPlayerList);
        }

        boolean wantsRequestNowPlaying() {
            return Boolean.TRUE.equals(requestNowPlaying);
        }

        boolean wantsRequestVolume() {
            return Boolean.TRUE.equals(requestVolume);
        }
    }

    static Request parseRequest(JSONObject body) {
        if (body == null) {
            return new Request("", null, null, null, null, null, null, null, null, null, null);
        }
        String player = stringValue(find(body, "player"));
        Boolean requestPlayerList = booleanValue(find(body, "requestPlayerList"));
        Boolean requestNowPlaying = booleanValue(find(body, "requestNowPlaying"));
        Boolean requestVolume = booleanValue(find(body, "requestVolume"));
        String action = stringValue(find(body, "action"));
        Long seekMicroseconds = longValue(find(body, "Seek"));
        Long setPositionMs = longValue(find(body, "SetPosition"));
        Long volumeLong = longValue(find(body, "setVolume"));
        Integer setVolume = null;
        if (volumeLong != null) {
            if (volumeLong < Integer.MIN_VALUE) setVolume = Integer.MIN_VALUE;
            else if (volumeLong > Integer.MAX_VALUE) setVolume = Integer.MAX_VALUE;
            else setVolume = volumeLong.intValue();
        }
        Boolean setShuffle = booleanValue(find(body, "setShuffle"));
        String setLoopStatus = stringValue(find(body, "setLoopStatus"));
        String albumArtUrl = stringValue(find(body, "albumArtUrl"));
        return new Request(
                player,
                requestPlayerList,
                requestNowPlaying,
                requestVolume,
                action,
                seekMicroseconds,
                setPositionMs,
                setVolume,
                setShuffle,
                setLoopStatus,
                albumArtUrl);
    }

    /** Looks up a field by exact name, common aliases, then case-insensitively. */
    private static Object find(JSONObject body, String canonical, String... aliases) {
        if (body.has(canonical) && !body.isNull(canonical)) {
            Object value = body.opt(canonical);
            if (value != null && value != JSONObject.NULL) return value;
        }
        for (String alias : aliases) {
            if (body.has(alias) && !body.isNull(alias)) {
                Object value = body.opt(alias);
                if (value != null && value != JSONObject.NULL) return value;
            }
        }
        try {
            Iterator<String> keys = body.keys();
            while (keys.hasNext()) {
                String key = keys.next();
                if (key != null && key.equalsIgnoreCase(canonical)
                        && !body.isNull(key)) {
                    Object value = body.opt(key);
                    if (value != null && value != JSONObject.NULL) return value;
                }
            }
        } catch (Exception ignored) {
        }
        return null;
    }

    private static String stringValue(Object raw) {
        if (raw instanceof String) return (String) raw;
        return null;
    }

    private static Boolean booleanValue(Object raw) {
        if (raw instanceof Boolean) return (Boolean) raw;
        if (raw instanceof Number) {
            double value = ((Number) raw).doubleValue();
            if (Double.isNaN(value)) return null;
            return value != 0.0;
        }
        if (raw instanceof String) {
            String value = ((String) raw).trim().toLowerCase(Locale.US);
            if (value.equals("true") || value.equals("1") || value.equals("yes")
                    || value.equals("on") || value.equals("enabled")) {
                return Boolean.TRUE;
            }
            if (value.equals("false") || value.equals("0") || value.equals("no")
                    || value.equals("off") || value.equals("disabled")) {
                return Boolean.FALSE;
            }
        }
        return null;
    }

    private static Long longValue(Object raw) {
        if (raw instanceof Number) {
            Number number = (Number) raw;
            if (raw instanceof Float || raw instanceof Double) {
                double value = number.doubleValue();
                if (!Double.isFinite(value)) return null;
                if (value > Long.MAX_VALUE || value < Long.MIN_VALUE) return null;
                return (long) value;
            }
            try {
                return number.longValue();
            } catch (Exception e) {
                return null;
            }
        }
        if (raw instanceof String) {
            try {
                return Long.parseLong(((String) raw).trim());
            } catch (Exception e) {
                return null;
            }
        }
        return null;
    }

    static long seekOffsetMs(long offsetMicroseconds) {
        return offsetMicroseconds / 1000L;
    }

    /**
     * Adds playback timeline fields to a `kdeconnect.mpris` state body.
     * KDE Connect uses milliseconds for `pos` and `length` (only `Seek`
     * offsets are microseconds), matching the macOS peer and official clients.
     */
    static void putPlaybackTiming(JSONObject body, long positionMs, long lengthMs)
            throws org.json.JSONException {
        if (body == null) return;
        body.put("pos", Math.max(0L, positionMs));
        if (lengthMs > 0) body.put("length", Math.max(0L, lengthMs));
    }

    static Boolean parseShuffleValue(Object raw) {
        return booleanValue(raw);
    }

    static String normalizeLoopStatus(Object raw) {
        if (raw instanceof String) return normalizeLoopStatus((String) raw);
        if (raw instanceof Boolean) {
            return Boolean.FALSE.equals(raw) ? LOOP_NONE : null;
        }
        if (raw instanceof Number) {
            double value = ((Number) raw).doubleValue();
            if (value == 0.0) return LOOP_NONE;
            if (value == 1.0) return LOOP_TRACK;
            if (value == 2.0) return LOOP_PLAYLIST;
        }
        return null;
    }

    static String normalizeLoopStatus(String raw) {
        if (raw == null) return null;
        String value = raw.trim().toLowerCase(Locale.US)
                .replace('-', '_').replace(' ', '_');
        if (value.isEmpty()) return null;
        if (value.equals("none") || value.equals("off") || value.equals("disabled")
                || value.equals("false") || value.equals("0")
                || hasWord(value, "none") || hasWord(value, "off")) {
            return LOOP_NONE;
        }
        if (value.equals("track") || value.equals("one") || value.equals("single")
                || hasWord(value, "track") || hasWord(value, "one") || hasWord(value, "single")) {
            return LOOP_TRACK;
        }
        if (value.equals("playlist") || value.equals("all") || value.equals("queue")
                || hasWord(value, "playlist") || hasWord(value, "all") || hasWord(value, "queue")) {
            return LOOP_PLAYLIST;
        }
        return null;
    }

    static Boolean shuffleFromToken(String token) {
        if (token == null) return null;
        String value = token.trim().toLowerCase(Locale.US)
                .replace('-', '_').replace(' ', '_');
        if (!value.contains("shuffle")) return null;
        if (hasWord(value, "off") || hasWord(value, "disabled") || hasWord(value, "false")) {
            return Boolean.FALSE;
        }
        if (hasWord(value, "on") || hasWord(value, "enabled") || hasWord(value, "true")) {
            return Boolean.TRUE;
        }
        return null;
    }

    static String loopStatusFromToken(String token) {
        if (token == null) return null;
        String value = token.trim().toLowerCase(Locale.US)
                .replace('-', '_').replace(' ', '_');
        if (!value.contains("repeat") && !value.contains("loop")) return null;
        return normalizeLoopStatus(value);
    }

    /**
     * Picks a custom action for a shuffle request: an explicit ON/OFF action
     * matching the requested state, else a generic shuffle action when present.
     */
    static String selectCustomActionForShuffle(List<String> actionNames, boolean shuffle) {
        if (actionNames == null || actionNames.isEmpty()) return null;
        String generic = null;
        for (String name : actionNames) {
            if (name == null) continue;
            String lower = name.toLowerCase(Locale.US);
            if (!lower.contains("shuffle")) continue;
            Boolean state = shuffleFromToken(name);
            if (state != null && state.booleanValue() == shuffle) return name;
            if (state == null && generic == null) generic = name;
        }
        return generic;
    }

    /**
     * Picks a custom action for a loop request only when its name carries the
     * requested mode (e.g. REPEAT_ALL / REPEAT_ONE / REPEAT_OFF).
     */
    static String selectCustomActionForLoop(List<String> actionNames, String status) {
        if (actionNames == null || actionNames.isEmpty()) return null;
        String wanted = normalizeLoopStatus(status);
        if (wanted == null) return null;
        for (String name : actionNames) {
            if (name == null) continue;
            String lower = name.toLowerCase(Locale.US);
            if (!lower.contains("repeat") && !lower.contains("loop")) continue;
            String state = loopStatusFromToken(name);
            if (wanted.equals(state)) return name;
        }
        return null;
    }

    private static boolean hasWord(String value, String word) {
        int index = 0;
        while (index <= value.length() - word.length()) {
            int found = value.indexOf(word, index);
            if (found < 0) return false;
            boolean leftOk = found == 0 || !Character.isLetterOrDigit(value.charAt(found - 1));
            int end = found + word.length();
            boolean rightOk = end == value.length() || !Character.isLetterOrDigit(value.charAt(end));
            if (leftOk && rightOk) return true;
            index = end;
        }
        return false;
    }
}
