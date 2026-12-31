package com.maker224.sethu;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.res.Configuration;
import android.os.Bundle;
import android.view.View;
import android.widget.RemoteViews;
import android.widget.Toast;

/**
 * Frosted-glass home screen widget for the Sethu Bridge. Compact 2x2 and
 * expanded 4x2 layouts are chosen by widget width. Updates are pushed only
 * when SethuCore's connection / transfer / metrics state signature changes;
 * updatePeriodMillis is 0 to avoid periodic polling.
 */
public final class SethuWidgetProvider extends AppWidgetProvider {
    static final String ACTION_STATE = "com.maker224.sethu.widget.STATE";
    private static final Object STATE_LOCK = new Object();

    static void publishStateIfChanged(Context context, String stateJson) {
        if (context == null || stateJson == null) return;
        Context appContext = context.getApplicationContext();
        SharedPreferences prefs = appContext.getSharedPreferences(
                SystemSurfacesSupport.PREFS_WIDGET, Context.MODE_PRIVATE);
        String signature = SystemSurfacesSupport.widgetChangeSignature(stateJson);
        synchronized (STATE_LOCK) {
            String previousSignature = prefs.getString(SystemSurfacesSupport.KEY_WIDGET_SIGNATURE, "");
            String previousState = prefs.getString(SystemSurfacesSupport.KEY_WIDGET_STATE, "");
            if (signature.equals(previousSignature) && !previousState.isEmpty()) return;
            prefs.edit()
                    .putString(SystemSurfacesSupport.KEY_WIDGET_STATE, stateJson)
                    .putString(SystemSurfacesSupport.KEY_WIDGET_SIGNATURE, signature)
                    .apply();
        }
        // Same-process direct update; no exported broadcast is needed.
        updateAll(appContext, stateJson);
    }

    static String storedStateJson(Context context) {
        return context.getApplicationContext()
                .getSharedPreferences(SystemSurfacesSupport.PREFS_WIDGET, Context.MODE_PRIVATE)
                .getString(SystemSurfacesSupport.KEY_WIDGET_STATE, "");
    }

    @Override
    public void onUpdate(Context context, AppWidgetManager appWidgetManager, int[] appWidgetIds) {
        super.onUpdate(context, appWidgetManager, appWidgetIds);
        String state = storedStateJson(context);
        for (int widgetId : appWidgetIds) {
            updateWidget(context, appWidgetManager, widgetId, state);
        }
    }

    @Override
    public void onAppWidgetOptionsChanged(Context context, AppWidgetManager appWidgetManager,
                                          int appWidgetId, Bundle newOptions) {
        super.onAppWidgetOptionsChanged(context, appWidgetManager, appWidgetId, newOptions);
        updateWidget(context, appWidgetManager, appWidgetId, storedStateJson(context));
    }

    @Override
    public void onReceive(Context context, Intent intent) {
        // This receiver is exported so the system AppWidget host can deliver
        // APPWIDGET_UPDATE. Never execute privileged custom actions from an
        // arbitrary broadcast here; widget clicks target the non-exported
        // SethuWidgetActionReceiver via immutable PendingIntents.
        if (intent != null && intent.getAction() != null
                && ACTION_STATE.equals(intent.getAction())) {
            if (context.getPackageName().equals(intent.getPackage())) {
                updateAll(context, storedStateJson(context));
            }
            return;
        }
        super.onReceive(context, intent);
    }

    private static void updateAll(Context context, String stateJson) {
        try {
            AppWidgetManager manager = AppWidgetManager.getInstance(context);
            ComponentName component = new ComponentName(context, SethuWidgetProvider.class);
            int[] ids = manager.getAppWidgetIds(component);
            for (int id : ids) updateWidget(context, manager, id, stateJson);
        } catch (Exception ignored) {}
    }

    private static void updateWidget(Context context, AppWidgetManager manager,
                                     int widgetId, String stateJson) {
        SystemSurfacesSupport.WidgetState state = SystemSurfacesSupport.WidgetState.fromJson(stateJson);
        int minWidth = 0;
        try {
            minWidth = manager.getAppWidgetOptions(widgetId)
                    .getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0);
        } catch (Exception ignored) {}
        boolean wide = minWidth >= 220;
        int layout = wide ? R.layout.widget_sethu_wide : R.layout.widget_sethu_small;
        RemoteViews views = new RemoteViews(context.getPackageName(), layout);

        boolean dark = (context.getResources().getConfiguration().uiMode
                & Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES;
        views.setInt(R.id.widget_root, "setBackgroundResource",
                dark ? R.drawable.widget_bg_dark : R.drawable.widget_bg_light);
        int textColor = dark ? 0xFFF8FAFC : 0xFF0F172A;
        int mutedColor = dark ? 0xFFCBD5E1 : 0xFF475569;
        boolean online = state.connected && state.paired;

        views.setTextViewText(R.id.widget_peer, state.peerName);
        views.setTextColor(R.id.widget_peer, textColor);
        views.setTextViewText(R.id.widget_status, state.statusText);
        views.setTextColor(R.id.widget_status, online ? 0xFF22C55E : mutedColor);
        views.setTextViewText(R.id.widget_last_seen, state.lastSeenText(System.currentTimeMillis()));
        views.setTextColor(R.id.widget_last_seen, mutedColor);
        views.setTextViewText(R.id.widget_metrics, state.metricsText());
        views.setTextColor(R.id.widget_metrics, mutedColor);

        views.setOnClickPendingIntent(R.id.widget_action_clipboard,
                widgetPendingIntent(context, SystemSurfacesSupport.WIDGET_ACTION_CLIPBOARD, 11));
        views.setOnClickPendingIntent(R.id.widget_action_file,
                widgetPendingIntent(context, SystemSurfacesSupport.WIDGET_ACTION_FILE, 12));
        views.setOnClickPendingIntent(R.id.widget_action_stepaway,
                widgetPendingIntent(context, SystemSurfacesSupport.WIDGET_ACTION_STEP_AWAY, 13));
        views.setOnClickPendingIntent(R.id.widget_action_ring,
                widgetPendingIntent(context, SystemSurfacesSupport.WIDGET_ACTION_RING, 15));
        if (wide) {
            views.setOnClickPendingIntent(R.id.widget_action_remote,
                    widgetPendingIntent(context, SystemSurfacesSupport.WIDGET_ACTION_REMOTE, 14));
            views.setTextViewText(R.id.widget_action_ring, state.ringLabel);
        } else {
            views.setContentDescription(R.id.widget_action_ring, state.ringLabel);
        }
        try {
            manager.updateAppWidget(widgetId, views);
        } catch (Exception ignored) {}
    }

    private static PendingIntent widgetPendingIntent(Context context, String action, int requestCode) {
        Intent intent = new Intent(context, SethuWidgetActionReceiver.class).setAction(action);
        return PendingIntent.getBroadcast(context, requestCode, intent,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }

    static void handleWidgetAction(Context context, String action) {
        SethuCore core = SethuCore.get(context);
        core.ensureStarted();
        switch (action) {
            case SystemSurfacesSupport.WIDGET_ACTION_CLIPBOARD: {
                if (!core.pushCachedClipboardToMac()) {
                    toast(context, "Open Sethu and copy text first, then tap again");
                }
                break;
            }
            case SystemSurfacesSupport.WIDGET_ACTION_STEP_AWAY: {
                SethuState.UiSnapshot snapshot = core.getSnapshot();
                String peerId = snapshot.bridge == null ? "" : snapshot.bridge.peerId;
                boolean sent = peerId != null && !peerId.isEmpty() && core.sendStepAway(peerId);
                if (!sent) toast(context, "Enable Step Away Lock in Sethu Bridge first");
                break;
            }
            case SystemSurfacesSupport.WIDGET_ACTION_RING: {
                SethuState.UiSnapshot snapshot = core.getSnapshot();
                String peerId = snapshot.bridge == null ? "" : snapshot.bridge.peerId;
                if (peerId == null || peerId.isEmpty()) {
                    toast(context, "Connect and pair a device first");
                } else {
                    SystemSurfacesSupport.WidgetState state = SystemSurfacesSupport.WidgetState.fromJson(
                            storedStateJson(context));
                    core.sendFindMyPhone(peerId);
                    toast(context, state.ringLabel);
                }
                break;
            }
            case SystemSurfacesSupport.WIDGET_ACTION_REMOTE:
                launchMain(context, false, "remote");
                break;
            case SystemSurfacesSupport.WIDGET_ACTION_FILE:
            default:
                launchMain(context, true, null);
                break;
        }
    }

    static void launchMain(Context context, boolean openDrop, String tab) {
        try {
            Intent intent = new Intent(context, MainActivity.class)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
            if (openDrop) intent.putExtra(SystemSurfacesSupport.EXTRA_OPEN_DROP, true);
            if (tab != null) intent.putExtra(SystemSurfacesSupport.EXTRA_OPEN_TAB, tab);
            context.startActivity(intent);
        } catch (Exception ignored) {}
    }

    static void toast(Context context, String message) {
        try {
            Toast.makeText(context, message, Toast.LENGTH_SHORT).show();
        } catch (Exception ignored) {}
    }
}
