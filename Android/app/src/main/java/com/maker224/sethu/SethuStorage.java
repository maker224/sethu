package com.maker224.sethu;

import android.content.Context;
import android.os.Environment;

import java.io.File;
import java.util.ArrayList;
import java.util.LinkedHashSet;
import java.util.List;

/** Shared app storage locations used by core and the read-only file provider. */
final class SethuStorage {
    private SethuStorage() {}

    /**
     * Primary app-scoped Downloads folder where files received from paired
     * devices are saved. Kept in one place so the UI, SFTP root and file
     * provider agree.
     */
    static File shareDownloadDirectory(Context app) {
        File dir = null;
        try {
            dir = app.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS);
        } catch (Exception ignored) {
        }
        if (dir == null) dir = new File(app.getFilesDir(), "Downloads");
        if (!dir.exists()) {
            try {
                dir.mkdirs();
            } catch (Exception ignored) {
            }
        }
        return dir;
    }

    /**
     * Ordered destination fallbacks for received files. External app storage is
     * preferred, but some devices/flavors can fail to mount or write there; the
     * internal app Downloads folder (and cache as a last resort) keep receiving
     * working and are served by the same file provider.
     */
    static List<File> receiveDirectories(Context app) {
        LinkedHashSet<File> dirs = new LinkedHashSet<>();
        try {
            dirs.add(shareDownloadDirectory(app));
        } catch (Exception ignored) {
        }
        try {
            dirs.add(new File(app.getFilesDir(), "Downloads"));
        } catch (Exception ignored) {
        }
        try {
            dirs.add(new File(app.getCacheDir(), "Received"));
        } catch (Exception ignored) {
        }
        return new ArrayList<>(dirs);
    }
}
