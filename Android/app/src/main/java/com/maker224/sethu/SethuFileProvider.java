package com.maker224.sethu;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.provider.OpenableColumns;
import android.webkit.MimeTypeMap;

import java.io.File;
import java.io.FileNotFoundException;

/**
 * Minimal read-only FileProvider for received files in Sethu Downloads.
 * Exposes files as content:// URIs so the in-app Open action can hand them to
 * system viewers without exposing a file:// URI or extra AndroidX dependencies.
 */
public final class SethuFileProvider extends ContentProvider {
    static final String AUTHORITY_SUFFIX = ".files";

    static Uri uriFor(Context context, String filename) {
        return new Uri.Builder()
                .scheme("content")
                .authority(context.getPackageName() + AUTHORITY_SUFFIX)
                .appendPath("downloads")
                .appendPath(filename)
                .build();
    }

    private File resolve(Uri uri) throws FileNotFoundException {
        Context context = getContext();
        if (context == null) throw new FileNotFoundException("No context");
        if (uri == null || uri.getPathSegments() == null || uri.getPathSegments().size() != 2
                || !"downloads".equals(uri.getPathSegments().get(0))) {
            throw new FileNotFoundException("Unsupported file URI");
        }
        String name = uri.getPathSegments().get(1);
        if (name == null || name.isEmpty() || name.contains("/") || name.contains("\\")
                || name.equals(".") || name.equals("..")) {
            throw new FileNotFoundException("Invalid filename");
        }
        try {
            File directory = SethuStorage.shareDownloadDirectory(context).getCanonicalFile();
            File file = new File(directory, name).getCanonicalFile();
            if (!directory.equals(file.getParentFile()) || !file.isFile()) {
                throw new FileNotFoundException("Received file not found");
            }
            return file;
        } catch (FileNotFoundException e) {
            throw e;
        } catch (Exception e) {
            throw new FileNotFoundException("Received file not found");
        }
    }

    @Override
    public boolean onCreate() {
        return true;
    }

    @Override
    public String getType(Uri uri) {
        String name = uri == null || uri.getLastPathSegment() == null ? "" : uri.getLastPathSegment();
        int dot = name.lastIndexOf('.');
        if (dot > 0 && dot < name.length() - 1) {
            String mime = MimeTypeMap.getSingleton()
                    .getMimeTypeFromExtension(name.substring(dot + 1).toLowerCase());
            if (mime != null && !mime.isEmpty()) return mime;
        }
        return "*/*";
    }

    @Override
    public ParcelFileDescriptor openFile(Uri uri, String mode) throws FileNotFoundException {
        if (!"r".equals(mode)) throw new FileNotFoundException("Read-only provider");
        File file = resolve(uri);
        return ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY);
    }

    @Override
    public Cursor query(Uri uri, String[] projection, String selection,
                        String[] selectionArgs, String sortOrder) {
        File file;
        try {
            file = resolve(uri);
        } catch (FileNotFoundException e) {
            return null;
        }
        if (projection == null) {
            projection = new String[] {OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE};
        }
        String[] columns = new String[projection.length];
        Object[] values = new Object[projection.length];
        for (int i = 0; i < projection.length; i++) {
            String column = projection[i];
            columns[i] = column;
            if (OpenableColumns.DISPLAY_NAME.equals(column)) {
                values[i] = file.getName();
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
