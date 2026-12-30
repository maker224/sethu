package com.maker224.sethu;

import java.io.ByteArrayOutputStream;
import java.io.EOFException;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.Socket;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.cert.Certificate;
import java.security.cert.X509Certificate;

import javax.net.ssl.SSLEngine;
import javax.net.ssl.SSLEngineResult;
import javax.net.ssl.SSLPeerUnverifiedException;
import javax.net.ssl.SSLContext;

/**
 * Minimal blocking-style TLS stream over an existing TCP socket using SSLEngine.
 * Java SSLEngine is not thread-safe; all wrap/unwrap/task calls are serialized by
 * engineLock, while blocking socket reads/writes happen outside that lock.
 */
public final class TlsConnection {
    private final Socket socket;
    private final InputStream in;
    private final OutputStream out;
    private final SSLEngine engine;
    private final Object engineLock = new Object();
    private final Object writeLock = new Object();
    private final ByteBuffer empty = ByteBuffer.allocate(0);
    private ByteBuffer netIn = ByteBuffer.allocate(65536); // always write mode
    private final ByteQueue queue = new ByteQueue();
    private volatile boolean closed = false;

    public TlsConnection(Socket socket, SSLContext sslContext, boolean clientSide) throws IOException {
        this.socket = socket;
        this.in = socket.getInputStream();
        this.out = socket.getOutputStream();
        this.engine = sslContext.createSSLEngine();
        this.engine.setUseClientMode(clientSide);
        this.engine.setEnabledProtocols(new String[] { "TLSv1.2" });
        if (!clientSide) {
            // TCP initiator = TLS server; Sethu uses mutual TLS.
            this.engine.setNeedClientAuth(true);
        }
    }

    public X509Certificate handshake() throws Exception {
        synchronized (engineLock) {
            engine.beginHandshake();
        }
        while (true) {
            SSLEngineResult.HandshakeStatus status;
            synchronized (engineLock) {
                status = engine.getHandshakeStatus();
            }
            if (status == SSLEngineResult.HandshakeStatus.FINISHED
                    || status == SSLEngineResult.HandshakeStatus.NOT_HANDSHAKING) {
                break;
            }
            switch (status) {
                case NEED_WRAP:
                    handshakeWrap();
                    break;
                case NEED_UNWRAP:
                    handshakeUnwrap();
                    break;
                case NEED_TASK:
                    runTasks();
                    break;
                default:
                    break;
            }
        }
        Certificate[] peers = engine.getSession().getPeerCertificates();
        if (peers == null || peers.length == 0) {
            throw new SSLPeerUnverifiedException("peer did not present a certificate");
        }
        return (X509Certificate) peers[0];
    }

    private void handshakeWrap() throws Exception {
        byte[] bytes;
        while (true) {
            synchronized (engineLock) {
                ByteBuffer outBuf = ByteBuffer.allocate(
                        Math.max(engine.getSession().getPacketBufferSize(), 32768));
                SSLEngineResult result = engine.wrap(empty, outBuf);
                if (result.getStatus() == SSLEngineResult.Status.BUFFER_OVERFLOW) {
                    continue;
                }
                if (result.getStatus() == SSLEngineResult.Status.CLOSED) {
                    throw new EOFException("TLS closed during handshake");
                }
                outBuf.flip();
                bytes = new byte[outBuf.remaining()];
                outBuf.get(bytes);
                break;
            }
        }
        if (bytes.length > 0) {
            out.write(bytes);
            out.flush();
        }
    }

    private void handshakeUnwrap() throws Exception {
        while (true) {
            if (netIn.position() == 0) fillNetIn();
            ByteBuffer app = ByteBuffer.allocate(Math.max(65536,
                    engine.getSession().getApplicationBufferSize()));
            SSLEngineResult result;
            synchronized (engineLock) {
                netIn.flip();
                result = engine.unwrap(netIn, app);
                netIn.compact();
            }
            if (app.position() > 0) queue.append(app.array(), 0, app.position());
            SSLEngineResult.Status status = result.getStatus();
            if (status == SSLEngineResult.Status.CLOSED) {
                throw new EOFException("TLS closed during handshake");
            }
            if (status == SSLEngineResult.Status.BUFFER_UNDERFLOW) {
                fillNetIn();
                continue;
            }
            if (status == SSLEngineResult.Status.BUFFER_OVERFLOW) {
                continue;
            }
            if (result.getHandshakeStatus() == SSLEngineResult.HandshakeStatus.FINISHED
                    || result.getHandshakeStatus() == SSLEngineResult.HandshakeStatus.NOT_HANDSHAKING) {
                return;
            }
            return;
        }
    }

    private void fillNetIn() throws IOException {
        if (netIn.remaining() == 0) {
            ByteBuffer bigger = ByteBuffer.allocate(netIn.capacity() * 2);
            netIn.flip();
            bigger.put(netIn);
            netIn = bigger;
        }
        int n = in.read(netIn.array(), netIn.arrayOffset() + netIn.position(), netIn.remaining());
        if (n < 0) throw new EOFException("TLS stream closed");
        if (n == 0) {
            int single = in.read();
            if (single < 0) throw new EOFException("TLS stream closed");
            netIn.put((byte) single);
        } else {
            netIn.position(netIn.position() + n);
        }
    }

    private void runTasks() {
        synchronized (engineLock) {
            runTasksLocked();
        }
    }

    private void runTasksLocked() {
        Runnable task;
        while ((task = engine.getDelegatedTask()) != null) {
            task.run();
        }
    }

    public void writeLine(String line) throws IOException {
        writeBytes(line.getBytes(StandardCharsets.UTF_8));
    }

    public void writeBytes(byte[] data) throws IOException {
        writeBytes(data, 0, data.length);
    }

    public void writeBytes(byte[] data, int start, int length) throws IOException {
        if (length <= 0) return;
        synchronized (writeLock) {
            int offset = start;
            int end = start + length;
            while (offset < end) {
                byte[] encrypted;
                synchronized (engineLock) {
                    // Wrap at most 8 KiB of plaintext per TLS record. Passing
                    // large buffers lets Conscrypt emit 16,408-byte ciphertext
                    // records, which Apple's SecureTransport SSLRead rejects
                    // with errSecParam (-50) when its read buffer is 16 KiB.
                    int chunkLength = Math.min(end - offset, 8192);
                    ByteBuffer src = ByteBuffer.wrap(data, offset, chunkLength);
                    ByteBuffer outBuf = ByteBuffer.allocate(Math.max(
                            engine.getSession().getPacketBufferSize(), 65536));
                    SSLEngineResult result;
                    while (true) {
                        outBuf.clear();
                        result = engine.wrap(src, outBuf);
                        if (result.getStatus() == SSLEngineResult.Status.BUFFER_OVERFLOW) {
                            outBuf = ByteBuffer.allocate(outBuf.capacity() * 2);
                            continue;
                        }
                        break;
                    }
                    if (result.getStatus() == SSLEngineResult.Status.CLOSED) {
                        throw new EOFException("TLS closed");
                    }
                    if (result.getHandshakeStatus() == SSLEngineResult.HandshakeStatus.NEED_TASK) {
                        runTasksLocked();
                    }
                    offset += result.bytesConsumed();
                    outBuf.flip();
                    encrypted = new byte[outBuf.remaining()];
                    outBuf.get(encrypted);
                    if (result.bytesConsumed() == 0 && result.bytesProduced() == 0
                            && result.getStatus() == SSLEngineResult.Status.OK) {
                        throw new IOException("TLS wrap made no progress");
                    }
                }
                if (encrypted.length > 0) {
                    out.write(encrypted);
                }
            }
            out.flush();
        }
    }

    public String readLine(int maxBytes) throws IOException {
        while (true) {
            byte[] line = queue.extractLine(maxBytes);
            if (line != null) {
                return new String(line, StandardCharsets.UTF_8);
            }
            if (queue.size() > maxBytes) {
                throw new IOException("TLS packet line too long");
            }
            byte[] chunk = readTlsAppData();
            if (chunk == null) {
                if (queue.size() == 0) return null;
                return new String(queue.removeAll(), StandardCharsets.UTF_8);
            }
            queue.append(chunk, 0, chunk.length);
        }
    }

    private byte[] readTlsAppData() throws IOException {
        while (true) {
            if (netIn.position() == 0) fillNetIn();
            ByteBuffer app = ByteBuffer.allocate(Math.max(65536,
                    engine.getSession().getApplicationBufferSize()));
            SSLEngineResult result;
            synchronized (engineLock) {
                netIn.flip();
                result = engine.unwrap(netIn, app);
                netIn.compact();
            }
            int produced = app.position();
            if (produced > 0) {
                byte[] chunk = new byte[produced];
                System.arraycopy(app.array(), 0, chunk, 0, produced);
                return chunk;
            }
            SSLEngineResult.Status status = result.getStatus();
            if (status == SSLEngineResult.Status.CLOSED) {
                return null;
            }
            if (status == SSLEngineResult.Status.BUFFER_UNDERFLOW) {
                fillNetIn();
                continue;
            }
            if (status == SSLEngineResult.Status.BUFFER_OVERFLOW) {
                continue;
            }
            if (result.getHandshakeStatus() == SSLEngineResult.HandshakeStatus.NEED_TASK) {
                runTasks();
            }
        }
    }

    public interface PayloadProgressListener {
        void onProgress(long bytesDone, long totalBytes) throws IOException;
    }

    public void readPayload(long byteCount, OutputStream out) throws IOException {
        readPayload(byteCount, out, null);
    }

    /**
     * Reads exactly {@code byteCount} decrypted application bytes and streams
     * them to {@code out}, invoking {@code listener} after each chunk so the UI
     * can update speed/ETA and pause/resume/cancel while the TLS socket stays
     * open.
     */
    public void readPayload(long byteCount, OutputStream out, PayloadProgressListener listener)
            throws IOException {
        if (byteCount < 0) throw new IOException("invalid payload size");
        long remaining = byteCount;
        long processed = 0L;
        byte[] pending = queue.removeAll();
        if (pending.length > 0 && remaining > 0) {
            int take = (int) Math.min(pending.length, remaining);
            out.write(pending, 0, take);
            remaining -= take;
            processed += take;
            if (listener != null) listener.onProgress(processed, byteCount);
        }
        while (remaining > 0) {
            byte[] chunk = readTlsAppData();
            if (chunk == null) throw new EOFException("TLS payload closed early");
            int take = (int) Math.min(chunk.length, remaining);
            out.write(chunk, 0, take);
            remaining -= take;
            processed += take;
            if (listener != null) listener.onProgress(processed, byteCount);
        }
        out.flush();
    }

    public synchronized void close() {
        if (closed) return;
        closed = true;
        try {
            synchronized (engineLock) {
                engine.closeOutbound();
            }
        } catch (Exception ignored) {
        }
        try {
            socket.close();
        } catch (Exception ignored) {
        }
    }

    private static final class ByteQueue {
        private byte[] data = new byte[4096];
        private int start = 0;
        private int end = 0;

        int size() {
            return end - start;
        }

        void append(byte[] chunk, int offset, int length) {
            if (length <= 0) return;
            if (end + length > data.length) {
                int current = size();
                if (current + length > data.length) {
                    int newCapacity = Math.max(data.length * 2, current + length + 1024);
                    byte[] bigger = new byte[newCapacity];
                    System.arraycopy(data, start, bigger, 0, current);
                    data = bigger;
                    start = 0;
                    end = current;
                } else {
                    System.arraycopy(data, start, data, 0, current);
                    start = 0;
                    end = current;
                }
            }
            System.arraycopy(chunk, offset, data, end, length);
            end += length;
        }

        byte[] extractLine(int maxBytes) throws IOException {
            for (int i = start; i < end; i++) {
                if (data[i] == '\n') {
                    int length = i - start;
                    if (length > maxBytes) throw new IOException("TLS packet line too long");
                    if (length > 0 && data[start + length - 1] == '\r') length--;
                    if (length < 0) length = 0;
                    byte[] line = new byte[length];
                    System.arraycopy(data, start, line, 0, length);
                    start = i + 1;
                    if (start == end) {
                        start = 0;
                        end = 0;
                    }
                    return line;
                }
            }
            return null;
        }

        byte[] removeAll() {
            int length = size();
            byte[] result = new byte[length];
            System.arraycopy(data, start, result, 0, length);
            start = 0;
            end = 0;
            return result;
        }
    }
}
