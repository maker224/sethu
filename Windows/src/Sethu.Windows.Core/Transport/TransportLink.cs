using System.Net.Security;
using System.Net.Sockets;
using System.Security.Authentication;
using System.Security.Cryptography.X509Certificates;
using System.Text;
using System.Text.Json.Nodes;
using Sethu.Windows.Core.Protocol;

namespace Sethu.Windows.Core.Transport;

public sealed class TransportException : Exception
{
    public string Code { get; }
    public TransportException(string code, string message) : base(message) { Code = code; }
}

public sealed class AcceptedClient
{
    public TcpClient Client { get; }
    public string RemoteAddress { get; }
    public int RemotePort { get; }
    public AcceptedClient(TcpClient client)
    {
        Client = client;
        RemoteAddress = (client.Client.RemoteEndPoint as System.Net.IPEndPoint)?.Address.ToString() ?? "";
        RemotePort = (client.Client.RemoteEndPoint as System.Net.IPEndPoint)?.Port ?? 0;
    }
}

public sealed class TransportLink : IAsyncDisposable, IDisposable
{
    private readonly TcpClient _client;
    private readonly SslStream _stream;
    private readonly StreamReader _reader;
    private readonly SemaphoreSlim _writeLock = new(1, 1);
    private int _disposed;

    public DeviceIdentity PeerIdentity { get; }
    public SethuCertificate LocalCertificate { get; }
    public byte[] PeerCertificateDer { get; }
    public byte[] PeerPublicKeySpki { get; }
    public string RemoteAddress { get; }
    public int RemotePort { get; }
    public bool IsInitiator { get; }
    public bool IsPaired { get; set; }
    public bool IsClosed => Volatile.Read(ref _disposed) != 0;

    internal TransportLink(TcpClient client, SslStream stream, StreamReader reader,
        DeviceIdentity peer, byte[] peerCertificateDer, string remoteAddress, int remotePort,
        bool isInitiator, bool isPaired, SethuCertificate localCertificate)
    {
        _client = client;
        _stream = stream;
        _reader = reader;
        LocalCertificate = localCertificate;
        PeerIdentity = peer;
        PeerCertificateDer = peerCertificateDer;
        PeerPublicKeySpki = SethuCertificate.PublicKeySpkiOf(peerCertificateDer);
        RemoteAddress = remoteAddress;
        RemotePort = remotePort;
        IsInitiator = isInitiator;
        IsPaired = isPaired;
    }

    public async Task SendAsync(NetworkPacket packet, CancellationToken ct = default)
    {
        if (IsClosed) throw new TransportException("closed", "Link is closed");
        if (!IsPaired && !SethuPacketTypes.UnpairedAllowedTypes.Contains(packet.Type))
            throw new TransportException("packetNotAllowedWhileUnpaired", $"Packet {packet.Type} requires pairing");
        await _writeLock.WaitAsync(ct).ConfigureAwait(false);
        try
        {
            await _stream.WriteAsync(Encoding.UTF8.GetBytes(packet.EncodeLine()), ct).ConfigureAwait(false);
            await _stream.FlushAsync(ct).ConfigureAwait(false);
        }
        finally
        {
            _writeLock.Release();
        }
    }

    /// <summary>Returns null on clean EOF; throws on malformed/oversized line.</summary>
    public async Task<NetworkPacket?> ReadAsync(CancellationToken ct = default)
    {
        while (!IsClosed)
        {
            string? line;
            try
            {
                line = await _reader.ReadLineAsync(ct).ConfigureAwait(false);
            }
            catch (IOException) { return null; }
            catch (ObjectDisposedException) { return null; }
            if (line is null) return null;
            if (line.Length > SethuConstants.MaxPacketLineBytes)
                throw new TransportException("lineTooLong", "Packet line exceeds limit");
            if (string.IsNullOrWhiteSpace(line)) continue;
            NetworkPacket packet;
            try { packet = NetworkPacket.Decode(line); }
            catch (PacketCodecException) { continue; }
            if (!IsPaired && !SethuPacketTypes.UnpairedAllowedTypes.Contains(packet.Type)) continue;
            return packet;
        }
        return null;
    }

    public void Close()
    {
        if (Interlocked.Exchange(ref _disposed, 1) != 0) return;
        try { _stream.Dispose(); } catch { }
        try { _client.Close(); } catch { }
        _reader.Dispose();
    }

    public ValueTask DisposeAsync()
    {
        Close();
        return ValueTask.CompletedTask;
    }

    public void Dispose() => Close();
}

public static class TransportLinkFactory
{
    private static readonly TimeSpan ConnectTimeout = TimeSpan.FromSeconds(10);

    public static async Task<TransportLink> ConnectAsync(
        string host, int port, DeviceIdentity localIdentity, SethuCertificate localCertificate,
        string expectedPeerDeviceId, int expectedPeerProtocolVersion, byte[]? pinnedPeerCertificateDer,
        bool isPaired, CancellationToken ct = default)
    {
        if (!DeviceIds.IsValid(expectedPeerDeviceId))
            throw new TransportException("invalidPeer", "Invalid expected peer device ID");
        using var timeoutCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
        timeoutCts.CancelAfter(ConnectTimeout);
        var token = timeoutCts.Token;
        var client = new TcpClient { NoDelay = true };
        SslStream? tls = null;
        try
        {
            await client.ConnectAsync(host, port, token).ConfigureAwait(false);
            client.NoDelay = true;
            var network = client.GetStream();
            var targeted = new TargetedIdentity(localIdentity.DeviceId, localIdentity.ProtocolVersion,
                expectedPeerDeviceId, expectedPeerProtocolVersion, localIdentity.DeviceName, localIdentity.DeviceType);
            await WriteLineAsync(network, targeted.ToPacket().EncodeLine(), token).ConfigureAwait(false);

            // Sethu: the TCP initiator is the TLS server.
            tls = new SslStream(network, leaveInnerStreamOpen: false,
                (_, cert, _, _) => ValidateCertificate(cert, expectedPeerDeviceId, pinnedPeerCertificateDer));
            await tls.AuthenticateAsServerAsync(new SslServerAuthenticationOptions
            {
                ServerCertificate = localCertificate.Certificate,
                ClientCertificateRequired = true,
                EnabledSslProtocols = SslProtocols.Tls12,
                CertificateRevocationCheckMode = X509RevocationMode.NoCheck
            }, token).ConfigureAwait(false);
            var peerCert = tls.RemoteCertificate ?? throw new TransportException("missingPeerCertificate", "Peer presented no certificate");
            var peerDer = peerCert.GetRawCertData();

            var reader = new StreamReader(tls, new UTF8Encoding(false), false, 8192, leaveOpen: true);
            var post = await ExchangePostTlsIdentityAsync(tls, reader, localIdentity, expectedPeerDeviceId,
                expectedPeerProtocolVersion, token).ConfigureAwait(false);
            var remote = client.Client.RemoteEndPoint as System.Net.IPEndPoint;
            var link = new TransportLink(client, tls, reader,
                post, peerDer, remote?.Address.ToString() ?? host, remote?.Port ?? port, true, isPaired, localCertificate);
            tls = null;
            client = null!;
            return link;
        }
        catch (OperationCanceledException) when (!ct.IsCancellationRequested)
        {
            throw new TransportException("timeout", "Connection timed out");
        }
        catch (Exception ex) when (ex is AuthenticationException or IOException or SocketException)
        {
            throw new TransportException("connectFailed", ex.Message);
        }
        finally
        {
            tls?.Dispose();
            client?.Dispose();
        }
    }

    public static async Task<TransportLink> AcceptAsync(
        AcceptedClient accepted, DeviceIdentity localIdentity, SethuCertificate localCertificate,
        PairedDeviceStore pairedStore, CancellationToken ct = default)
    {
        using var timeoutCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
        timeoutCts.CancelAfter(ConnectTimeout);
        var token = timeoutCts.Token;
        var client = accepted.Client;
        SslStream? tls = null;
        try
        {
            var network = client.GetStream();
            var line = await ReadLineAsync(network, token).ConfigureAwait(false)
                ?? throw new TransportException("connectionClosed", "Connection closed before identity");
            var prePacket = NetworkPacket.Decode(line);
            var targeted = TargetedIdentity.Parse(prePacket);
            if (targeted.TargetDeviceId != localIdentity.DeviceId)
                throw new TransportException("targetDeviceMismatch", $"Target mismatch: {targeted.TargetDeviceId}");
            if (targeted.TargetProtocolVersion != localIdentity.ProtocolVersion)
                throw new TransportException("targetProtocolMismatch", $"Protocol mismatch: {targeted.TargetProtocolVersion}");
            var peerId = targeted.DeviceId;
            var pinned = pairedStore.GetPinnedCertificate(peerId);
            var isPaired = pairedStore.IsPaired(peerId) && pinned is not null;

            // TCP acceptor is the TLS client.
            tls = new SslStream(network, leaveInnerStreamOpen: false,
                (_, cert, _, _) => ValidateCertificate(cert, peerId, pinned));
            await tls.AuthenticateAsClientAsync(new SslClientAuthenticationOptions
            {
                TargetHost = peerId,
                ClientCertificates = new X509CertificateCollection { localCertificate.Certificate },
                EnabledSslProtocols = SslProtocols.Tls12,
                CertificateRevocationCheckMode = X509RevocationMode.NoCheck
            }, token).ConfigureAwait(false);
            var peerCert = tls.RemoteCertificate ?? throw new TransportException("missingPeerCertificate", "Peer presented no certificate");
            var peerDer = peerCert.GetRawCertData();

            var reader = new StreamReader(tls, new UTF8Encoding(false), false, 8192, leaveOpen: true);
            var post = await ExchangePostTlsIdentityAsync(tls, reader, localIdentity, peerId,
                targeted.ProtocolVersion, token).ConfigureAwait(false);
            var link = new TransportLink(client, tls, reader,
                post, peerDer, accepted.RemoteAddress, accepted.RemotePort, false, isPaired, localCertificate);
            tls = null;
            client = null!;
            return link;
        }
        catch (OperationCanceledException) when (!ct.IsCancellationRequested)
        {
            throw new TransportException("timeout", "Incoming handshake timed out");
        }
        catch (Exception ex) when (ex is AuthenticationException or IOException or SocketException)
        {
            throw new TransportException("handshakeFailed", ex.Message);
        }
        finally
        {
            tls?.Dispose();
            client?.Dispose();
        }
    }

    private static async Task<DeviceIdentity> ExchangePostTlsIdentityAsync(
        SslStream tls, StreamReader reader, DeviceIdentity localIdentity, string expectedPeerId, int expectedProtocolVersion,
        CancellationToken ct)
    {
        var post = localIdentity.ToJsonObject(includeCapabilities: true);
        await WriteLineAsync(tls, new NetworkPacket(SethuConstants.Identity, post).EncodeLine(), ct).ConfigureAwait(false);
        var line = await reader.ReadLineAsync(ct).ConfigureAwait(false)
            ?? throw new TransportException("connectionClosed", "Peer closed before post-TLS identity");
        NetworkPacket packet;
        try { packet = NetworkPacket.Decode(line); }
        catch (PacketCodecException ex) { throw new TransportException("invalidIdentity", ex.Message); }
        if (packet.Type != SethuConstants.Identity)
            throw new TransportException("invalidIdentity", "Expected post-TLS sethu.identity");
        DeviceIdentity peer;
        try { peer = DeviceIdentity.FromBody(packet.Body); }
        catch (PacketCodecException ex) { throw new TransportException("invalidIdentity", ex.Message); }
        if (peer.DeviceId != expectedPeerId)
            throw new TransportException("peerIdentityMismatch", $"Peer id mismatch: {peer.DeviceId}");
        if (peer.ProtocolVersion != expectedProtocolVersion)
            throw new TransportException("peerProtocolMismatch", $"Peer protocol mismatch: {peer.ProtocolVersion}");
        return peer;
    }

    private static bool ValidateCertificate(X509Certificate? certificate, string expectedPeerId, byte[]? pinnedDer)
    {
        if (certificate is null) return false;
        byte[] raw;
        try { raw = certificate.GetRawCertData(); }
        catch { return false; }
        if (pinnedDer is not null && !raw.AsSpan().SequenceEqual(pinnedDer)) return false;
        try
        {
            using var cert = new X509Certificate2(raw);
            if (SethuCertificate.CommonNameOf(cert) != expectedPeerId) return false;
            if (DateTimeOffset.UtcNow < cert.NotBefore.ToUniversalTime() ||
                DateTimeOffset.UtcNow > cert.NotAfter.ToUniversalTime()) return false;
            return true;
        }
        catch
        {
            return false;
        }
    }

    private static async Task WriteLineAsync(Stream stream, string line, CancellationToken ct)
    {
        var bytes = Encoding.UTF8.GetBytes(line);
        await stream.WriteAsync(bytes, ct).ConfigureAwait(false);
        await stream.FlushAsync(ct).ConfigureAwait(false);
    }

    private static async Task<string?> ReadLineAsync(Stream stream, CancellationToken ct)
    {
        using var reader = new StreamReader(stream, new UTF8Encoding(false), false, 4096, leaveOpen: true);
        var line = await reader.ReadLineAsync(ct).ConfigureAwait(false);
        if (line is not null && line.Length > SethuConstants.MaxPacketLineBytes)
            throw new TransportException("lineTooLong", "Packet line exceeds limit");
        return line;
    }
}
