package com.maker224.sethu;

import android.content.Context;
import android.os.Environment;

import java.io.File;

/** Shared app storage locations used by core and the read-only file provider. */
final class SethuStorage {
    private SethuStorage() {}

    /**
     * App-scoped Downloads folder where files received from paired devices are
     * saved. Kept in one place so the UI, SFTP root and file provider agree.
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
}
