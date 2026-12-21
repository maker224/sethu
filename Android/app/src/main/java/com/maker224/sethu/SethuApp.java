package com.maker224.sethu;

import android.app.Application;

public final class SethuApp extends Application {
    @Override
    public void onCreate() {
        super.onCreate();
        SethuCore.get(this).ensureStarted();
    }
}
