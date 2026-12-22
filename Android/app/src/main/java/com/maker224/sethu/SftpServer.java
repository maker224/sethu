package com.maker224.sethu;

import org.apache.sshd.common.file.virtualfs.VirtualFileSystemFactory;
import org.apache.sshd.common.keyprovider.KeyPairProvider;
import org.apache.sshd.common.util.io.PathUtils;
import org.apache.sshd.server.SshServer;
import org.apache.sshd.server.auth.password.UserAuthPasswordFactory;
import org.apache.sshd.server.forward.RejectAllForwardingFilter;
import org.apache.sshd.sftp.server.SftpSubsystemFactory;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import java.security.KeyFactory;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.PrivateKey;
import java.security.PublicKey;
import java.security.SecureRandom;
import java.security.spec.PKCS8EncodedKeySpec;
import java.security.spec.X509EncodedKeySpec;
import java.util.Base64;
import java.util.Collections;

/**
 * Minimal Android-side SSH/SFTP server for the KDE Connect SFTP plugin.
 *
 * Security posture:
 * - SFTP subsystem only (shell/command factories explicitly cleared),
 * - password authentication with a per-session random username/password,
 * - public-key auth and all forwarding (TCP/X11/agent) rejected,
 * - filesystem confined to the configured root via MINA's rooted virtual FS,
 * - binds 0.0.0.0 on an ephemeral port; caller enforces the session lifetime.
 */
final class SftpServer {
    private final File rootDirectory;
    private final File hostKeyFile;
    private final SftpSupport.Credentials credentials;
    private final Object lock = new Object();
    private SshServer sshd;
    private volatile int port;
    private volatile boolean running;

    SftpServer(File rootDirectory, File hostKeyFile, SftpSupport.Credentials credentials) {
        this.rootDirectory = rootDirectory;
        this.hostKeyFile = hostKeyFile;
        this.credentials = credentials;
    }

    SftpSupport.Credentials getCredentials() {
        return credentials;
    }

    File getRootDirectory() {
        return rootDirectory;
    }

    int getPort() {
        return port;
    }

    boolean isRunning() {
        return running && sshd != null;
    }

    /** Starts the server on an ephemeral port and returns the bound port. */
    int start() throws Exception {
        synchronized (lock) {
            if (running && sshd != null && sshd.isStarted()) return port;
            File canonicalRoot = SftpSupport.validateRootDirectory(rootDirectory);
            if (hostKeyFile == null) throw new IOException("SFTP host key file is not configured");
            File parent = hostKeyFile.getAbsoluteFile().getParentFile();
            if (parent != null && !parent.exists() && !parent.mkdirs() && !parent.isDirectory()) {
                throw new IOException("Could not create host key directory");
            }
            KeyPair hostKey = loadOrCreateHostKey(hostKeyFile);
            // Android has no JVM "user.home"; MINA's default-key static
            // initializers require a non-empty resolver before setUpDefaultServer.
            Path rootHome = canonicalRoot.toPath();
            PathUtils.setUserHomeFolderResolver(() -> rootHome);

            SshServer server = SshServer.setUpDefaultServer();
            server.setHost("0.0.0.0");
            server.setPort(0);
            server.setKeyPairProvider(KeyPairProvider.wrap(hostKey));
            server.setPasswordAuthenticator((username, password, session) ->
                    credentials != null && credentials.matches(username, password));
            server.setPublickeyAuthenticator((username, key, session) -> false);
            server.setUserAuthFactories(Collections.singletonList(UserAuthPasswordFactory.INSTANCE));
            server.setForwardingFilter(RejectAllForwardingFilter.INSTANCE);
            server.setShellFactory(null);
            server.setCommandFactory(null);
            server.setSubsystemFactories(Collections.singletonList(
                    new SftpSubsystemFactory.Builder().build()));
            Path rootPath = canonicalRoot.toPath();
            server.setFileSystemFactory(new VirtualFileSystemFactory(rootPath));
            try {
                server.start();
                int boundPort = server.getPort();
                if (boundPort <= 0 || boundPort > 65535) {
                    throw new IOException("SFTP server did not bind a valid port");
                }
                sshd = server;
                port = boundPort;
                running = true;
                return boundPort;
            } catch (Exception e) {
                try {
                    server.stop(true);
                } catch (Exception ignored) {
                }
                throw e;
            }
        }
    }

    void stop() {
        SshServer server;
        synchronized (lock) {
            server = sshd;
            sshd = null;
            port = 0;
            running = false;
        }
        if (server != null) {
            try {
                server.stop(true);
            } catch (Exception ignored) {
            }
        }
    }

    /**
     * Loads an app-private RSA host key or generates and persists a fresh one.
     * Stored as Base64 X.509 public key + PKCS#8 private key lines instead of
     * Java serialization so it works across Android runtimes.
     */
    private static KeyPair loadOrCreateHostKey(File file) throws Exception {
        KeyFactory keyFactory = KeyFactory.getInstance("RSA");
        if (file.isFile() && file.length() > 0 && file.length() <= 64 * 1024) {
            try {
                String text = new String(readAllBytes(file), StandardCharsets.UTF_8);
                String[] lines = text.split("\\r?\\n");
                if (lines.length >= 2) {
                    byte[] publicDer = Base64.getDecoder().decode(lines[0].trim());
                    byte[] privateDer = Base64.getDecoder().decode(lines[1].trim());
                    PublicKey publicKey = keyFactory.generatePublic(new X509EncodedKeySpec(publicDer));
                    PrivateKey privateKey = keyFactory.generatePrivate(new PKCS8EncodedKeySpec(privateDer));
                    return new KeyPair(publicKey, privateKey);
                }
            } catch (Exception ignored) {
                try {
                    file.delete();
                } catch (Exception deleteIgnored) {
                }
            }
        }

        KeyPairGenerator generator = KeyPairGenerator.getInstance("RSA");
        generator.initialize(2048, new SecureRandom());
        KeyPair keyPair = generator.generateKeyPair();
        String encoded = Base64.getEncoder().encodeToString(keyPair.getPublic().getEncoded())
                + "\n" + Base64.getEncoder().encodeToString(keyPair.getPrivate().getEncoded())
                + "\n";
        File temp = new File(file.getParentFile(), file.getName() + ".tmp");
        try (FileOutputStream out = new FileOutputStream(temp)) {
            out.write(encoded.getBytes(StandardCharsets.UTF_8));
            out.flush();
            try {
                out.getFD().sync();
            } catch (Exception ignored) {
            }
        }
        try {
            temp.setReadable(true, true);
            temp.setWritable(true, true);
            temp.setExecutable(false, false);
        } catch (Exception ignored) {
        }
        if (!temp.renameTo(file)) {
            try {
                file.delete();
            } catch (Exception ignored) {
            }
            if (!temp.renameTo(file)) {
                try (FileOutputStream out = new FileOutputStream(file)) {
                    out.write(encoded.getBytes(StandardCharsets.UTF_8));
                } finally {
                    try {
                        temp.delete();
                    } catch (Exception ignored) {
                    }
                }
            }
        }
        try {
            file.setReadable(true, true);
            file.setWritable(true, true);
            file.setExecutable(false, false);
        } catch (Exception ignored) {
        }
        return keyPair;
    }

    private static byte[] readAllBytes(File file) throws IOException {
        try (InputStream in = new FileInputStream(file);
             ByteArrayOutputStream out = new ByteArrayOutputStream()) {
            byte[] buffer = new byte[4096];
            int read;
            while ((read = in.read(buffer)) >= 0) {
                out.write(buffer, 0, read);
                if (out.size() > 64 * 1024) throw new IOException("Host key file too large");
            }
            return out.toByteArray();
        }
    }
}
