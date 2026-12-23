package com.maker224.sethu;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.provider.OpenableColumns;

import java.io.File;
import java.io.FileNotFoundException;

/**
 * Minimal read-only FileProvider for the in-app downloaded update APK. Avoids
 * exposing a file:// URI to the system package installer while keeping the
 * updater free of extra AndroidX dependencies.
 */
public final class ApkFileProvider extends ContentProvider {
    static final String APK_FILE_NAME = "Sethu-update.apk";

    static File apkFile(Context context) {
        File directory = new File(context.getCacheDir(), "updates");
        if (!directory.exists()) directory.mkdirs();
        return new File(directory, APK_FILE_NAME);
    }

    static Uri updateUri(Context context) {
        return new Uri.Builder()
                .scheme("content")
                .authority(context.getPackageName() + ".updates")
                .appendPath(APK_FILE_NAME)
                .build();
    }

    @Override
    public boolean onCreate() {
        return true;
    }

    @Override
    public String getType(Uri uri) {
        return "application/vnd.android.package-archive";
    }

    @Override
    public ParcelFileDescriptor openFile(Uri uri, String mode) throws FileNotFoundException {
        if (!"r".equals(mode)) throw new FileNotFoundException("Read-only provider");
        Context context = getContext();
        if (context == null) throw new FileNotFoundException("No context");
        File file = apkFile(context);
        if (!file.isFile()) throw new FileNotFoundException("Update APK not downloaded");
        return ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY);
    }

    @Override
    public Cursor query(Uri uri, String[] projection, String selection,
                        String[] selectionArgs, String sortOrder) {
        Context context = getContext();
        if (context == null) return null;
        File file = apkFile(context);
        if (projection == null) {
            projection = new String[] {OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE};
        }
        String[] columns = new String[projection.length];
        Object[] values = new Object[projection.length];
        for (int i = 0; i < projection.length; i++) {
            String column = projection[i];
            columns[i] = column;
            if (OpenableColumns.DISPLAY_NAME.equals(column)) {
                values[i] = APK_FILE_NAME;
            } else if (OpenableColumns.SIZE.equals(column)) {
                values[i] = file.length();
            }
        }
        MatrixCursor cursor = new MatrixCursor(columns, 1);
        cursor.addRow(values);
        return cursor;
    }

    @Override
    public Uri insert(Uri uri, ContentValues values) {
        return null;
    }

    @Override
    public int delete(Uri uri, String selection, String[] selectionArgs) {
        return 0;
    }

    @Override
    public int update(Uri uri, ContentValues values, String selection, String[] selectionArgs) {
        return 0;
    }
}
