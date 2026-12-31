package com.maker224.sethu;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/**
 * Non-exported receiver for home-screen widget click actions. Launcher taps
 * arrive only through our immutable PendingIntents, so third-party apps cannot
 * forge Step Away / clipboard broadcasts against the exported widget provider.
 */
public final class SethuWidgetActionReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        if (context == null || intent == null || intent.getAction() == null) return;
        String action = intent.getAction();
        if (SystemSurfacesSupport.WIDGET_ACTION_CLIPBOARD.equals(action)
                || SystemSurfacesSupport.WIDGET_ACTION_FILE.equals(action)
                || SystemSurfacesSupport.WIDGET_ACTION_STEP_AWAY.equals(action)
                || SystemSurfacesSupport.WIDGET_ACTION_REMOTE.equals(action)
                || SystemSurfacesSupport.WIDGET_ACTION_RING.equals(action)) {
            SethuWidgetProvider.handleWidgetAction(context, action);
        }
    }
}
