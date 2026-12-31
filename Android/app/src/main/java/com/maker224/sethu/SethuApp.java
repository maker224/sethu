package com.maker224.sethu;

import android.app.Application;

import java.io.PrintWriter;
import java.io.StringWriter;

public final class SethuApp extends Application {
    @Override
    public void onCreate() {
        super.onCreate();
        final DiagnosticsRuntime diagnostics = DiagnosticsRuntime.get(this);
        diagnostics.beginStartup(System.currentTimeMillis());
        final Thread.UncaughtExceptionHandler previous = Thread.getDefaultUncaughtExceptionHandler();
        Thread.setDefaultUncaughtExceptionHandler((thread, throwable) -> {
            try {
                diagnostics.recordUncaughtException(thread, throwable);
            } catch (Throwable ignored) {
            }
            try {
                StringWriter trace = new StringWriter();
                throwable.printStackTrace(new PrintWriter(trace));
                String text = trace.toString();
                if (text.length() > 600) text = text.substring(0, 600);
                getSharedPreferences("sethu_diag", MODE_PRIVATE)
                        .edit().putString("last_crash", text).commit();
            } catch (Exception ignored) {
            }
            if (previous != null) {
                previous.uncaughtException(thread, throwable);
            } else {
                android.os.Process.killProcess(android.os.Process.myPid());
                System.exit(10);
            }
        });
        SethuCore.get(this).ensureStarted();
    }
}
