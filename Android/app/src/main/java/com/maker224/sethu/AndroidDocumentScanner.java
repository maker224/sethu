package com.maker224.sethu;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.ColorMatrix;
import android.graphics.ColorMatrixColorFilter;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.pdf.PdfDocument;
import android.net.Uri;
import android.os.Handler;

import com.google.android.gms.tasks.Tasks;
import com.google.mlkit.vision.common.InputImage;
import com.google.mlkit.vision.documentscanner.GmsDocumentScannerOptions;
import com.google.mlkit.vision.documentscanner.GmsDocumentScanning;
import com.google.mlkit.vision.documentscanner.GmsDocumentScanningResult;
import com.google.mlkit.vision.text.Text;
import com.google.mlkit.vision.text.TextRecognition;
import com.google.mlkit.vision.text.TextRecognizer;
import com.google.mlkit.vision.text.latin.TextRecognizerOptions;

import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.ExecutorService;

/**
 * Native ML Kit Document Scanner flow: multi-page capture with edge detection,
 * crop/deskew and filters, followed by on-device ML Kit OCR and a generated
 * searchable PDF (or enhanced PNG). All heavy work runs off the main thread.
 */
final class AndroidDocumentScanner {
    interface ResultCallback {
        void onSuccess(File file, String mimeType, String ocrText);
        void onCancelled();
        void onFailed(String message);
    }

    private AndroidDocumentScanner() {}

    static void startScan(Activity activity, int requestCode, Runnable onUnavailable) {
        try {
            GmsDocumentScannerOptions options = new GmsDocumentScannerOptions.Builder()
                    .setGalleryImportAllowed(true)
                    .setPageLimit(20)
                    .setScannerMode(GmsDocumentScannerOptions.SCANNER_MODE_FULL)
                    .setResultFormats(GmsDocumentScannerOptions.RESULT_FORMAT_JPEG)
                    .build();
            GmsDocumentScanning.getClient(options).getStartScanIntent(activity)
                    .addOnSuccessListener(activity, intentSender -> {
                        try {
                            activity.startIntentSenderForResult(intentSender, requestCode, null, 0, 0, 0);
                        } catch (Exception e) {
                            if (onUnavailable != null) onUnavailable.run();
                        }
                    })
                    .addOnFailureListener(activity, e -> {
                        if (onUnavailable != null) onUnavailable.run();
                    });
        } catch (Exception e) {
            if (onUnavailable != null) onUnavailable.run();
        }
    }

    static void processResult(Context context, Intent data, ScannerSupport.Request request,
                              ExecutorService executor, Handler mainHandler, ResultCallback callback) {
        executor.execute(() -> {
            try {
                GmsDocumentScanningResult result = GmsDocumentScanningResult.fromActivityResultIntent(data);
                if (result == null || result.getPages() == null || result.getPages().isEmpty()) {
                    mainHandler.post(callback::onCancelled);
                    return;
                }
                List<Uri> uris = new ArrayList<>();
                for (GmsDocumentScanningResult.Page page : result.getPages()) {
                    if (page != null && page.getImageUri() != null) uris.add(page.getImageUri());
                }
                if (uris.isEmpty()) {
                    mainHandler.post(callback::onCancelled);
                    return;
                }
                File outDir = new File(context.getCacheDir(), "scans");
                if (!outDir.exists() && !outDir.mkdirs()) {
                    mainHandler.post(() -> callback.onFailed("Scanner cache unavailable"));
                    return;
                }
                String stamp = new SimpleDateFormat("yyyyMMdd-HHmmss", Locale.US).format(new Date());
                TextRecognizer recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS);
                List<Bitmap> pages = new ArrayList<>();
                List<String> pageTexts = new ArrayList<>();
                StringBuilder allText = new StringBuilder();
                try {
                    for (int i = 0; i < uris.size(); i++) {
                        Bitmap source = decodeBitmap(context, uris.get(i));
                        if (source == null) continue;
                        Bitmap enhanced = enhance(source);
                        pages.add(enhanced);
                        if (request.enableOcr) {
                            String text = "";
                            try {
                                InputImage input = InputImage.fromBitmap(enhanced, 0);
                                Text recognized = Tasks.await(recognizer.process(input));
                                if (recognized != null && recognized.getText() != null) text = recognized.getText();
                            } catch (Exception ignored) {
                            }
                            pageTexts.add(text);
                            if (!text.isEmpty()) {
                                if (allText.length() > 0) allText.append("\n\n");
                                allText.append(text);
                            }
                        } else {
                            pageTexts.add("");
                        }
                    }
                } finally {
                    try { recognizer.close(); } catch (Exception ignored) {}
                }
                if (pages.isEmpty()) {
                    mainHandler.post(() -> callback.onFailed("No scan pages captured"));
                    return;
                }
                File output;
                String mime;
                if ("png".equals(request.targetFormat)) {
                    output = new File(outDir, "Sethu-Scan-" + stamp + ".png");
                    try (FileOutputStream out = new FileOutputStream(output)) {
                        pages.get(0).compress(Bitmap.CompressFormat.PNG, 100, out);
                    }
                    mime = "image/png";
                } else {
                    output = new File(outDir, "Sethu-Scan-" + stamp + ".pdf");
                    writeSearchablePdf(output, pages, pageTexts);
                    mime = "application/pdf";
                }
                for (Bitmap page : pages) {
                    try { page.recycle(); } catch (Exception ignored) {}
                }
                String text = allText.toString();
                mainHandler.post(() -> callback.onSuccess(output, mime, text));
            } catch (Exception e) {
                mainHandler.post(() -> callback.onFailed(e.getMessage() == null ? "Scan failed" : e.getMessage()));
            }
        });
    }

    private static Bitmap decodeBitmap(Context context, Uri uri) throws Exception {
        BitmapFactory.Options bounds = new BitmapFactory.Options();
        bounds.inJustDecodeBounds = true;
        try (InputStream in = context.getContentResolver().openInputStream(uri)) {
            BitmapFactory.decodeStream(in, null, bounds);
        }
        int sample = 1;
        int maxSide = Math.max(bounds.outWidth, bounds.outHeight);
        while (maxSide / sample > 2400) sample *= 2;
        BitmapFactory.Options options = new BitmapFactory.Options();
        options.inSampleSize = sample;
        options.inPreferredConfig = Bitmap.Config.ARGB_8888;
        try (InputStream in = context.getContentResolver().openInputStream(uri)) {
            return BitmapFactory.decodeStream(in, null, options);
        }
    }

    /** Grayscale + contrast enhancement for clean document pages. */
    private static Bitmap enhance(Bitmap source) {
        Bitmap output = Bitmap.createBitmap(source.getWidth(), source.getHeight(), Bitmap.Config.ARGB_8888);
        ColorMatrix grayscale = new ColorMatrix();
        grayscale.setSaturation(0f);
        float contrast = 1.35f;
        float translate = (-0.5f * contrast + 0.5f) * 255f;
        ColorMatrix contrastMatrix = new ColorMatrix(new float[] {
                contrast, 0f, 0f, 0f, translate,
                0f, contrast, 0f, 0f, translate,
                0f, 0f, contrast, 0f, translate,
                0f, 0f, 0f, 1f, 0f
        });
        grayscale.postConcat(contrastMatrix);
        Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        paint.setColorFilter(new ColorMatrixColorFilter(grayscale));
        Canvas canvas = new Canvas(output);
        canvas.drawBitmap(source, 0f, 0f, paint);
        return output;
    }

    private static void writeSearchablePdf(File output, List<Bitmap> pages, List<String> pageTexts) throws Exception {
        PdfDocument document = new PdfDocument();
        try {
            final int pageWidth = 595;
            final int pageHeight = 842;
            for (int i = 0; i < pages.size(); i++) {
                PdfDocument.PageInfo info = new PdfDocument.PageInfo.Builder(pageWidth, pageHeight, i + 1).create();
                PdfDocument.Page page = document.startPage(info);
                Canvas canvas = page.getCanvas();
                canvas.drawColor(Color.WHITE);
                Bitmap bitmap = pages.get(i);
                RectF content = new RectF(18f, 18f, pageWidth - 18f, pageHeight - 62f);
                Paint imagePaint = new Paint(Paint.FILTER_BITMAP_FLAG | Paint.ANTI_ALIAS_FLAG);
                float scale = Math.min(content.width() / bitmap.getWidth(), content.height() / bitmap.getHeight());
                float drawWidth = bitmap.getWidth() * scale;
                float drawHeight = bitmap.getHeight() * scale;
                float left = content.left + (content.width() - drawWidth) / 2f;
                float top = content.top + (content.height() - drawHeight) / 2f;
                canvas.drawBitmap(bitmap, null, new RectF(left, top, left + drawWidth, top + drawHeight), imagePaint);

                // Invisible-on-white searchable text layer in the bottom margin.
                String text = i < pageTexts.size() ? pageTexts.get(i) : "";
                if (text != null && !text.trim().isEmpty()) {
                    Paint textPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
                    textPaint.setColor(Color.WHITE);
                    textPaint.setTextSize(3.4f);
                    float y = pageHeight - 54f;
                    float maxWidth = pageWidth - 36f;
                    String[] lines = text.replace('\r', '\n').split("\n");
                    for (String rawLine : lines) {
                        if (rawLine.trim().isEmpty()) continue;
                        String remaining = rawLine.trim();
                        while (!remaining.isEmpty() && y < pageHeight - 8f) {
                            int count = textPaint.breakText(remaining, true, maxWidth, null);
                            if (count <= 0) break;
                            canvas.drawText(remaining.substring(0, count), 18f, y, textPaint);
                            remaining = remaining.substring(count).trim();
                            y += 4.2f;
                        }
                        if (y >= pageHeight - 8f) break;
                    }
                }
                document.finishPage(page);
            }
            try (FileOutputStream out = new FileOutputStream(output)) {
                document.writeTo(out);
            }
        } finally {
            document.close();
        }
    }
}
