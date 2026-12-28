package com.maker224.sethu;

import android.app.Activity;
import android.content.ClipData;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;

import java.util.Collection;

/**
 * Lightweight Share Sheet target ("Send to Sethu Handoff"). Accepts text,
 * URLs, screenshots, photos and single/multiple files from any app, queues
 * immediately (offline-safe) and finishes without opening the full UI.
 */
public final class HandoffShareActivity extends Activity {
    private int pendingHandoffs = 0;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        handle(getIntent());
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        handle(intent);
    }

    private void handle(Intent intent) {
        if (intent == null) {
            finishIfIdle();
            return;
        }
        String action = intent.getAction();
        if (!Intent.ACTION_SEND.equals(action) && !Intent.ACTION_SEND_MULTIPLE.equals(action)) {
            finishIfIdle();
            return;
        }
        HandoffSupport.ShareIntentPayload payload = buildPayload(intent);
        SethuCore core = SethuCore.get(this);
        core.ensureStarted();
        try {
            startForegroundService(new Intent(this, SethuForegroundService.class));
        } catch (Exception ignored) {
        }
        pendingHandoffs++;
        final Runnable done = () -> runOnUiThread(() -> {
            pendingHandoffs = Math.max(0, pendingHandoffs - 1);
            finishIfIdle();
        });
        try {
            // Stay transparently alive until URI streams are copied and items
            // are queued; finishing early can revoke temporary read grants.
            core.enqueueHandoffFromShare(payload, done);
        } catch (Exception e) {
            pendingHandoffs = Math.max(0, pendingHandoffs - 1);
            finishIfIdle();
        }
    }

    private void finishIfIdle() {
        if (pendingHandoffs == 0 && !isFinishing()) finish();
    }

    static HandoffSupport.ShareIntentPayload buildPayload(Intent intent) {
        HandoffSupport.ShareIntentPayload payload = new HandoffSupport.ShareIntentPayload();
        if (intent == null) return payload;
        String action = intent.getAction();
        payload.action = action == null ? "" : action;
        String type = intent.getType();
        payload.mimeType = type == null ? "" : type;
        CharSequence text = intent.getCharSequenceExtra(Intent.EXTRA_TEXT);
        if (text != null) payload.text = text.toString();
        CharSequence subject = intent.getCharSequenceExtra(Intent.EXTRA_SUBJECT);
        if (subject != null) payload.subject = subject.toString();

        Bundle extras = intent.getExtras();
        if (extras != null) addStreamValue(payload, extras.get(Intent.EXTRA_STREAM));

        ClipData clip = intent.getClipData();
        if (clip != null) {
            for (int i = 0; i < clip.getItemCount(); i++) {
                ClipData.Item item = clip.getItemAt(i);
                if (item == null) continue;
                Uri uri = item.getUri();
                if (uri != null) {
                    String value = uri.toString();
                    if (!value.isEmpty()) payload.clipUris.add(value);
                }
                CharSequence clipText = item.getText();
                if (clipText != null && clipText.toString().trim().length() > 0) {
                    payload.clipTexts.add(clipText.toString());
                }
            }
        }
        return payload;
    }

    private static void addStreamValue(HandoffSupport.ShareIntentPayload payload, Object value) {
        if (value == null) return;
        if (value instanceof Uri) {
            payload.streamUris.add(value.toString());
            return;
        }
        if (value instanceof String) {
            String raw = ((String) value).trim();
            if (!raw.isEmpty()) {
                payload.streamUris.add(raw);
            }
            return;
        }
        if (value instanceof Collection<?>) {
            for (Object item : (Collection<?>) value) addStreamValue(payload, item);
            return;
        }
        if (value instanceof Object[]) {
            for (Object item : (Object[]) value) addStreamValue(payload, item);
        }
    }
}
