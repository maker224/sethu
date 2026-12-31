using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Text;
using System.Text.Json.Nodes;
using Sethu.Windows.Core.Protocol;

namespace Sethu.Windows.Core.Transport;

public sealed class SethuDeviceInfo
{
    public string DeviceId { get; init; } = "";
    public string Name { get; set; } = "";
    public string DeviceType { get; set; } = "desktop";
    public string Address { get; set; } = "";
    public int TcpPort { get; set; } = SethuConstants.DefaultTcpPort;
    public int ProtocolVersion { get; set; } = SethuConstants.ProtocolVersion;
    public bool IsPaired { get; set; }
    public string State { get; set; } = "discovered";
    public DateTimeOffset LastSeen { get; set; } = DateTimeOffset.UtcNow;
}

/// <summary>
/// Minimal protocol node for Windows preview: UDP broadcast/unicast discovery,
/// manual host injection, TCP listener, mutual TLS transport, pairing sessions
/// and paired-node reconnect. mDNS is not included in this milestone.
/// </summary>
public sealed class SethuNode : IAsyncDisposable
{
    public DeviceIdentity Identity { get; }
    public SethuCertificate Certificate { get; }
    public PairedDeviceStore PairedStore { get; }
    public string DataDirectory { get; }
    public int UdpPort { get; }
    public int BoundTcpPort { get; private set; }
    public string MdnsStatus => Volatile.Read(ref _mdns) is not null ? "active" : "unavailable";
    public TimeSpan BroadcastInterval { get; }
    public TransportLink? Link { get; private set; }
    public PairingSession? Pairing { get; private set; }
    public string? LastError { get; private set; }
    public IReadOnlyDictionary<string, string> PeerServiceModes { get; private set; } = new Dictionary<string, string>();

    public event Action? Changed;
    public event Action<NetworkPacket>? PacketReceived;
    public event Action<string, string>? PairingRequested;
    public event Action<DeviceIdentity>? Paired;
    public event Action? Unpaired;

    private readonly object _sync = new();
    private readonly Dictionary<string, SethuDeviceInfo> _devices = new(StringComparer.Ordinal);
    private readonly HashSet<string> _connecting = new(StringComparer.Ordinal);
    private readonly List<ManualEndpoint> _manualEndpoints = new();
    private readonly int _tcpPortStart;
    private readonly int _tcpPortEnd;
    private CancellationTokenSource? _cts;
    private Socket? _udp;
    private MdnsDiscovery? _mdns;
    private TcpListener? _tcpListener;
    private Task? _udpTask;
    private Task? _broadcastTask;
    private Task? _acceptTask;
    private string _lastPairingCode = "";

    public SethuNode(string? dataDirectory = null, string? deviceName = null,
        int udpPort = SethuConstants.DefaultUdpPort, int tcpPortStart = SethuConstants.TcpPortRangeStart,
        int tcpPortEnd = SethuConstants.TcpPortRangeEnd, TimeSpan? broadcastInterval = null)
    {
        DataDirectory = dataDirectory ?? Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Sethu-Windows");
        Directory.CreateDirectory(DataDirectory);
        UdpPort = udpPort;
        _tcpPortStart = tcpPortStart;
        _tcpPortEnd = tcpPortEnd;
        BroadcastInterval = broadcastInterval ?? TimeSpan.FromSeconds(5);
        var store = new LocalIdentityStore(DataDirectory);
        var loaded = store.LoadOrCreate();
        if (!string.IsNullOrWhiteSpace(deviceName))
        {
            var sanitized = DeviceNames.Sanitize(deviceName, "Windows PC");
            if (sanitized != loaded.DeviceName)
            {
                loaded = DeviceIdentity.Create(loaded.DeviceId, sanitized, loaded.DeviceType);
                store.Save(loaded);
            }
        }
        Identity = loaded;
        Certificate = SethuCertificate.LoadOrCreate(Path.Combine(DataDirectory, "device.pfx"), Identity.DeviceId);
        PairedStore = new PairedDeviceStore(Path.Combine(DataDirectory, "paired-devices.json"));
        foreach (var paired in PairedStore.All())
        {
            _devices[paired.DeviceId] = new SethuDeviceInfo
            {
                DeviceId = paired.DeviceId, Name = paired.DeviceName, DeviceType = paired.DeviceType,
                IsPaired = true, State = "offline"
            };
        }
    }

    public IReadOnlyList<SethuDeviceInfo> Devices
    {
        get { lock (_sync) return _devices.Values.OrderBy(d => d.Name, StringComparer.OrdinalIgnoreCase).ToList(); }
    }

    public IReadOnlyList<ManualEndpoint> ManualEndpoints
    {
        get { lock (_sync) return _manualEndpoints.ToList(); }
    }

    public async Task StartAsync(CancellationToken ct = default)
    {
        if (_cts is not null) return;
        _cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
        var token = _cts.Token;
        _udp = new Socket(AddressFamily.InterNetwork, SocketType.Dgram, ProtocolType.Udp);
        _udp.EnableBroadcast = true;
        _udp.Bind(new IPEndPoint(IPAddress.Any, UdpPort));

        Exception? lastBind = null;
        for (var port = _tcpPortStart; port <= _tcpPortEnd; port++)
        {
            var listener = new TcpListener(IPAddress.Any, port);
            try
            {
                listener.Start();
                _tcpListener = listener;
                BoundTcpPort = port;
                break;
            }
            catch (Exception ex) when (ex is SocketException or InvalidOperationException)
            {
                lastBind = ex;
            }
        }
        if (_tcpListener is null)
            throw new TransportException("noAvailablePort", $"No free TCP port in {_tcpPortStart}-{_tcpPortEnd}: {lastBind?.Message}");

        _udpTask = Task.Run(() => UdpReceiveLoopAsync(token), token);
        _broadcastTask = Task.Run(() => BroadcastLoopAsync(token), token);
        _acceptTask = Task.Run(() => AcceptLoopAsync(token), token);
        try
        {
            _mdns = new MdnsDiscovery(Identity.DeviceId, UdpPort,
                peer => { _ = Task.Run(() => BroadcastIdentityAsync(token), token); });
            await _mdns.StartAsync(token).ConfigureAwait(false);
        }
        catch
        {
            // UDP broadcast/unicast discovery remains available if mDNS cannot bind.
            _mdns = null;
        }
        await BroadcastIdentityAsync(token).ConfigureAwait(false);
    }

    public async Task AddManualEndpointAsync(string input, CancellationToken ct = default)
    {
        var endpoint = ManualEndpoint.Parse(input);
        lock (_sync)
        {
            if (!_manualEndpoints.Contains(endpoint)) _manualEndpoints.Add(endpoint);
        }
        await SendIdentityToAsync(endpoint.Host, endpoint.Port, ct).ConfigureAwait(false);
        Changed?.Invoke();
    }

    public async Task RequestPairingAsync(CancellationToken ct = default)
    {
        var pair = Pairing ?? throw new TransportException("notConnected", "Pair and connect first");
        await pair.RequestAsync(ct).ConfigureAwait(false);
    }

    public async Task AcceptPairingAsync(CancellationToken ct = default)
    {
        var pair = Pairing ?? throw new TransportException("notConnected", "Pair and connect first");
        await pair.AcceptAsync(ct).ConfigureAwait(false);
    }

    public async Task RejectPairingAsync(CancellationToken ct = default)
    {
        var pair = Pairing ?? throw new TransportException("notConnected", "Pair and connect first");
        await pair.RejectAsync(ct).ConfigureAwait(false);
    }

    public async Task UnpairAsync(CancellationToken ct = default)
    {
        var pair = Pairing;
        var link = Link;
        if (pair is not null) await pair.UnpairAsync(ct).ConfigureAwait(false);
        if (link is not null)
        {
            PairedStore.Remove(link.PeerIdentity.DeviceId);
            link.Close();
        }
        Unpaired?.Invoke();
        Changed?.Invoke();
    }

    public void Disconnect() => Link?.Close();

    public async Task SendAsync(NetworkPacket packet, CancellationToken ct = default)
    {
        var link = Link ?? throw new TransportException("notConnected", "Not connected");
        await link.SendAsync(packet, ct).ConfigureAwait(false);
    }

    public async Task BroadcastIdentityAsync(CancellationToken ct = default)
    {
        var socket = _udp;
        if (socket is null) return;
        var bytes = Encoding.UTF8.GetBytes(new BroadcastIdentity(Identity.DeviceId, Identity.DeviceName,
            Identity.DeviceType, Identity.ProtocolVersion, BoundTcpPort).ToPacket().EncodeLine());
        var targets = new List<IPEndPoint> { new(IPAddress.Broadcast, UdpPort) };
        try
        {
            foreach (var nic in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (nic.OperationalStatus != OperationalStatus.Up || nic.NetworkInterfaceType == NetworkInterfaceType.Loopback)
                    continue;
                foreach (var ua in nic.GetIPProperties().UnicastAddresses)
                {
                    if (ua.Address.AddressFamily != AddressFamily.InterNetwork || ua.IPv4Mask is null) continue;
                    var ip = ua.Address.GetAddressBytes();
                    var mask = ua.IPv4Mask.GetAddressBytes();
                    var broadcast = new byte[4];
                    for (var i = 0; i < 4; i++) broadcast[i] = (byte)(ip[i] | ~mask[i]);
                    targets.Add(new IPEndPoint(new IPAddress(broadcast), UdpPort));
                }
            }
        }
        catch { }
        foreach (var endpoint in targets.Distinct())
        {
            try { await socket.SendToAsync(bytes, SocketFlags.None, endpoint, ct).ConfigureAwait(false); } catch { }
        }
        List<ManualEndpoint> manual;
        lock (_sync) manual = _manualEndpoints.ToList();
        foreach (var endpoint in manual)
        {
            try { await SendIdentityToAsync(endpoint.Host, endpoint.Port, ct).ConfigureAwait(false); } catch { }
        }
    }

    private async Task SendIdentityToAsync(string host, int port, CancellationToken ct)
    {
        var socket = _udp;
        if (socket is null) return;
        var bytes = Encoding.UTF8.GetBytes(new BroadcastIdentity(Identity.DeviceId, Identity.DeviceName,
            Identity.DeviceType, Identity.ProtocolVersion, BoundTcpPort).ToPacket().EncodeLine());
        var addresses = await Dns.GetHostAddressesAsync(host, ct).ConfigureAwait(false);
        var address = addresses.FirstOrDefault(a => a.AddressFamily == AddressFamily.InterNetwork);
        if (address is null) return;
        await socket.SendToAsync(bytes, SocketFlags.None, new IPEndPoint(address, port), ct).ConfigureAwait(false);
    }

    private async Task BroadcastLoopAsync(CancellationToken token)
    {
        while (!token.IsCancellationRequested)
        {
            try { await Task.Delay(BroadcastInterval, token).ConfigureAwait(false); } catch (OperationCanceledException) { break; }
            await BroadcastIdentityAsync(token).ConfigureAwait(false);
        }
    }

    private async Task UdpReceiveLoopAsync(CancellationToken token)
    {
        var buffer = new byte[65536];
        var socket = _udp!;
        EndPoint any = new IPEndPoint(IPAddress.Any, 0);
        while (!token.IsCancellationRequested)
        {
            try
            {
                var result = await socket.ReceiveFromAsync(buffer, SocketFlags.None, any, token).ConfigureAwait(false);
                var text = Encoding.UTF8.GetString(buffer, 0, result.ReceivedBytes).Trim();
                if (text.Length == 0 || text.Length > SethuConstants.MaxPacketLineBytes) continue;
                NetworkPacket packet;
                try { packet = NetworkPacket.Decode(text); } catch (PacketCodecException) { continue; }
                var identity = BroadcastIdentity.TryFromPacket(packet);
                if (identity is null || identity.DeviceId == Identity.DeviceId) continue;
                var address = (result.RemoteEndPoint as IPEndPoint)?.Address.ToString() ?? "";
                bool connect;
                lock (_sync)
                {
                    if (!_devices.TryGetValue(identity.DeviceId, out var device))
                    {
                        device = new SethuDeviceInfo { DeviceId = identity.DeviceId };
                        _devices[identity.DeviceId] = device;
                    }
                    device.Name = identity.DeviceName;
                    device.DeviceType = identity.DeviceType;
                    device.Address = address;
                    device.TcpPort = identity.TcpPort;
                    device.ProtocolVersion = identity.ProtocolVersion;
                    device.IsPaired = PairedStore.IsPaired(identity.DeviceId);
                    device.LastSeen = DateTimeOffset.UtcNow;
                    if (device.State is "offline" or "discovered" or "connecting" or "failed")
                        device.State = Link is not null && Link.PeerIdentity.DeviceId == identity.DeviceId ? "connected" : "discovered";
                    connect = Link is null && !_connecting.Contains(identity.DeviceId);
                }
                Changed?.Invoke();
                if (connect) _ = Task.Run(() => ConnectDeviceAsync(identity.DeviceId, token), token);
            }
            catch (OperationCanceledException) { break; }
            catch (ObjectDisposedException) { break; }
            catch (SocketException) { if (token.IsCancellationRequested) break; }
            catch { }
        }
    }

    private async Task AcceptLoopAsync(CancellationToken token)
    {
        var listener = _tcpListener!;
        while (!token.IsCancellationRequested)
        {
            TcpClient client;
            try { client = await listener.AcceptTcpClientAsync(token).ConfigureAwait(false); }
            catch (OperationCanceledException) { break; }
            catch (ObjectDisposedException) { break; }
            catch (SocketException) { if (token.IsCancellationRequested) break; continue; }
            var accepted = new AcceptedClient(client);
            _ = Task.Run(async () =>
            {
                try
                {
                    var link = await TransportLinkFactory.AcceptAsync(accepted, Identity, Certificate, PairedStore, token).ConfigureAwait(false);
                    await AdoptLinkAsync(link).ConfigureAwait(false);
                }
                catch (Exception ex)
                {
                    client.Dispose();
                    LastError = ex.Message;
                    Changed?.Invoke();
                }
            }, token);
        }
    }

    private async Task ConnectDeviceAsync(string deviceId, CancellationToken token)
    {
        SethuDeviceInfo? snapshot;
        lock (_sync)
        {
            if (Link is not null || _connecting.Contains(deviceId)) return;
            if (!_devices.TryGetValue(deviceId, out var device) || string.IsNullOrEmpty(device.Address)) return;
            _connecting.Add(deviceId);
            device.State = "connecting";
            snapshot = new SethuDeviceInfo
            {
                DeviceId = device.DeviceId, Name = device.Name, DeviceType = device.DeviceType,
                Address = device.Address, TcpPort = device.TcpPort, ProtocolVersion = device.ProtocolVersion,
                IsPaired = PairedStore.IsPaired(deviceId)
            };
        }
        Changed?.Invoke();
        try
        {
            var pinned = PairedStore.GetPinnedCertificate(deviceId);
            var link = await TransportLinkFactory.ConnectAsync(snapshot.Address, snapshot.TcpPort, Identity, Certificate,
                snapshot.DeviceId, snapshot.ProtocolVersion, pinned, snapshot.IsPaired && pinned is not null, token).ConfigureAwait(false);
            lock (_sync) _connecting.Remove(deviceId);
            await AdoptLinkAsync(link).ConfigureAwait(false);
        }
        catch (Exception ex)
        {
            lock (_sync)
            {
                _connecting.Remove(deviceId);
                if (_devices.TryGetValue(deviceId, out var device)) device.State = "failed";
            }
            LastError = ex.Message;
            Changed?.Invoke();
        }
    }

    private async Task AdoptLinkAsync(TransportLink link)
    {
        lock (_sync)
        {
            if (Link is not null)
            {
                link.Close();
                return;
            }
            Link = link;
            if (!_devices.TryGetValue(link.PeerIdentity.DeviceId, out var device))
            {
                device = new SethuDeviceInfo { DeviceId = link.PeerIdentity.DeviceId, Address = link.RemoteAddress };
                _devices[link.PeerIdentity.DeviceId] = device;
            }
            device.Name = link.PeerIdentity.DeviceName;
            device.DeviceType = link.PeerIdentity.DeviceType;
            device.ProtocolVersion = link.PeerIdentity.ProtocolVersion;
            device.IsPaired = link.IsPaired;
            device.Address = link.RemoteAddress;
            if (device.TcpPort <= 0) device.TcpPort = SethuConstants.DefaultTcpPort;
            device.State = "connected";
            device.LastSeen = DateTimeOffset.UtcNow;
        }
        var session = new PairingSession(Link!, Certificate.PublicKeySpki);
        session.Changed += () =>
        {
            var state = session.State;
            if (state == PairingState.Incoming && session.PairCode.Length > 0 && session.PairCode != _lastPairingCode)
            {
                _lastPairingCode = session.PairCode;
                PairingRequested?.Invoke(link.PeerIdentity.DeviceName, session.PairCode);
            }
            Changed?.Invoke();
        };
        session.Paired += identity =>
        {
            PairedStore.MarkPaired(identity, link.PeerCertificateDer);
            lock (_sync)
            {
                if (_devices.TryGetValue(identity.DeviceId, out var device))
                {
                    device.IsPaired = true;
                    device.State = "connected";
                }
            }
            Paired?.Invoke(identity);
            Changed?.Invoke();
            _ = Task.Run(() => SendServiceStateAsync(link));
        };
        session.Unpaired += () =>
        {
            PairedStore.Remove(link.PeerIdentity.DeviceId);
            lock (_sync)
            {
                if (_devices.TryGetValue(link.PeerIdentity.DeviceId, out var device)) device.IsPaired = false;
            }
            Unpaired?.Invoke();
            Changed?.Invoke();
        };
        lock (_sync) Pairing = session;
        Changed?.Invoke();
        if (link.IsPaired) _ = Task.Run(() => SendServiceStateAsync(link));
        await Task.CompletedTask;
        _ = Task.Run(() => ReadLoopAsync(link, session, _cts?.Token ?? CancellationToken.None));
    }

    private async Task ReadLoopAsync(TransportLink link, PairingSession session, CancellationToken token)
    {
        string? reason = null;
        try
        {
            while (!token.IsCancellationRequested && ReferenceEquals(Link, link))
            {
                var packet = await link.ReadAsync(token).ConfigureAwait(false);
                if (packet is null) break;
                if (packet.Type == SethuConstants.Pair)
                {
                    await session.HandleAsync(PairRequest.Parse(packet), token).ConfigureAwait(false);
                }
                else
                {
                    if (packet.Type == SethuConstants.ServiceState)
                    {
                        PeerServiceModes = SethuServicesCatalog.ParseAnnouncement(packet);
                        Changed?.Invoke();
                    }
                    PacketReceived?.Invoke(packet);
                }
            }
        }
        catch (Exception ex)
        {
            reason = ex.Message;
        }
        bool wasCurrent;
        bool shouldReconnect = false;
        string peerId = link.PeerIdentity.DeviceId;
        lock (_sync)
        {
            wasCurrent = ReferenceEquals(Link, link);
            if (wasCurrent)
            {
                Link = null;
                Pairing = null;
                _lastPairingCode = "";
                if (_devices.TryGetValue(peerId, out var device))
                {
                    device.State = "offline";
                    shouldReconnect = device.IsPaired;
                }
            }
        }
        link.Close();
        LastError = reason;
        if (wasCurrent)
        {
            Changed?.Invoke();
            if (shouldReconnect && token is { IsCancellationRequested: false } && _cts is not null)
                _ = Task.Run(() => ReconnectLoopAsync(peerId, token), token);
        }
    }

    private async Task SendServiceStateAsync(TransportLink link)
    {
        if (!link.IsPaired || link.IsClosed) return;
        try
        {
            var body = SethuServicesCatalog.BuildAnnouncement(DateTimeOffset.UtcNow.ToUnixTimeMilliseconds());
            await link.SendAsync(new NetworkPacket(SethuConstants.ServiceState, body)).ConfigureAwait(false);
        }
        catch { }
    }

    private async Task ReconnectLoopAsync(string deviceId, CancellationToken token)
    {
        for (var attempt = 0; attempt < 3 && !token.IsCancellationRequested; attempt++)
        {
            try { await Task.Delay(TimeSpan.FromSeconds(Math.Min(8, 1 << attempt)), token).ConfigureAwait(false); }
            catch (OperationCanceledException) { return; }
            if (Link is not null) return;
            await ConnectDeviceAsync(deviceId, token).ConfigureAwait(false);
            if (Link is not null) return;
        }
    }

    public async ValueTask DisposeAsync()
    {
        try { _cts?.Cancel(); } catch { }
        try { _udp?.Close(); } catch { }
        try { _tcpListener?.Stop(); } catch { }
        if (_mdns is not null) { try { await _mdns.DisposeAsync().ConfigureAwait(false); } catch { } }
        Link?.Close();
        var tasks = new[] { _udpTask, _broadcastTask, _acceptTask }.Where(t => t is not null).Cast<Task>().ToArray();
        try { if (tasks.Length > 0) await Task.WhenAll(tasks).WaitAsync(TimeSpan.FromSeconds(2)).ConfigureAwait(false); } catch { }
        Certificate.Dispose();
        _cts?.Dispose();
        _cts = null;
    }
}
