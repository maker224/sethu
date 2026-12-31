package com.maker224.sethu;

import android.content.Context;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.NetworkInterface;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Enumeration;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

/**
 * Ephemeral local HTTP web portal for Guest Drop. Bound to an ephemeral port,
 * gated by a one-time random token, auto-stopped after 15 minutes idle.
 */
final class GuestDropPortal {
    interface Listener {
        void onGuestConnected();
        void onFileReceived(File file);
    }

    private final File directory;
    private final Listener listener;
    private final int maxFileBytes;
    private final String token = GuestDropSupport.generateToken();
    private volatile boolean active;
    private volatile boolean connected;
    private volatile long lastActivityMs;
    private volatile int port;
    private ServerSocket serverSocket;
    private Thread acceptThread;

    GuestDropPortal(File directory, Listener listener) {
        this(directory, listener, GuestDropSupport.MAX_FILE_BYTES);
    }

    GuestDropPortal(File directory, Listener listener, int maxFileBytes) {
        this.directory = directory;
        this.listener = listener;
        this.maxFileBytes = Math.max(1, maxFileBytes);
    }

    synchronized boolean start() {
        if (active) return true;
        if (!directory.exists() && !directory.mkdirs()) return false;
        // Bind on a worker thread: Android forbids socket binds on the main
        // thread, while callers still receive a synchronous success/failure.
        final CountDownLatch ready = new CountDownLatch(1);
        final boolean[] started = { false };
        Thread starter = new Thread(() -> {
            try {
                ServerSocket candidate = new ServerSocket();
                String lan = lanAddress();
                InetAddress bindAddress = "127.0.0.1".equals(lan)
                        ? InetAddress.getByName("0.0.0.0") : InetAddress.getByName(lan);
                candidate.bind(new InetSocketAddress(bindAddress, 0));
                candidate.setSoTimeout(1000);
                this.serverSocket = candidate;
                this.port = candidate.getLocalPort();
                this.active = true;
                this.connected = false;
                this.lastActivityMs = System.currentTimeMillis();
                acceptThread = new Thread(this::acceptLoop, "sethu-guestdrop");
                acceptThread.setDaemon(true);
                acceptThread.start();
                started[0] = true;
            } catch (Exception e) {
                this.active = false;
                started[0] = false;
            } finally {
                ready.countDown();
            }
        }, "sethu-guestdrop-start");
        starter.setDaemon(true);
        starter.start();
        try {
            if (!ready.await(4, TimeUnit.SECONDS)) return false;
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            return false;
        }
        return started[0];
    }

    synchronized void stop() {
        active = false;
        try { if (serverSocket != null) serverSocket.close(); } catch (Exception ignored) {}
        serverSocket = null;
    }

    boolean isActive() { return active; }
    boolean isConnected() { return connected; }
    int getPort() { return port; }
    String getToken() { return token; }
    File getDirectory() { return directory; }

    String getUrl() {
        return "http://" + lanAddress() + ":" + port + "/?t=" + token;
    }

    private void acceptLoop() {
        while (active) {
            if (GuestDropSupport.isExpired(lastActivityMs, System.currentTimeMillis(), GuestDropSupport.IDLE_TIMEOUT_MS)) {
                stop();
                break;
            }
            try {
                Socket socket = serverSocket.accept();
                socket.setSoTimeout(15_000);
                Thread worker = new Thread(() -> handleClient(socket), "sethu-guestdrop-client");
                worker.setDaemon(true);
                worker.start();
            } catch (java.net.SocketTimeoutException ignored) {
            } catch (Exception e) {
                if (active && serverSocket != null && !serverSocket.isClosed()) {
                    // transient accept failure; keep serving until stopped/expired
                }
            }
        }
    }

    private void handleClient(Socket socket) {
        try (Socket s = socket) {
            byte[] headerBytes = readHeader(s.getInputStream());
            if (headerBytes == null) return;
            String header = new String(headerBytes, StandardCharsets.ISO_8859_1);
            String[] lines = header.split("\r\n");
            if (lines.length == 0) return;
            String[] requestLine = lines[0].split(" ");
            if (requestLine.length < 2) return;
            String method = requestLine[0].toUpperCase(Locale.US);
            String target = requestLine[1];
            String path = target;
            String query = "";
            int q = target.indexOf('?');
            if (q >= 0) { path = target.substring(0, q); query = target.substring(q + 1); }
            String suppliedToken = null;
            for (String pair : query.split("&")) {
                if (pair.startsWith("t=")) suppliedToken = pair.substring(2);
            }
            int contentLength = 0;
            String contentType = "";
            for (String line : lines) {
                int colon = line.indexOf(':');
                if (colon <= 0) continue;
                String key = line.substring(0, colon).trim().toLowerCase(Locale.US);
                String value = line.substring(colon + 1).trim();
                if ("content-length".equals(key)) {
                    try { contentLength = Integer.parseInt(value); } catch (Exception ignored) {}
                } else if ("content-type".equals(key)) {
                    contentType = value;
                }
            }
            if (!GuestDropSupport.isValidToken(token, suppliedToken)) {
                respond(s.getOutputStream(), 403, "text/plain; charset=utf-8", "Forbidden".getBytes(StandardCharsets.UTF_8), null);
                return;
            }
            lastActivityMs = System.currentTimeMillis();
            if (!connected) { connected = true; if (listener != null) listener.onGuestConnected(); }
            if ("GET".equals(method) && "/".equals(path)) {
                respond(s.getOutputStream(), 200, "text/html; charset=utf-8", portalHtml().getBytes(StandardCharsets.UTF_8), null);
            } else if ("GET".equals(method) && "/api/files".equals(path)) {
                respond(s.getOutputStream(), 200, "application/json; charset=utf-8", fileListJson().getBytes(StandardCharsets.UTF_8), null);
            } else if ("GET".equals(method) && path.startsWith("/download/")) {
                String raw = path.substring("/download/".length());
                String decoded;
                try { decoded = java.net.URLDecoder.decode(raw, "UTF-8"); } catch (Exception e) { decoded = raw; }
                String safe = GuestDropSupport.sanitizeFilename(decoded);
                File file = safe == null ? null : new File(directory, safe);
                if (file == null || !file.isFile() || !isInsideDirectory(file)) {
                    respond(s.getOutputStream(), 404, "text/plain; charset=utf-8", "Not found".getBytes(StandardCharsets.UTF_8), null);
                } else {
                    byte[] bytes = readFile(file);
                    String disposition = "attachment; filename=\"" + safe.replace("\"", "") + "\"";
                    respond(s.getOutputStream(), 200, "application/octet-stream", bytes, disposition);
                }
            } else if ("POST".equals(method) && "/upload".equals(path)) {
                if (contentLength <= 0 || contentLength > maxFileBytes + 1_048_576) {
                    respond(s.getOutputStream(), 413, "text/plain; charset=utf-8", "File too large".getBytes(StandardCharsets.UTF_8), null);
                    return;
                }
                byte[] body = readExact(s.getInputStream(), contentLength);
                UploadPart part = parseUpload(contentType, body, maxFileBytes);
                if (part == null || part.filename == null) {
                    respond(s.getOutputStream(), 400, "text/plain; charset=utf-8", "Invalid upload".getBytes(StandardCharsets.UTF_8), null);
                    return;
                }
                String safe = GuestDropSupport.sanitizeFilename(part.filename);
                if (safe == null) {
                    respond(s.getOutputStream(), 400, "text/plain; charset=utf-8", "Invalid filename".getBytes(StandardCharsets.UTF_8), null);
                    return;
                }
                File destination = uniqueTarget(safe);
                try (FileOutputStream out = new FileOutputStream(destination)) { out.write(part.data); }
                if (listener != null) listener.onFileReceived(destination);
                respond(s.getOutputStream(), 200, "application/json; charset=utf-8",
                        ("{\"ok\":true,\"name\":\"" + jsonEscape(destination.getName()) + "\"}").getBytes(StandardCharsets.UTF_8), null);
            } else {
                respond(s.getOutputStream(), 404, "text/plain; charset=utf-8", "Not found".getBytes(StandardCharsets.UTF_8), null);
            }
        } catch (Exception ignored) {
        }
    }

    private static final class UploadPart {
        String filename;
        byte[] data;
    }

    private static UploadPart parseUpload(String contentType, byte[] body, int maxFileBytes) {
        String boundary = null;
        for (String part : contentType.split(";")) {
            String trimmed = part.trim();
            if (trimmed.toLowerCase(Locale.US).startsWith("boundary=")) {
                boundary = trimmed.substring("boundary=".length()).replace("\"", "");
            }
        }
        if (boundary == null || boundary.isEmpty()) return null;
        byte[] delimiter = ("--" + boundary).getBytes(StandardCharsets.ISO_8859_1);
        int pos = indexOf(body, delimiter, 0);
        while (pos >= 0) {
            int partStart = pos + delimiter.length;
            if (partStart + 2 <= body.length && body[partStart] == '-' && body[partStart + 1] == '-') break;
            if (partStart + 2 <= body.length && body[partStart] == '\r' && body[partStart + 1] == '\n') partStart += 2;
            int headerEnd = indexOf(body, "\r\n\r\n".getBytes(StandardCharsets.ISO_8859_1), partStart);
            if (headerEnd < 0) break;
            String headers = new String(body, partStart, headerEnd - partStart, StandardCharsets.ISO_8859_1);
            int dataStart = headerEnd + 4;
            int next = indexOf(body, delimiter, dataStart);
            if (next < 0) break;
            int dataEnd = next;
            if (dataEnd >= 2 && body[dataEnd - 2] == '\r' && body[dataEnd - 1] == '\n') dataEnd -= 2;
            String filename = null;
            for (String line : headers.split("\r\n")) {
                if (line.toLowerCase(Locale.US).startsWith("content-disposition:")) {
                    int idx = line.indexOf("filename=");
                    if (idx >= 0) {
                        String value = line.substring(idx + "filename=".length()).trim();
                        if (value.startsWith("\"")) {
                            int end = value.indexOf('"', 1);
                            value = end > 0 ? value.substring(1, end) : value.substring(1);
                        } else {
                            int semi = value.indexOf(';');
                            if (semi >= 0) value = value.substring(0, semi);
                        }
                        filename = value;
                    }
                }
            }
            if (filename != null) {
                int len = Math.max(0, dataEnd - dataStart);
                if (len > maxFileBytes) return null;
                UploadPart part = new UploadPart();
                part.filename = filename;
                part.data = new byte[len];
                System.arraycopy(body, dataStart, part.data, 0, len);
                return part;
            }
            pos = next;
        }
        return null;
    }

    private static int indexOf(byte[] haystack, byte[] needle, int from) {
        if (needle.length == 0) return from;
        outer:
        for (int i = Math.max(0, from); i <= haystack.length - needle.length; i++) {
            for (int j = 0; j < needle.length; j++) {
                if (haystack[i + j] != needle[j]) continue outer;
            }
            return i;
        }
        return -1;
    }

    private static byte[] readHeader(InputStream input) throws IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        int state = 0;
        while (out.size() < 65_536) {
            int b = input.read();
            if (b < 0) return null;
            out.write(b);
            state = (state == 0 && b == '\r') ? 1 : (state == 1 && b == '\n') ? 2 : (state == 2 && b == '\r') ? 3 : (state == 3 && b == '\n') ? 4 : 0;
            if (state == 4) return out.toByteArray();
        }
        return null;
    }

    private static byte[] readExact(InputStream input, int length) throws IOException {
        byte[] data = new byte[length];
        int read = 0;
        while (read < length) {
            int n = input.read(data, read, length - read);
            if (n < 0) break;
            read += n;
        }
        if (read == length) return data;
        byte[] shorter = new byte[read];
        System.arraycopy(data, 0, shorter, 0, read);
        return shorter;
    }

    private static byte[] readFile(File file) throws IOException {
        try (InputStream in = new java.io.FileInputStream(file)) {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            byte[] buffer = new byte[8192];
            int n;
            while ((n = in.read(buffer)) > 0) out.write(buffer, 0, n);
            return out.toByteArray();
        }
    }

    private static void respond(OutputStream out, int status, String contentType, byte[] body, String disposition) throws IOException {
        String reason = status == 200 ? "OK" : status == 403 ? "Forbidden" : status == 404 ? "Not Found"
                : status == 413 ? "Payload Too Large" : "Bad Request";
        StringBuilder head = new StringBuilder();
        head.append("HTTP/1.1 ").append(status).append(' ').append(reason).append("\r\n");
        head.append("Content-Type: ").append(contentType).append("\r\n");
        head.append("Content-Length: ").append(body.length).append("\r\n");
        head.append("Cache-Control: no-store\r\n");
        head.append("Connection: close\r\n");
        if (disposition != null) head.append("Content-Disposition: ").append(disposition).append("\r\n");
        head.append("\r\n");
        out.write(head.toString().getBytes(StandardCharsets.ISO_8859_1));
        out.write(body);
        out.flush();
    }

    private boolean isInsideDirectory(File file) {
        try {
            String dirPath = directory.getCanonicalPath();
            String filePath = file.getCanonicalPath();
            return filePath.startsWith(dirPath + File.separator) && !file.getCanonicalFile().getParentFile().equals(directory.getParentFile());
        } catch (Exception e) {
            return false;
        }
    }

    private File uniqueTarget(String safeName) {
        File candidate = new File(directory, safeName);
        if (!candidate.exists()) return candidate;
        int dot = safeName.lastIndexOf('.');
        String base = dot > 0 ? safeName.substring(0, dot) : safeName;
        String ext = dot > 0 ? safeName.substring(dot) : "";
        for (int i = 1; i < 1000; i++) {
            File next = new File(directory, base + " (" + i + ")" + ext);
            if (!next.exists()) return next;
        }
        return new File(directory, base + "-" + System.currentTimeMillis() + ext);
    }

    private String fileListJson() {
        File[] files = directory.listFiles((d, n) -> GuestDropSupport.sanitizeFilename(n) != null);
        List<File> list = new ArrayList<>();
        if (files != null) Collections.addAll(list, files);
        list.sort((a, b) -> Long.compare(b.lastModified(), a.lastModified()));
        StringBuilder json = new StringBuilder("[");
        for (int i = 0; i < list.size() && i < 100; i++) {
            File f = list.get(i);
            if (!f.isFile()) continue;
            if (json.length() > 1) json.append(',');
            json.append("{\"name\":\"").append(jsonEscape(f.getName())).append("\",\"size\":")
                    .append(f.length()).append(",\"mtime\":").append(f.lastModified()).append('}');
        }
        return json.append(']').toString();
    }

    private String portalHtml() {
        String tokenJs = token;
        String ios = "background:rgba(255,255,255,.06);border:1px solid rgba(255,255,255,.16);border-radius:10px;padding:7px 11px;color:#e2e8f0;";
        return "<!doctype html><html><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">"
                + "<title>Sethu Guest Drop</title><style>"
                + "*{box-sizing:border-box}body{margin:0;min-height:100vh;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',sans-serif;color:#f8fafc;background:radial-gradient(circle at 85% 0%,#1e3a5f 0,transparent 45%),radial-gradient(circle at 5% 100%,#312e81 0,transparent 45%),#0a0f1a;display:flex;justify-content:center;padding:24px}"
                + ".wrap{width:100%;max-width:620px}.card{background:rgba(255,255,255,.07);border:1px solid rgba(255,255,255,.16);border-radius:22px;padding:22px;box-shadow:0 18px 50px rgba(0,0,0,.35);backdrop-filter:blur(18px);margin-bottom:16px}"
                + "h1{font-size:24px;margin:0 0 4px}p{color:#94a3b8;font-size:13px;margin:0 0 16px}.drop{border:1.5px dashed rgba(125,211,252,.45);border-radius:18px;padding:26px;text-align:center;background:rgba(56,189,248,.06);cursor:pointer}"
                + ".drop.over{background:rgba(56,189,248,.16)}button,.btn{appearance:none;border:0;border-radius:12px;padding:10px 16px;background:linear-gradient(135deg,#38bdf8,#2563eb);color:white;font-weight:600;font-size:13px;cursor:pointer;text-decoration:none;display:inline-block}"
                + ".file{display:flex;align-items:center;gap:10px;padding:10px 0;border-bottom:1px solid rgba(255,255,255,.08)}.file:last-child{border-bottom:0}.name{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;font-size:13px}.meta{color:#94a3b8;font-size:11px}.hidden{display:none}.row{display:flex;gap:10px;align-items:center}"
                + "</style></head><body><div class=\"wrap\"><div class=\"card\"><h1>Sethu Guest Drop</h1><p>Private one-time local transfer. No app needed.</p>"
                + "<div id=\"drop\" class=\"drop\"><strong>Drop files here</strong><div class=\"meta\" style=\"margin-top:6px\">or tap to choose files</div><input id=\"picker\" class=\"hidden\" type=\"file\" multiple></div>"
                + "<div class=\"row\" style=\"margin-top:14px\"><span id=\"status\" class=\"meta\">Ready</span></div></div>"
                + "<div class=\"card\"><div style=\"font-size:11px;letter-spacing:.12em;color:#7dd3fc;font-weight:700;margin-bottom:8px\">HOST SHARED FILES</div><div id=\"files\"><div class=\"meta\">Loading…</div></div></div>"
                + "<p style=\"text-align:center;font-size:11px\">Session ends automatically after 15 minutes idle.</p></div><script>"
                + "const token='" + tokenJs + "';const drop=document.getElementById('drop'),picker=document.getElementById('picker'),files=document.getElementById('files'),status=document.getElementById('status');"
                + "async function loadFiles(){try{const r=await fetch('/api/files?t='+encodeURIComponent(token));const list=await r.json();files.innerHTML=list.length?'':'<div class=\"meta\">No shared files yet.</div>';for(const f of list){const row=document.createElement('div');row.className='file';row.innerHTML='<div class=\"name\"></div><div class=\"meta\"></div><a class=\"btn\" download>Download</a>';row.querySelector('.name').textContent=f.name;row.querySelector('.meta').textContent=Math.max(1,Math.round(f.size/1024))+' KB';const a=row.querySelector('a');a.href='/download/'+encodeURIComponent(f.name)+'?t='+encodeURIComponent(token);files.appendChild(row);}}catch(e){files.innerHTML='<div class=\"meta\">Could not load files.</div>';}}"
                + "async function upload(fs){for(const f of fs){status.textContent='Uploading '+f.name+'…';const fd=new FormData();fd.append('file',f,f.name);const r=await fetch('/upload?t='+encodeURIComponent(token),{method:'POST',body:fd});status.textContent=r.ok?'Sent '+f.name:'Failed '+f.name;}await loadFiles();}"
                + "drop.onclick=()=>picker.click();picker.onchange=()=>upload(picker.files);drop.ondragover=e=>{e.preventDefault();drop.classList.add('over')};drop.ondragleave=()=>drop.classList.remove('over');drop.ondrop=e=>{e.preventDefault();drop.classList.remove('over');upload(e.dataTransfer.files)};loadFiles();"
                + "</script></body></html>";
    }

    private static String jsonEscape(String raw) {
        if (raw == null) return "";
        return raw.replace("\\", "\\\\").replace("\"", "\\\"").replace("\n", "\\n").replace("\r", "\\r");
    }

    static String lanAddress() {
        try {
            Enumeration<NetworkInterface> interfaces = NetworkInterface.getNetworkInterfaces();
            while (interfaces != null && interfaces.hasMoreElements()) {
                NetworkInterface nif = interfaces.nextElement();
                if (!nif.isUp() || nif.isLoopback()) continue;
                Enumeration<InetAddress> addresses = nif.getInetAddresses();
                while (addresses.hasMoreElements()) {
                    InetAddress address = addresses.nextElement();
                    if (address instanceof java.net.Inet4Address && address.isSiteLocalAddress()) {
                        return address.getHostAddress();
                    }
                }
            }
        } catch (Exception ignored) {}
        return "127.0.0.1";
    }
}
