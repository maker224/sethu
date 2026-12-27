using System.Net;
using System.Net.Security;
using System.Net.Sockets;
using System.Security.Authentication;
using System.Security.Cryptography.X509Certificates;
using System.Text.Json.Nodes;
using Sethu.Windows.Core.Protocol;

namespace Sethu.Windows.Core.Transport;

/// <summary>
/// File payload side-channel: sender binds a TCP listener (1739-1764), announces
/// the packet, then runs mutual TLS. Sender is TLS server by default. With
/// sethu.vault.payload.inverted, Android sends TLS client and the receiver acts
/// as TLS server when the body carries sethuPayloadRole=macServer.
/// </summary>
public static class PayloadTransfer
{
    public const long MaxShareFileSize = 2L * 1024 * 1024 * 1024;
    private const string RoleKey = "sethuPayloadRole";
    private const string RoleMacServer = "macServer";

    public static async Task SendFileAsync(this TransportLink link, string packetType, JsonObject body, string filePath, CancellationToken ct = default)
    {
        if (!link.IsPaired) throw new TransportException("notPaired", "Pair and connect first");
        var info = new FileInfo(filePath);
        if (!info.Exists) throw new TransportException("fileNotFound", "File does not exist");
        if (info.Length > MaxShareFileSize) throw new TransportException("fileTooLarge", "File exceeds 2 GiB limit");

        TcpListener listener;
        try { listener = BindListener(1739, 1764); }
        catch { listener = BindListener(0, 0); }
        try
        {
            var port = ((IPEndPoint)listener.LocalEndpoint).Port;
            // Like the macOS implementation, the sender is HTTPS-style TLS server
            // without a role marker. Android peers act TLS client when they see
            // our inverted capability; on receive we honour Android's marker.
            var bodyCopy = body.DeepClone().AsObject();
            var packet = new NetworkPacket(packetType, bodyCopy, payloadSize: info.Length,
                payloadTransferInfo: new JsonObject { ["port"] = port });
            await link.SendAsync(packet, ct).ConfigureAwait(false);

            using var timeout = CancellationTokenSource.CreateLinkedTokenSource(ct);
            timeout.CancelAfter(TimeSpan.FromSeconds(15));
            using var accepted = await listener.AcceptTcpClientAsync().WaitAsync(TimeSpan.FromSeconds(15), ct).ConfigureAwait(false);
            accepted.NoDelay = true;
            using var localCert = link.LocalCertificate.Clone();
            using var tls = new SslStream(accepted.GetStream(), false,
                (_, cert, _, _) => CertificateMatches(cert, link.PeerCertificateDer, link.PeerIdentity.DeviceId));
            await tls.AuthenticateAsServerAsync(new SslServerAuthenticationOptions
            {
                ServerCertificate = localCert.Certificate,
                ClientCertificateRequired = true,
                EnabledSslProtocols = SslProtocols.Tls12,
                CertificateRevocationCheckMode = X509RevocationMode.NoCheck
            }, timeout.Token).ConfigureAwait(false);
            await using var file = File.OpenRead(filePath);
            var buffer = new byte[64 * 1024];
            int read;
            while ((read = await file.ReadAsync(buffer, ct).ConfigureAwait(false)) > 0)
                await tls.WriteAsync(buffer.AsMemory(0, read), ct).ConfigureAwait(false);
            await tls.FlushAsync(ct).ConfigureAwait(false);
        }
        finally
        {
            listener.Stop();
        }
    }

    /// <summary>Receives a file payload into destinationDirectory and returns the saved path.</summary>
    public static async Task<string> ReceiveFileAsync(this TransportLink link, NetworkPacket packet, string destinationDirectory, string? filenameOverride = null, CancellationToken ct = default)
    {
        var size = packet.PayloadSize ?? throw new TransportException("payloadMissingInfo", "Missing payload size");
        if (size < 0 || size > MaxShareFileSize) throw new TransportException("fileTooLarge", "Payload exceeds 2 GiB limit");
        var port = (int)(NetworkPacket.TryGetLong(packet.PayloadTransferInfo?["port"], out var parsed) ? parsed : -1);
        if (port is < 1 or > 65535) throw new TransportException("payloadMissingInfo", "Missing payload port");
        var filename = SanitizeFilename(filenameOverride ?? packet.GetString("filename") ?? "received-file");
        Directory.CreateDirectory(destinationDirectory);
        var target = UniquePath(destinationDirectory, filename);

        using var client = new TcpClient();
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(ct);
        timeout.CancelAfter(TimeSpan.FromSeconds(15));
        await client.ConnectAsync(link.RemoteAddress, port, timeout.Token).ConfigureAwait(false);
        client.NoDelay = true;
        var peerIsServer = packet.GetString(RoleKey) == RoleMacServer;
        using var localCert = link.LocalCertificate.Clone();
        using var tls = new SslStream(client.GetStream(), false,
            (_, cert, _, _) => CertificateMatches(cert, link.PeerCertificateDer, link.PeerIdentity.DeviceId));
        if (peerIsServer)
        {
            // Inverted payload role: we are TLS server, Android is TLS client.
            await tls.AuthenticateAsServerAsync(new SslServerAuthenticationOptions
            {
                ServerCertificate = localCert.Certificate,
                ClientCertificateRequired = true,
                EnabledSslProtocols = SslProtocols.Tls12,
                CertificateRevocationCheckMode = X509RevocationMode.NoCheck
            }, timeout.Token).ConfigureAwait(false);
        }
        else
        {
            await tls.AuthenticateAsClientAsync(new SslClientAuthenticationOptions
            {
                TargetHost = link.PeerIdentity.DeviceId,
                ClientCertificates = new X509CertificateCollection { localCert.Certificate },
                EnabledSslProtocols = SslProtocols.Tls12,
                CertificateRevocationCheckMode = X509RevocationMode.NoCheck
            }, timeout.Token).ConfigureAwait(false);
        }

        timeout.CancelAfter(TimeSpan.FromSeconds(600));
        var partial = target + ".part";
        try
        {
            await using var output = new FileStream(partial, FileMode.CreateNew, FileAccess.Write, FileShare.None, 64 * 1024, true);
            var buffer = new byte[64 * 1024];
            long remaining = size;
            while (remaining > 0)
            {
                var want = (int)Math.Min(buffer.Length, remaining);
                var read = await tls.ReadAsync(buffer.AsMemory(0, want), timeout.Token).ConfigureAwait(false);
                if (read <= 0) throw new TransportException("payloadSizeMismatch", $"Payload truncated ({size - remaining} of {size})");
                await output.WriteAsync(buffer.AsMemory(0, read), timeout.Token).ConfigureAwait(false);
                remaining -= read;
            }
            await output.FlushAsync(timeout.Token).ConfigureAwait(false);
            output.Close();
            File.Move(partial, target, overwrite: false);
            return target;
        }
        catch
        {
            try { if (File.Exists(partial)) File.Delete(partial); } catch { }
            throw;
        }
    }

    private static TcpListener BindListener(int start, int end)
    {
        Exception? last = null;
        for (var port = start; port <= end; port++)
        {
            var listener = new TcpListener(IPAddress.Any, port);
            try { listener.Start(); return listener; }
            catch (Exception ex) { last = ex; }
        }
        throw new TransportException("noAvailablePort", last?.Message ?? "No free payload port");
    }

    private static bool CertificateMatches(X509Certificate? cert, byte[] expectedDer, string expectedDeviceId)
    {
        if (cert is null) return false;
        var raw = cert.GetRawCertData();
        if (!raw.AsSpan().SequenceEqual(expectedDer)) return false;
        try
        {
            using var parsed = new X509Certificate2(raw);
            return SethuCertificate.CommonNameOf(parsed) == expectedDeviceId;
        }
        catch { return false; }
    }

    public static string SanitizeFilename(string raw)
    {
        var name = Path.GetFileName((raw ?? "").Replace('\\', '/').Trim());
        var filtered = new string(name.Where(c => c >= 0x20 && c != 0x7F).ToArray()).Trim().TrimStart('.');
        if (string.IsNullOrWhiteSpace(filtered)) filtered = "received-file";
        if (filtered.Length > 200)
        {
            var ext = Path.GetExtension(filtered);
            var stem = Path.GetFileNameWithoutExtension(filtered);
            filtered = stem[..Math.Max(1, 200 - ext.Length)] + ext;
        }
        return filtered;
    }

    private static string UniquePath(string directory, string filename)
    {
        var candidate = Path.Combine(directory, filename);
        if (!File.Exists(candidate)) return candidate;
        var stem = Path.GetFileNameWithoutExtension(filename);
        var ext = Path.GetExtension(filename);
        for (var i = 1; i < 10000; i++)
        {
            candidate = Path.Combine(directory, $"{stem} ({i}){ext}");
            if (!File.Exists(candidate)) return candidate;
        }
        return Path.Combine(directory, $"{stem}-{Guid.NewGuid():N}{ext}");
    }
}
