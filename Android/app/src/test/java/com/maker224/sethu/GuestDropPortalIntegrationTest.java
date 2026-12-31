package com.maker224.sethu;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import java.io.File;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.InetSocketAddress;
import java.net.Proxy;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;

import org.junit.Test;

public final class GuestDropPortalIntegrationTest {
    private static final class Result {
        final int code;
        final String body;
        Result(int code, String body) { this.code = code; this.body = body; }
    }

    private static Result request(String method, String url, String contentType, byte[] body) throws Exception {
        HttpURLConnection connection = (HttpURLConnection) new URL(url).openConnection(Proxy.NO_PROXY);
        connection.setConnectTimeout(5000);
        connection.setReadTimeout(5000);
        connection.setRequestMethod(method);
        if (body != null) {
            connection.setDoOutput(true);
            connection.setRequestProperty("Content-Type", contentType);
            connection.setFixedLengthStreamingMode(body.length);
            try (OutputStream out = connection.getOutputStream()) {
                out.write(body);
            }
        }
        int code = connection.getResponseCode();
        InputStream in = code >= 400 ? connection.getErrorStream() : connection.getInputStream();
        String text = "";
        if (in != null) {
            try (InputStream stream = in) {
                text = new String(stream.readAllBytes(), StandardCharsets.UTF_8);
            }
        }
        connection.disconnect();
        return new Result(code, text);
    }

    @Test
    public void guestDropPortalRequiresTokenUploadsDownloadsAndRejectsTraversal() throws Exception {
        File dir = Files.createTempDirectory("sethu-guestdrop-it").toFile();
        AtomicInteger connected = new AtomicInteger();
        AtomicReference<File> received = new AtomicReference<>();
        GuestDropPortal portal = new GuestDropPortal(dir, new GuestDropPortal.Listener() {
            @Override public void onGuestConnected() { connected.incrementAndGet(); }
            @Override public void onFileReceived(File file) { received.set(file); }
        });
        try {
            assertTrue(portal.start());
            assertTrue(portal.isActive());
            String base = "http://" + GuestDropPortal.lanAddress() + ":" + portal.getPort();
            String token = portal.getToken();

            Result forbidden = request("GET", base + "/", null, null);
            assertEquals(403, forbidden.code);
            Result wrong = request("GET", base + "/?t=wrong", null, null);
            assertEquals(403, wrong.code);

            Result page = request("GET", base + "/?t=" + token, null, null);
            assertEquals(200, page.code);
            assertTrue(page.body.contains("Sethu Guest Drop"));
            assertTrue(portal.isConnected());
            assertTrue(connected.get() >= 1);

            String boundary = "----SethuBoundary";
            String multipart = "--" + boundary + "\r\n"
                    + "Content-Disposition: form-data; name=\"file\"; filename=\"note.txt\"\r\n"
                    + "Content-Type: text/plain\r\n\r\n"
                    + "hello guest\r\n"
                    + "--" + boundary + "--\r\n";
            Result upload = request("POST", base + "/upload?t=" + token,
                    "multipart/form-data; boundary=" + boundary,
                    multipart.getBytes(StandardCharsets.UTF_8));
            assertEquals(200, upload.code);
            File saved = new File(dir, "note.txt");
            assertTrue(saved.isFile());
            assertEquals("hello guest", new String(Files.readAllBytes(saved.toPath()), StandardCharsets.UTF_8));
            assertNotNull(received.get());

            Result list = request("GET", base + "/api/files?t=" + token, null, null);
            assertEquals(200, list.code);
            assertTrue(list.body.contains("note.txt"));

            Result download = request("GET", base + "/download/note.txt?t=" + token, null, null);
            assertEquals(200, download.code);
            assertEquals("hello guest", download.body);

            Result traversal = request("GET", base + "/download/..%2Fsecret.txt?t=" + token, null, null);
            assertEquals(404, traversal.code);

            String badName = "--" + boundary + "\r\n"
                    + "Content-Disposition: form-data; name=\"file\"; filename=\"../evil.txt\"\r\n\r\n"
                    + "x\r\n--" + boundary + "--\r\n";
            Result evil = request("POST", base + "/upload?t=" + token,
                    "multipart/form-data; boundary=" + boundary,
                    badName.getBytes(StandardCharsets.UTF_8));
            assertEquals(400, evil.code);
        } finally {
            portal.stop();
            assertTrue(!portal.isActive());
            for (File f : dir.listFiles()) f.delete();
            dir.delete();
        }
    }
}
