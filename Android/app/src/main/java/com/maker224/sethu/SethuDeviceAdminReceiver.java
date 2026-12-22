package com.maker224.sethu;

import android.app.admin.DeviceAdminReceiver;

/** Device administrator used only for remote lock requests from the paired Mac. */
public final class SethuDeviceAdminReceiver extends DeviceAdminReceiver {
    @Override
    public void onEnabled(android.content.Context context, android.content.Intent intent) {
        super.onEnabled(context, intent);
        SethuCore.get(context).notifyLockAdminChanged();
    }

    @Override
    public void onDisabled(android.content.Context context, android.content.Intent intent) {
        super.onDisabled(context, intent);
        SethuCore.get(context).notifyLockAdminChanged();
    }
}
