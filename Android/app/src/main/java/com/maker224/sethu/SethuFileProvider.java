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

    static Uri uriFor(Context context, File file) {
        return new Uri.Builder()
                .scheme("content")
                .authority(context.getPackageName() + AUTHORITY_SUFFIX)
                .appendPath("download")
                .appendQueryParameter("path", file.getAbsolutePath())
                .build();
    }

    /** Content URI for a locally exported sethu-diagnostics ZIP (share sheet). */
    static Uri uriForDiagnostics(Context context, File file) {
        return new Uri.Builder()
                .scheme("content")
                .authority(context.getPackageName() + AUTHORITY_SUFFIX)
                .appendPath("diagnostics")
                .appendQueryParameter("path", file.getAbsolutePath())
                .build();
    }

    private File resolve(Uri uri) throws FileNotFoundException {
        Context context = getContext();
        if (context == null) throw new FileNotFoundException("No context");
        if (uri == null || uri.getPathSegments() == null || uri.getPathSegments().size() != 1) {
            throw new FileNotFoundException("Unsupported file URI");
        }
        String mode = uri.getPathSegments().get(0);
        if (!"download".equals(mode) && !"diagnostics".equals(mode)) {
            throw new FileNotFoundException("Unsupported file URI");
        }
        String rawPath = uri.getQueryParameter("path");
        if (rawPath == null || rawPath.isEmpty()) throw new FileNotFoundException("Missing file path");
        try {
            File requested = new File(rawPath).getCanonicalFile();
            File parent = requested.getParentFile();
            if (parent == null || !requested.isFile()) throw new FileNotFoundException("File not found");
            if ("diagnostics".equals(mode)) {
                try {
                    File exports = new File(new File(context.getFilesDir(), "diagnostics"), "exports").getCanonicalFile();
                    if (exports.equals(parent)) return requested;
                } catch (Exception ignored) {
                }
                throw new FileNotFoundException("Diagnostics bundle not found");
            }
            for (File candidateDir : SethuStorage.receiveDirectories(context)) {
                try {
                    File directory = candidateDir.getCanonicalFile();
                    if (directory.equals(parent)) return requested;
                } catch (Exception ignored) {
                }
            }
            try {
                File outbox = new File(context.getFilesDir(), "handoff-outbox").getCanonicalFile();
                if (outbox.equals(parent)) return requested;
            } catch (Exception ignored) {
            }
        } catch (FileNotFoundException e) {
            throw e;
        } catch (Exception ignored) {
        }
        throw new FileNotFoundException("Received file not found");
    }

    @Override
    public boolean onCreate() {
        return true;
    }

    @Override
    public String getType(Uri uri) {
        String name = "";
        if (uri != null) {
            String path = uri.getQueryParameter("path");
            if (path != null) {
                int slash = path.lastIndexOf('/');
                name = slash >= 0 ? path.substring(slash + 1) : path;
            }
        }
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
