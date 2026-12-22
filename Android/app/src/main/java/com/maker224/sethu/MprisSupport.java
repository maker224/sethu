package com.maker224.sethu;

import android.content.ComponentName;
import android.content.Context;
import android.media.AudioManager;
import android.media.MediaMetadata;
import android.media.session.MediaController;
import android.media.session.MediaSessionManager;
import android.media.session.PlaybackState;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;

/**
 * Android MediaSession adapter for the MPRIS plugin. Reads active media
 * sessions (requires Notification access for the listener component) and
 * translates MPRIS requests to TransportControls / music stream volume.
 */
final class MprisSupport {
    private final Context app;

    MprisSupport(Context context) {
        this.app = context.getApplicationContext();
    }

    List<MediaController> activeControllers() {
        try {
            MediaSessionManager manager = (MediaSessionManager) app.getSystemService(Context.MEDIA_SESSION_SERVICE);
            if (manager == null) return Collections.emptyList();
            ComponentName listener = new ComponentName(app, SethuNotificationListener.class);
            List<MediaController> sessions;
            try {
                sessions = manager.getActiveSessions(listener);
            } catch (SecurityException e) {
                return Collections.emptyList();
            } catch (Exception e) {
                return Collections.emptyList();
            }
            if (sessions == null || sessions.isEmpty()) return Collections.emptyList();
            List<MediaController> sorted = new ArrayList<>(sessions);
            Collections.sort(sorted, new Comparator<MediaController>() {
                @Override
                public int compare(MediaController a, MediaController b) {
                    String pa = a == null || a.getPackageName() == null ? "" : a.getPackageName();
                    String pb = b == null || b.getPackageName() == null ? "" : b.getPackageName();
                    return pa.compareTo(pb);
                }
            });
            LinkedHashMap<String, MediaController> unique = new LinkedHashMap<>();
            for (MediaController controller : sorted) {
                if (controller == null) continue;
                String pkg = controller.getPackageName();
                if (pkg == null || pkg.isEmpty() || unique.containsKey(pkg)) continue;
                unique.put(pkg, controller);
            }
            return new ArrayList<>(unique.values());
        } catch (Exception e) {
            return Collections.emptyList();
        }
    }

    JSONObject playerListBody() throws JSONException {
        List<MediaController> controllers = activeControllers();
        JSONArray players = new JSONArray();
        for (MediaController controller : controllers) {
            players.put(controller.getPackageName());
        }
        JSONObject body = new JSONObject();
        body.put("playerList", players);
        body.put("fallbackPlayer", controllers.isEmpty() ? "" : controllers.get(0).getPackageName());
        body.put("supportAlbumArtPayload", false);
        return body;
    }

    MediaController findController(String player) {
        List<MediaController> controllers = activeControllers();
        if (controllers.isEmpty()) return null;
        if (player == null || player.trim().isEmpty()) return controllers.get(0);
        for (MediaController controller : controllers) {
            if (player.equals(controller.getPackageName())) return controller;
        }
        return null;
    }

    JSONObject stateBody(MediaController controller) throws JSONException {
        JSONObject body = new JSONObject();
        String player = controller.getPackageName() == null ? "" : controller.getPackageName();
        body.put("player", player);
        MediaMetadata metadata = null;
        PlaybackState playback = null;
        try { metadata = controller.getMetadata(); } catch (Exception ignored) {}
        try { playback = controller.getPlaybackState(); } catch (Exception ignored) {}

        String title = "";
        String artist = "";
        String album = "";
        long durationMs = 0L;
        if (metadata != null) {
            title = safe(metadata.getString(MediaMetadata.METADATA_KEY_TITLE));
            if (title.isEmpty()) title = safe(metadata.getString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE));
            artist = safe(metadata.getString(MediaMetadata.METADATA_KEY_ARTIST));
            if (artist.isEmpty()) artist = safe(metadata.getString(MediaMetadata.METADATA_KEY_ALBUM_ARTIST));
            album = safe(metadata.getString(MediaMetadata.METADATA_KEY_ALBUM));
            try { durationMs = metadata.getLong(MediaMetadata.METADATA_KEY_DURATION); } catch (Exception ignored) {}
        }
        boolean isPlaying = playback != null && playback.getState() == PlaybackState.STATE_PLAYING;
        long positionMs = playback == null ? 0L : Math.max(0L, playback.getPosition());
        body.put("title", title);
        body.put("artist", artist);
        body.put("album", album);
        String nowPlaying = !artist.isEmpty() && !title.isEmpty()
                ? artist + " - " + title
                : (!title.isEmpty() ? title : artist);
        body.put("nowPlaying", nowPlaying);
        body.put("isPlaying", isPlaying);
        body.put("pos", positionMs * 1000L);
        if (durationMs > 0) body.put("length", durationMs * 1000L);
        long actions = playback == null ? 0L : playback.getActions();
        body.put("canPause", (actions & PlaybackState.ACTION_PAUSE) != 0);
        body.put("canPlay", (actions & PlaybackState.ACTION_PLAY) != 0);
        body.put("canStop", (actions & PlaybackState.ACTION_STOP) != 0);
        body.put("canGoNext", (actions & PlaybackState.ACTION_SKIP_TO_NEXT) != 0);
        body.put("canGoPrevious", (actions & PlaybackState.ACTION_SKIP_TO_PREVIOUS) != 0);
        body.put("canFastForward", (actions & PlaybackState.ACTION_FAST_FORWARD) != 0);
        body.put("canRewind", (actions & PlaybackState.ACTION_REWIND) != 0);
        body.put("canSeek", (actions & PlaybackState.ACTION_SEEK_TO) != 0);
        if (playback != null && playback.getPlaybackSpeed() > 0f) {
            body.put("rate", playback.getPlaybackSpeed());
        }
        body.put("volume", currentVolumePercent());
        return body;
    }

    void applyRequest(MediaController controller, JSONObject body) {
        if (controller == null || body == null) return;
        String action = body.optString("action", "");
        if (!action.isEmpty()) performAction(controller, action);
        if (body.has("Seek") && !body.isNull("Seek")) {
            long offsetMs = body.optLong("Seek", 0L) / 1000L;
            PlaybackState state = null;
            try { state = controller.getPlaybackState(); } catch (Exception ignored) {}
            long currentMs = state == null ? 0L : Math.max(0L, state.getPosition());
            seekTo(controller, Math.max(0L, currentMs + offsetMs));
        }
        if (body.has("SetPosition") && !body.isNull("SetPosition")) {
            seekTo(controller, Math.max(0L, body.optLong("SetPosition", 0L)));
        }
        if (body.has("setVolume") && !body.isNull("setVolume")) {
            setVolumePercent(body.optInt("setVolume", 0));
        }
        // setShuffle / setLoopStatus are not exposed by MediaController; ignored.
    }

    void performAction(MediaController controller, String action) {
        if (controller == null || action == null) return;
        try {
            MediaController.TransportControls controls = controller.getTransportControls();
            if (controls == null) return;
            switch (action) {
                case "Pause":
                    controls.pause();
                    break;
                case "Play":
                    controls.play();
                    break;
                case "PlayPause": {
                    PlaybackState state = controller.getPlaybackState();
                    if (state != null && state.getState() == PlaybackState.STATE_PLAYING) {
                        controls.pause();
                    } else {
                        controls.play();
                    }
                    break;
                }
                case "Stop":
                    controls.stop();
                    break;
                case "Next":
                    controls.skipToNext();
                    break;
                case "Previous":
                    controls.skipToPrevious();
                    break;
                default:
                    break;
            }
        } catch (Exception ignored) {
        }
    }

    private void seekTo(MediaController controller, long positionMs) {
        try {
            MediaController.TransportControls controls = controller.getTransportControls();
            if (controls != null) controls.seekTo(Math.max(0L, positionMs));
        } catch (Exception ignored) {
        }
    }

    private int currentVolumePercent() {
        try {
            AudioManager audio = (AudioManager) app.getSystemService(Context.AUDIO_SERVICE);
            if (audio == null) return 0;
            int max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC);
            int current = audio.getStreamVolume(AudioManager.STREAM_MUSIC);
            if (max <= 0) return 0;
            return Math.max(0, Math.min(100, (int) Math.round(current * 100.0 / max)));
        } catch (Exception e) {
            return 0;
        }
    }

    private void setVolumePercent(int percent) {
        try {
            AudioManager audio = (AudioManager) app.getSystemService(Context.AUDIO_SERVICE);
            if (audio == null) return;
            int max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC);
            if (max <= 0) return;
            int clamped = Math.max(0, Math.min(100, percent));
            int value = (int) Math.round(clamped * max / 100.0);
            audio.setStreamVolume(AudioManager.STREAM_MUSIC, Math.max(0, Math.min(max, value)), 0);
        } catch (Exception ignored) {
        }
    }

    private static String safe(CharSequence value) {
        return value == null ? "" : value.toString().trim();
    }
}
