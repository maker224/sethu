using System.Text;
using Sethu.Windows.Core.Protocol;
using Xunit;

namespace Sethu.Windows.Core.Tests;

public sealed class Phase1ContinuityTests
{
    [Fact]
    public void GuestDropTokensAreRandomAndValidated()
    {
        var a = GuestDropSupport.GenerateToken();
        var b = GuestDropSupport.GenerateToken();
        Assert.Equal(32, a.Length);
        Assert.NotEqual(a, b);
        Assert.True(GuestDropSupport.IsValidToken(a, a));
        Assert.False(GuestDropSupport.IsValidToken(a, b));
        Assert.False(GuestDropSupport.IsValidToken(a, null));
        Assert.False(GuestDropSupport.IsValidToken(a, a[1..]));
        Assert.False(GuestDropSupport.IsValidToken("", ""));
    }

    [Fact]
    public void GuestDropRejectsPathTraversalAndUnsafeFilenames()
    {
        Assert.Equal("photo.jpg", GuestDropSupport.SanitizeFilename(" photo.jpg "));
        Assert.Equal("Sethu notes 2026.pdf", GuestDropSupport.SanitizeFilename("Sethu notes 2026.pdf"));
        Assert.Null(GuestDropSupport.SanitizeFilename("../secret.txt"));
        Assert.Null(GuestDropSupport.SanitizeFilename("..\\secret.txt"));
        Assert.Null(GuestDropSupport.SanitizeFilename("/etc/passwd"));
        Assert.Null(GuestDropSupport.SanitizeFilename("C:\\Windows\\win.ini"));
        Assert.Null(GuestDropSupport.SanitizeFilename("."));
        Assert.Null(GuestDropSupport.SanitizeFilename(".hidden"));
        Assert.Null(GuestDropSupport.SanitizeFilename("bad\0name"));
        Assert.Null(GuestDropSupport.SanitizeFilename(new string('a', 200)));
    }

    [Fact]
    public void GuestDropIdleTimeoutAutoShutdownBoundary()
    {
        var start = new DateTimeOffset(2026, 1, 1, 0, 0, 0, TimeSpan.Zero);
        Assert.False(GuestDropSupport.IsExpired(start, start));
        Assert.False(GuestDropSupport.IsExpired(start, start + GuestDropSupport.IdleTimeout - TimeSpan.FromSeconds(1)));
        Assert.True(GuestDropSupport.IsExpired(start, start + GuestDropSupport.IdleTimeout));
        Assert.True(GuestDropSupport.IsExpired(start, start + TimeSpan.FromSeconds(10), TimeSpan.FromSeconds(5)));
        Assert.True(GuestDropSupport.IsExpired(default, start));
        Assert.True(GuestDropSupport.IsExpired(0, 1_000));
        Assert.False(GuestDropSupport.IsExpired(1_000, 1_000 + (long)(GuestDropSupport.IdleTimeout.TotalSeconds * System.Diagnostics.Stopwatch.Frequency) - 1));
        Assert.True(GuestDropSupport.IsExpired(1_000, 1_000 + (long)(GuestDropSupport.IdleTimeout.TotalSeconds * System.Diagnostics.Stopwatch.Frequency) + 1));
    }

    [Fact]
    public void GuestDropParsesMultipartUploadAndPortalHtmlEscapesToken()
    {
        const string boundary = "----SethuBoundary";
        var body = Encoding.UTF8.GetBytes(
            $"--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"note.txt\"\r\nContent-Type: text/plain\r\n\r\nhello guest\r\n--{boundary}--\r\n");
        var part = GuestDropSupport.ParseMultipartUpload($"multipart/form-data; boundary={boundary}", body);
        Assert.NotNull(part);
        Assert.Equal("note.txt", part!.Filename);
        Assert.Equal("hello guest", Encoding.UTF8.GetString(part.Data));
        Assert.Null(GuestDropSupport.ParseMultipartUpload("text/plain", body));

        var html = GuestDropSupport.PortalHtml("abc'123");
        Assert.Contains("Sethu Guest Drop", html);
        Assert.Contains("/upload", html);
        Assert.Contains("abc\\'123", html);
        Assert.DoesNotContain("kde connect", html, StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public void TunnelAnnouncementsValidateAndSyncTeardownState()
    {
        var active = TunnelAnnouncement.TryCreate("t1", "Sethu Web", 5173, "http://192.168.0.104:54321/?t=abc", true);
        Assert.NotNull(active);
        Assert.True(active!.Active);
        Assert.Equal("t1", active.TunnelId);
        Assert.Equal(5173, active.Port);
        Assert.Equal("Sethu Web", active.Label);
        Assert.Null(TunnelAnnouncement.TryCreate("bad", "Web", 3000, "javascript:alert(1)", true));
        Assert.Null(TunnelAnnouncement.TryCreate("bad", "Web", 0, "http://192.168.0.2:8000/", true));
        Assert.Null(TunnelAnnouncement.TryCreate("", "Web", 3000, "http://192.168.0.2:8000/", true));
        Assert.Null(TunnelAnnouncement.TryCreate("t1", "Web", 3000, "file:///etc/passwd", true));

        var stopped = TunnelAnnouncement.TryCreate("t1", "Sethu Web", 5173, "http://192.168.0.104:54321/?t=abc", false);
        Assert.NotNull(stopped);
        Assert.Equal("", stopped!.Url);
        Assert.False(stopped.Active);

        var current = TunnelAnnouncement.Apply(null, active);
        Assert.Equal(active, current);
        var stale = TunnelAnnouncement.Apply(current, new TunnelAnnouncement("other", "", 0, "", false));
        Assert.Equal(active, stale);
        var cleared = TunnelAnnouncement.Apply(current, stopped);
        Assert.Null(cleared);

        var parsed = TunnelAnnouncement.TryParse(new System.Text.Json.Nodes.JsonObject
        {
            ["tunnelId"] = "t1",
            ["label"] = "Sethu Web",
            ["port"] = 5173,
            ["url"] = "http://192.168.0.104:54321/?t=abc",
            ["active"] = true
        });
        Assert.Equal(active, parsed);
        Assert.True(active.ToJsonObject()["active"]!.GetValue<bool>());
        Assert.Equal(5173, active.ToJsonObject()["port"]!.GetValue<int>());
    }

    [Fact]
    public void TunnelCapabilityIsAdvertisedAndValidated()
    {
        Assert.Contains(SethuConstants.TunnelAnnounce, SethuPacketTypes.IncomingCapabilities);
        Assert.Contains(SethuConstants.TunnelAnnounce, SethuPacketTypes.OutgoingCapabilities);
        Assert.Contains(SethuConstants.TunnelAnnounce, SethuProtocolV1.AllCapabilities);
        Assert.True(NetworkPacket.IsValidType(SethuConstants.TunnelAnnounce));
        Assert.True(Capabilities.Default.CanReceive(SethuConstants.TunnelAnnounce));
        Assert.False(SethuProtocolV1.PeerSupports(SethuConstants.TunnelAnnounce,
            new Capabilities(new[] { SethuConstants.BrowserHandoff }, Array.Empty<string>())));
        Assert.True(SethuProtocolV1.PeerSupports(SethuConstants.TunnelAnnounce,
            new Capabilities(new[] { SethuConstants.TunnelAnnounce }, Array.Empty<string>())));
    }

    [Fact]
    public async Task GuestDropPortalRequiresTokenServesPortalUploadsAndRejectsTraversal()
    {
        var dir = Path.Combine(Path.GetTempPath(), "sethu-guestdrop-test-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(dir);
        try
        {
            var received = new List<string>();
            using var portal = new GuestDropPortal(dir);
            portal.FileReceived += path => { lock (received) received.Add(path); };
            portal.Start();
            Assert.True(portal.IsActive);
            using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(10) };
            var baseUrl = $"http://127.0.0.1:{portal.Port}";

            var forbidden = await http.GetAsync(baseUrl + "/");
            Assert.Equal(System.Net.HttpStatusCode.Forbidden, forbidden.StatusCode);
            var wrong = await http.GetAsync(baseUrl + "/?t=wrong");
            Assert.Equal(System.Net.HttpStatusCode.Forbidden, wrong.StatusCode);

            var page = await http.GetStringAsync($"{baseUrl}/?t={portal.Token}");
            Assert.Contains("Sethu Guest Drop", page);
            Assert.True(portal.IsConnected);

            using var multipart = new MultipartFormDataContent();
            multipart.Add(new ByteArrayContent(Encoding.UTF8.GetBytes("hello guest")), "file", "note.txt");
            var upload = await http.PostAsync($"{baseUrl}/upload?t={portal.Token}", multipart);
            Assert.Equal(System.Net.HttpStatusCode.OK, upload.StatusCode);
            var saved = Path.Combine(dir, "note.txt");
            Assert.True(File.Exists(saved));
            Assert.Equal("hello guest", await File.ReadAllTextAsync(saved));
            Assert.Single(received);

            var list = await http.GetStringAsync($"{baseUrl}/api/files?t={portal.Token}");
            Assert.Contains("note.txt", list);
            var download = await http.GetStringAsync($"{baseUrl}/download/note.txt?t={portal.Token}");
            Assert.Equal("hello guest", download);
            var traversal = await http.GetAsync($"{baseUrl}/download/..%2Fsecret.txt?t={portal.Token}");
            Assert.Equal(System.Net.HttpStatusCode.NotFound, traversal.StatusCode);
            var hidden = await http.PostAsync($"{baseUrl}/upload?t={portal.Token}", BuildUpload("..%5Cevil.txt"));
            Assert.Equal(System.Net.HttpStatusCode.BadRequest, hidden.StatusCode);

            portal.Stop();
            Assert.False(portal.IsActive);
        }
        finally
        {
            try { Directory.Delete(dir, true); } catch { }
        }
    }

    private static MultipartFormDataContent BuildUpload(string filename)
    {
        var multipart = new MultipartFormDataContent();
        multipart.Add(new ByteArrayContent(Encoding.UTF8.GetBytes("x")), "file", filename);
        return multipart;
    }

    [Fact]
    public async Task LocalhostTunnelProxyRequiresTokenThenForwardsAndRemembersPeer()
    {
        var target = new System.Net.Sockets.TcpListener(System.Net.IPAddress.Loopback, 0);
        target.Start();
        var targetPort = ((System.Net.IPEndPoint)target.LocalEndpoint).Port;
        using var targetCts = new CancellationTokenSource();
        var server = Task.Run(async () =>
        {
            while (!targetCts.IsCancellationRequested)
            {
                System.Net.Sockets.TcpClient accepted;
                try { accepted = await target.AcceptTcpClientAsync(targetCts.Token); }
                catch { break; }
                _ = Task.Run(async () =>
                {
                    using (accepted)
                    {
                        var stream = accepted.GetStream();
                        var buffer = new byte[2048];
                        try { await stream.ReadAsync(buffer, targetCts.Token); } catch { }
                        var reply = Encoding.ASCII.GetBytes("HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok");
                        await stream.WriteAsync(reply);
                        await stream.FlushAsync();
                    }
                });
            }
        });

        try
        {
            using var proxy = new LocalhostTunnelProxy("Web", targetPort, token: "0123456789abcdef0123456789abcdef");
            proxy.Start();
            Assert.True(proxy.IsActive);
            using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(10) };
            var proxyBase = $"http://127.0.0.1:{proxy.ProxyPort}";

            var forbidden = await http.GetAsync(proxyBase + "/");
            Assert.Equal(System.Net.HttpStatusCode.Forbidden, forbidden.StatusCode);

            var good = await http.GetAsync($"{proxyBase}/?t={proxy.Token}");
            Assert.Equal(System.Net.HttpStatusCode.OK, good.StatusCode);
            Assert.Equal("ok", await good.Content.ReadAsStringAsync());

            // Subsequent connections from the same authorized peer reuse the session token.
            var second = await http.GetAsync(proxyBase + "/second");
            Assert.Equal(System.Net.HttpStatusCode.OK, second.StatusCode);
            Assert.Equal("ok", await second.Content.ReadAsStringAsync());

            proxy.Stop();
            Assert.False(proxy.IsActive);
        }
        finally
        {
            targetCts.Cancel();
            target.Stop();
            await server;
        }
    }
}
