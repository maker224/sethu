package com.maker224.sethu;

import static org.junit.Assert.assertArrayEquals;
import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.fail;

import org.junit.Test;

import java.io.ByteArrayOutputStream;
import java.io.EOFException;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.security.cert.X509Certificate;
import java.util.concurrent.atomic.AtomicReference;

/**
 * JVM tests for the TLS payload side channel using the same roles as the
 * KDE Connect protocol (sender = TLS server requiring client auth, receiver =
 * TLS client).
 */
public final class PayloadChannelTest {
    @Test
    public void senderServerStreamsPayloadToClientReceiver() throws Exception {
        SethuCrypto.Material sender = SethuCrypto.generate("sender-device-id-0123456789abcdef");
        SethuCrypto.Material receiver = SethuCrypto.generate("receiver-device-id-0123456789ab");
        byte[] payload = new byte[200_000];
        for (int i = 0; i < payload.length; i++) payload[i] = (byte) (i * 31);

        final ServerSocket listener = new ServerSocket(0, 50, InetAddress.getByName("127.0.0.1"));
        final AtomicReference<Exception> serverError = new AtomicReference<>();
        final AtomicReference<String> serverPeerCn = new AtomicReference<>();
        Thread serverThread = new Thread(() -> {
            TlsConnection tls = null;
            Socket accepted = null;
            try {
                accepted = listener.accept();
                accepted.setTcpNoDelay(true);
                tls = new TlsConnection(accepted, sender.sslContext, false);
                X509Certificate peer = tls.handshake();
                serverPeerCn.set(SethuCrypto.commonName(peer));
                int offset = 0;
                while (offset < payload.length) {
                    int chunk = Math.min(8192, payload.length - offset);
                    tls.writeBytes(payload, offset, chunk);
                    offset += chunk;
                }
            } catch (Exception e) {
                serverError.set(e);
            } finally {
                if (tls != null) tls.close();
                if (accepted != null) {
                    try { accepted.close(); } catch (Exception ignored) {}
                }
            }
        }, "payload-test-server");
        serverThread.start();

        Socket socket = new Socket("127.0.0.1", listener.getLocalPort());
        socket.setTcpNoDelay(true);
        TlsConnection clientTls = new TlsConnection(socket, receiver.sslContext, true);
        try {
            X509Certificate peer = clientTls.handshake();
            assertNotNull(peer);
            assertEquals("sender-device-id-0123456789abcdef", SethuCrypto.commonName(peer));
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            clientTls.readPayload(payload.length, out);
            assertArrayEquals(payload, out.toByteArray());
        } finally {
            clientTls.close();
            listener.close();
            serverThread.join(10_000);
        }
        assertEquals("receiver-device-id-0123456789ab", serverPeerCn.get());
        if (serverError.get() != null) throw serverError.get();
    }

    @Test
    public void readPayloadRejectsTruncatedStream() throws Exception {
        SethuCrypto.Material sender = SethuCrypto.generate("sender-device-id-truncated-12345678");
        SethuCrypto.Material receiver = SethuCrypto.generate("receiver-device-id-truncated-123456");
        final ServerSocket listener = new ServerSocket(0, 50, InetAddress.getByName("127.0.0.1"));
        Thread serverThread = new Thread(() -> {
            TlsConnection tls = null;
            Socket accepted = null;
            try {
                accepted = listener.accept();
                tls = new TlsConnection(accepted, sender.sslContext, false);
                tls.handshake();
                tls.writeBytes("hello".getBytes(StandardCharsets.UTF_8));
            } catch (Exception ignored) {
            } finally {
                if (tls != null) tls.close();
                if (accepted != null) {
                    try { accepted.close(); } catch (Exception ignored) {}
                }
            }
        }, "payload-test-truncated");
        serverThread.start();
        Socket socket = new Socket("127.0.0.1", listener.getLocalPort());
        TlsConnection clientTls = new TlsConnection(socket, receiver.sslContext, true);
        try {
            clientTls.handshake();
            try {
                clientTls.readPayload(100, new ByteArrayOutputStream());
                fail("expected truncated payload failure");
            } catch (EOFException expected) {
                // expected
            }
        } finally {
            clientTls.close();
            listener.close();
            serverThread.join(10_000);
        }
    }
}
