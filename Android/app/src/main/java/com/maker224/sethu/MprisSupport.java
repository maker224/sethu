package com.maker224.sethu;

import android.content.ComponentName;
import android.content.Context;
import android.graphics.Bitmap;
import android.media.AudioManager;
import android.media.MediaMetadata;
import android.media.session.MediaController;
import android.media.session.MediaSessionManager;
import android.media.session.PlaybackState;
import android.net.Uri;
import android.os.Bundle;

import org.json.JSONException;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;

/**
 * Android MediaSession adapter for the MPRIS plugin. Reads active media
 * sessions (requires Notification access for the listener component) and
 * translates MPRIS requests to TransportControls / music stream volume.
 *
 * Album art: `supportAlbumArtPayload` is advertised as true in player-list
 * packets. When `requestNowPlaying` arrives and MediaMetadata exposes an
 * album-art bitmap (or a readable albumArtUri fallback), SethuCore sends the
 * normal state packet followed by a payload-bearing `kdeconnect.mpris` packet
 * over the TLS payload side channel.
 */
final class MprisSupport {
    static final class AlbumArt {
        final byte[] bytes;
        final String albumArtUrl;

        AlbumArt(byte[] bytes, String albumArtUrl) {
            this.bytes = bytes;
            this.albumArtUrl = albumArtUrl == null ? "" : albumArtUrl;
        }
    }
    interface Logger {
        void log(String message);
    }

    private final Context app;
    private final Logger logger;

    MprisSupport(Context context) {
        this(context, null);
    }

    MprisSupport(Context context, Logger logger) {
        this.app = context.getApplicationContext();
        this.logger = logger;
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
        List<String> players = new ArrayList<>(controllers.size());
        for (MediaController controller : controllers) {
            String pkg = controller.getPackageName();
            if (pkg != null && !pkg.isEmpty()) players.add(pkg);
        }
        String fallback = players.isEmpty() ? "" : players.get(0);
        return MprisAlbumArtSupport.buildPlayerListBody(players, fallback);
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
        String albumArtUrl = "";
        if (metadata != null) {
            title = safe(metadata.getString(MediaMetadata.METADATA_KEY_TITLE));
            if (title.isEmpty()) title = safe(metadata.getString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE));
            artist = safe(metadata.getString(MediaMetadata.METADATA_KEY_ARTIST));
            if (artist.isEmpty()) artist = safe(metadata.getString(MediaMetadata.METADATA_KEY_ALBUM_ARTIST));
            album = safe(metadata.getString(MediaMetadata.METADATA_KEY_ALBUM));
            try { durationMs = metadata.getLong(MediaMetadata.METADATA_KEY_DURATION); } catch (Exception ignored) {}
            albumArtUrl = albumArtUrl(metadata);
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
        if (!albumArtUrl.isEmpty()) body.put("albumArtUrl", albumArtUrl);
        applyShuffleAndLoopState(body, playback);
        return body;
    }

    private static String albumArtUrl(MediaMetadata metadata) {
        if (metadata == null) return "";
        String url = "";
        try { url = safe(metadata.getString(MediaMetadata.METADATA_KEY_ALBUM_ART_URI)); } catch (Exception ignored) {}
        if (url.isEmpty()) {
            try { url = safe(metadata.getString(MediaMetadata.METADATA_KEY_ART_URI)); } catch (Exception ignored) {}
        }
        return url;
    }

    /**
     * Extracts encoded PNG/JPEG album art bytes for the payload side channel.
     * Prefers the MediaMetadata bitmap (ALBUM_ART then ART), falling back to
     * reading a content/file albumArtUri through the content resolver.
     */
    AlbumArt albumArt(MediaController controller) {
        if (controller == null) return null;
        MediaMetadata metadata = null;
        try { metadata = controller.getMetadata(); } catch (Exception ignored) {}
        if (metadata == null) return null;
        String url = albumArtUrl(metadata);
        byte[] bytes = null;
        Bitmap bitmap = null;
        try { bitmap = metadata.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART); } catch (Exception ignored) {}
        if (bitmap == null) {
            try { bitmap = metadata.getBitmap(MediaMetadata.METADATA_KEY_ART); } catch (Exception ignored) {}
        }
        if (bitmap != null) bytes = encodeAlbumArtBitmap(bitmap);
        if (bytes == null && !url.isEmpty()) bytes = readAlbumArtUri(url);
        if (bytes == null || !MprisAlbumArtSupport.isValidImageBytes(bytes)) return null;
        return new AlbumArt(bytes, url);
    }

    private static byte[] encodeAlbumArtBitmap(Bitmap bitmap) {
        if (bitmap == null || bitmap.isRecycled()) return null;
        try {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            if (bitmap.hasAlpha()) {
                out.reset();
                if (bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)) {
                    byte[] png = out.toByteArray();
                    if (MprisAlbumArtSupport.isValidImageBytes(png)) return png;
                }
            }
            int[] qualities = new int[] { 85, 70, 50, 30 };
            for (int quality : qualities) {
                out.reset();
                if (!bitmap.compress(Bitmap.CompressFormat.JPEG, quality, out)) break;
                byte[] jpeg = out.toByteArray();
                if (MprisAlbumArtSupport.isValidImageBytes(jpeg)) return jpeg;
            }
        } catch (Exception ignored) {
        }
        return null;
    }

    private byte[] readAlbumArtUri(String raw) {
        if (raw == null || raw.trim().isEmpty()) return null;
        try {
            Uri uri = Uri.parse(raw.trim());
            String scheme = uri.getScheme();
            if (scheme == null) return null;
            scheme = scheme.toLowerCase(Locale.US);
            // Only local/content URIs; never fetch remote http album-art URLs here.
            if (!scheme.equals("content") && !scheme.equals("file")
                    && !scheme.equals("android.resource")) {
                return null;
            }
            try (InputStream in = app.getContentResolver().openInputStream(uri)) {
                if (in == null) return null;
                ByteArrayOutputStream out = new ByteArrayOutputStream();
                byte[] buffer = new byte[8192];
                int total = 0;
                int read;
                while ((read = in.read(buffer)) > 0) {
                    total += read;
                    if (total > MprisAlbumArtSupport.MAX_ALBUM_ART_BYTES) return null;
                    out.write(buffer, 0, read);
                }
                byte[] bytes = out.toByteArray();
                return MprisAlbumArtSupport.isValidImageBytes(bytes) ? bytes : null;
            }
        } catch (Exception e) {
            return null;
        }
    }

    /**
     * Best-effort shuffle/loop reporting. Android MediaController has no
     * direct API for either, so inspect playback extras and custom-action
     * names/extras and only report values that are clearly encoded.
     */
    private static void applyShuffleAndLoopState(JSONObject body, PlaybackState playback) {
        if (body == null || playback == null) return;
        try {
            Bundle playbackExtras = playback.getExtras();
            Boolean shuffle = shuffleFromBundle(playbackExtras);
            String loop = loopStatusFromBundle(playbackExtras);
            List<PlaybackState.CustomAction> actions = playback.getCustomActions();
            if (actions != null) {
                for (PlaybackState.CustomAction action : actions) {
                    if (action == null) continue;
                    String name = action.getAction();
                    Bundle extras = action.getExtras();
                    if (shuffle == null) shuffle = shuffleFromBundle(extras);
                    if (shuffle == null) shuffle = MprisProtocol.shuffleFromToken(name);
                    if (loop == null) loop = loopStatusFromBundle(extras);
                    if (loop == null) loop = MprisProtocol.loopStatusFromToken(name);
                }
            }
            if (shuffle != null) body.put("shuffle", shuffle.booleanValue());
            if (loop != null) body.put("loopStatus", loop);
        } catch (Exception ignored) {
        }
    }

    private static Boolean shuffleFromBundle(Bundle bundle) {
        if (bundle == null) return null;
        try {
            for (String key : bundle.keySet()) {
                if (key == null) continue;
                if (key.toLowerCase(Locale.US).contains("shuffle")) {
                    Boolean value = MprisProtocol.parseShuffleValue(bundle.get(key));
                    if (value != null) return value;
                }
            }
        } catch (Exception ignored) {
        }
        return null;
    }

    private static String loopStatusFromBundle(Bundle bundle) {
        if (bundle == null) return null;
        try {
            for (String key : bundle.keySet()) {
                if (key == null) continue;
                String lower = key.toLowerCase(Locale.US);
                if (lower.contains("repeat") || lower.contains("loop")) {
                    String value = MprisProtocol.normalizeLoopStatus(bundle.get(key));
                    if (value != null) return value;
                }
            }
        } catch (Exception ignored) {
        }
        return null;
    }

    void applyRequest(MediaController controller, JSONObject body) {
        applyRequest(controller, MprisProtocol.parseRequest(body));
    }

    void applyRequest(MediaController controller, MprisProtocol.Request request) {
        if (controller == null || request == null) return;
        if (request.action != null && !request.action.isEmpty()) {
            performAction(controller, request.action);
        }
        if (request.seekMicroseconds != null) {
            long offsetMs = MprisProtocol.seekOffsetMs(request.seekMicroseconds);
            PlaybackState state = null;
            try { state = controller.getPlaybackState(); } catch (Exception ignored) {}
            long currentMs = state == null ? 0L : Math.max(0L, state.getPosition());
            seekTo(controller, safeAddPosition(currentMs, offsetMs));
        }
        if (request.setPositionMs != null) {
            seekTo(controller, Math.max(0L, request.setPositionMs));
        }
        if (request.setVolume != null) {
            setVolumePercent(request.setVolume);
        }
        if (request.setShuffle != null) {
            boolean applied = sendShuffleCustomAction(controller, request.setShuffle);
            if (!applied && logger != null) {
                logger.log("MPRIS setShuffle ignored: player has no shuffle custom action");
            }
        }
        if (request.setLoopStatus != null) {
            boolean applied = sendLoopCustomAction(controller, request.setLoopStatus);
            if (!applied && logger != null) {
                logger.log("MPRIS setLoopStatus ignored: player has no matching repeat/loop action");
            }
        }
    }

    private static long safeAddPosition(long currentMs, long offsetMs) {
        try {
            long result = Math.addExact(currentMs, offsetMs);
            return Math.max(0L, result);
        } catch (ArithmeticException e) {
            return offsetMs > 0 ? Long.MAX_VALUE : 0L;
        }
    }

    private static List<String> customActionNames(MediaController controller) {
        List<String> names = new ArrayList<>();
        try {
            PlaybackState state = controller.getPlaybackState();
            if (state == null) return names;
            List<PlaybackState.CustomAction> actions = state.getCustomActions();
            if (actions == null) return names;
            for (PlaybackState.CustomAction action : actions) {
                if (action != null && action.getAction() != null) names.add(action.getAction());
            }
        } catch (Exception ignored) {
        }
        return names;
    }

    private boolean sendShuffleCustomAction(MediaController controller, boolean shuffle) {
        try {
            String chosen = MprisProtocol.selectCustomActionForShuffle(
                    customActionNames(controller), shuffle);
            return sendCustomAction(controller, chosen);
        } catch (Exception e) {
            return false;
        }
    }

    private boolean sendLoopCustomAction(MediaController controller, String status) {
        try {
            String chosen = MprisProtocol.selectCustomActionForLoop(
                    customActionNames(controller), status);
            return sendCustomAction(controller, chosen);
        } catch (Exception e) {
            return false;
        }
    }

    private static boolean sendCustomAction(MediaController controller, String actionName) {
        if (controller == null || actionName == null || actionName.isEmpty()) return false;
        try {
            PlaybackState state = controller.getPlaybackState();
            if (state != null && state.getCustomActions() != null) {
                for (PlaybackState.CustomAction action : state.getCustomActions()) {
                    if (action != null && actionName.equals(action.getAction())) {
                        MediaController.TransportControls controls = controller.getTransportControls();
                        if (controls == null) return false;
                        Bundle extras = action.getExtras();
                        controls.sendCustomAction(actionName,
                                extras == null ? new Bundle() : new Bundle(extras));
                        return true;
                    }
                }
            }
        } catch (Exception ignored) {
        }
        return false;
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
