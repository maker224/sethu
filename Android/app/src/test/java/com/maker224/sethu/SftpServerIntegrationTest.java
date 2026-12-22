package com.maker224.sethu;

import static org.junit.Assert.assertArrayEquals;
import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import org.apache.sshd.client.SshClient;
import org.apache.sshd.client.session.ClientSession;
import org.apache.sshd.sftp.client.SftpClient;
import org.apache.sshd.sftp.client.SftpClientFactory;
import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.TimeUnit;

/**
 * Integration test for the real Apache MINA SFTP server used on Android.
 * Runs on the JVM against localhost: authenticates, lists/reads/writes inside
 * the rooted directory, rejects bad credentials and blocks path traversal.
 */
public final class SftpServerIntegrationTest {
    @Rule
    public TemporaryFolder temp = new TemporaryFolder();

    @Test(timeout = 60_000)
    public void sftpServerAuthenticatesServesRootedFilesAndPersistsHostKey() throws Exception {
        File root = temp.newFolder("sethu-downloads");
        File outside = temp.newFile("outside.txt");
        writeFile(outside, "outside-secret");
        File hostKey = new File(temp.newFolder("app-private"), "sftp_host_key.txt");
        SftpSupport.Credentials creds =
                SftpSupport.generateCredentials(new SecureRandom(new byte[] { 11, 22, 33, 44 }));
        SftpServer server = new SftpServer(root, hostKey, creds);
        SshClient client = null;
        ClientSession session = null;
        SftpClient sftp = null;
        byte[] firstHostKey;
        try {
            int port = server.start();
            assertTrue(port > 0 && port <= 65535);
            assertTrue(server.isRunning());
            assertEquals(port, server.getPort());
            assertTrue(hostKey.isFile() && hostKey.length() > 0);

            // Wrong password must fail.
            SshClient badClient = SshClient.setUpDefaultClient();
            badClient.start();
            ClientSession badSession = null;
            try {
                badSession = badClient.connect(creds.username, "127.0.0.1", port)
                        .verify(5, TimeUnit.SECONDS).getSession();
                badSession.addPasswordIdentity("not-the-password");
                try {
                    badSession.auth().verify(5, TimeUnit.SECONDS);
                    fail("wrong password should not authenticate");
                } catch (Exception expected) {
                }
            } finally {
                if (badSession != null) badSession.close(true).await(5, TimeUnit.SECONDS);
                badClient.stop();
            }

            client = SshClient.setUpDefaultClient();
            client.start();
            session = client.connect(creds.username, "127.0.0.1", port)
                    .verify(5, TimeUnit.SECONDS).getSession();
            session.addPasswordIdentity(creds.password);
            session.auth().verify(5, TimeUnit.SECONDS);
            firstHostKey = session.getServerKey().getEncoded();
            assertTrue(firstHostKey.length > 0);

            sftp = SftpClientFactory.instance().createSftpClient(session);
            try (OutputStream out = sftp.write("/hello.txt")) {
                out.write("hello from mac".getBytes(StandardCharsets.UTF_8));
            }
            assertEquals("hello from mac", readFile(new File(root, "hello.txt")));
            try (InputStream in = sftp.read("/hello.txt")) {
                assertEquals("hello from mac", readAll(in));
            }

            sftp.mkdir("/Folder");
            try (OutputStream out = sftp.write("/Folder/nested.txt")) {
                out.write("nested".getBytes(StandardCharsets.UTF_8));
            }
            assertEquals("nested", readFile(new File(root, "Folder/nested.txt")));

            List<String> names = new ArrayList<>();
            for (SftpClient.DirEntry entry : sftp.readDir("/")) {
                names.add(entry.getFilename());
            }
            assertTrue(names.contains("hello.txt"));
            assertTrue(names.contains("Folder"));

            // Path traversal must stay inside the rooted directory.
            boolean leaked = false;
            try (InputStream in = sftp.read("../outside.txt")) {
                if (readAll(in).contains("outside-secret")) leaked = true;
            } catch (IOException expected) {
            }
            assertFalse("SFTP traversal escaped root", leaked);

            sftp.close();
            sftp = null;
            session.close(true).await(5, TimeUnit.SECONDS);
            session = null;
            client.stop();
            client = null;
            server.stop();
            assertFalse(server.isRunning());
            assertEquals(0, server.getPort());

            // Restart with the same app-private host key file and verify reuse.
            SftpServer second = new SftpServer(root, hostKey, creds);
            SshClient client2 = SshClient.setUpDefaultClient();
            ClientSession session2 = null;
            try {
                int port2 = second.start();
                client2.start();
                session2 = client2.connect(creds.username, "127.0.0.1", port2)
                        .verify(5, TimeUnit.SECONDS).getSession();
                session2.addPasswordIdentity(creds.password);
                session2.auth().verify(5, TimeUnit.SECONDS);
                assertArrayEquals(firstHostKey, session2.getServerKey().getEncoded());
            } finally {
                if (session2 != null) session2.close(true).await(5, TimeUnit.SECONDS);
                if (client2.isStarted()) client2.stop();
                second.stop();
            }
            assertFalse(second.isRunning());
        } finally {
            if (sftp != null) {
                try {
                    sftp.close();
                } catch (Exception ignored) {
                }
            }
            if (session != null) {
                try {
                    session.close(true).await(5, TimeUnit.SECONDS);
                } catch (Exception ignored) {
                }
            }
            if (client != null && client.isStarted()) {
                try {
                    client.stop();
                } catch (Exception ignored) {
                }
            }
            server.stop();
        }
    }

    private static void writeFile(File file, String content) throws IOException {
        try (FileOutputStream out = new FileOutputStream(file)) {
            out.write(content.getBytes(StandardCharsets.UTF_8));
        }
    }

    private static String readFile(File file) throws IOException {
        try (InputStream in = new FileInputStream(file)) {
            return readAll(in);
        }
    }

    private static String readAll(InputStream in) throws IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        byte[] buffer = new byte[1024];
        int read;
        while ((read = in.read(buffer)) >= 0) {
            out.write(buffer, 0, read);
        }
        return new String(out.toByteArray(), StandardCharsets.UTF_8);
    }
}
