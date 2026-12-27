using System.Buffers.Binary;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Text;
using Sethu.Windows.Core.Protocol;

namespace Sethu.Windows.Core.Transport;

/// <summary>Minimal DNS-SD/mDNS codec for _sethu._udp.local (PTR/SRV/TXT).</summary>
public static class MdnsCodec
{
    public const string Service = "_sethu._udp.local";
    public const string MulticastAddress = "224.0.0.251";
    public const int MulticastPort = 5353;

    public static byte[] BuildResponse(string deviceId, int port, int ttl = 120)
    {
        if (!DeviceIds.IsValid(deviceId)) throw new ArgumentException("Invalid device id", nameof(deviceId));
        var instance = $"{deviceId}.{Service}";
        var target = $"sethu-{deviceId[..8]}.local";
        var packet = new List<byte>();
        WriteHeader(packet, 0x8400, 0, 1, 0, 2);
        WriteName(packet, Service);
        WriteU16(packet, 12); WriteU16(packet, 1); WriteU32(packet, (uint)ttl);
        var rdataLenPos = packet.Count; WriteU16(packet, 0);
        var rdataStart = packet.Count; WriteName(packet, instance);
        PatchU16(packet, rdataLenPos, (ushort)(packet.Count - rdataStart));

        WriteName(packet, instance);
        WriteU16(packet, 33); WriteU16(packet, 0x8001); WriteU32(packet, (uint)ttl);
        rdataLenPos = packet.Count; WriteU16(packet, 0);
        rdataStart = packet.Count;
        WriteU16(packet, 0); WriteU16(packet, 0); WriteU16(packet, (ushort)port);
        WriteName(packet, target);
        PatchU16(packet, rdataLenPos, (ushort)(packet.Count - rdataStart));

        WriteName(packet, instance);
        WriteU16(packet, 16); WriteU16(packet, 0x8001); WriteU32(packet, (uint)ttl);
        var txt = new List<byte>();
        foreach (var entry in new[] { $"id={deviceId}", "protocol=8" })
        {
            var bytes = Encoding.UTF8.GetBytes(entry);
            txt.Add((byte)bytes.Length); txt.AddRange(bytes);
        }
        WriteU16(packet, (ushort)txt.Count);
        packet.AddRange(txt);
        return packet.ToArray();
    }

    public static byte[] BuildQuery()
    {
        var packet = new List<byte>();
        WriteHeader(packet, 0, 1, 0, 0, 0);
        WriteName(packet, Service);
        WriteU16(packet, 12); WriteU16(packet, 1);
        return packet.ToArray();
    }

    public static IReadOnlyList<string> ParseServiceDeviceIds(byte[] packet)
    {
        var found = new List<string>();
        if (packet.Length < 12) return found;
        var flags = BinaryPrimitives.ReadUInt16BigEndian(packet.AsSpan(2));
        if ((flags & 0x8000) == 0) return found; // only responses carry records
        int qd = BinaryPrimitives.ReadUInt16BigEndian(packet.AsSpan(4));
        int an = BinaryPrimitives.ReadUInt16BigEndian(packet.AsSpan(6));
        int ns = BinaryPrimitives.ReadUInt16BigEndian(packet.AsSpan(8));
        int ar = BinaryPrimitives.ReadUInt16BigEndian(packet.AsSpan(10));
        var offset = 12;
        for (var i = 0; i < qd; i++)
        {
            if (!TrySkipName(packet, ref offset) || offset + 4 > packet.Length) return found;
            offset += 4;
        }
        for (var i = 0; i < an + ns + ar; i++)
        {
            if (!TryReadName(packet, ref offset, out var owner) || offset + 10 > packet.Length) break;
            var type = BinaryPrimitives.ReadUInt16BigEndian(packet.AsSpan(offset));
            var rdlen = BinaryPrimitives.ReadUInt16BigEndian(packet.AsSpan(offset + 8));
            offset += 10;
            if (offset + rdlen > packet.Length) break;
            var rdataOffset = offset;
            if (type == 12 && TryReadName(packet, ref rdataOffset, out var ptrTarget))
                AddIfSethuService(ptrTarget, found);
            else if (type == 33 && TryReadName(packet, ref rdataOffset, out _))
                AddIfSethuService(owner, found);
            offset += rdlen;
        }
        return found.Distinct(StringComparer.Ordinal).ToList();
    }

    public static bool IsSethuQuery(byte[] packet)
    {
        if (packet.Length < 12) return false;
        var flags = BinaryPrimitives.ReadUInt16BigEndian(packet.AsSpan(2));
        if ((flags & 0x8000) != 0) return false;
        return Encoding.ASCII.GetString(packet).Contains("_sethu", StringComparison.OrdinalIgnoreCase);
    }

    private static void AddIfSethuService(string name, List<string> results)
    {
        const string suffix = "." + Service;
        if (!name.EndsWith(suffix, StringComparison.OrdinalIgnoreCase)) return;
        var id = name[..^suffix.Length];
        if (id.Contains('.')) return;
        if (DeviceIds.IsValid(id)) results.Add(id);
    }

    private static bool TryReadName(byte[] packet, ref int offset, out string name)
    {
        name = "";
        var labels = new List<string>();
        var pos = offset;
        var jumped = false;
        var nextOffset = offset;
        var guard = 0;
        while (pos < packet.Length && guard++ < 128)
        {
            var len = packet[pos];
            if (len == 0)
            {
                if (!jumped) nextOffset = pos + 1;
                offset = nextOffset;
                name = string.Join(".", labels);
                return true;
            }
            if ((len & 0xC0) == 0xC0)
            {
                if (pos + 1 >= packet.Length) return false;
                var pointer = ((len & 0x3F) << 8) | packet[pos + 1];
                if (!jumped) nextOffset = pos + 2;
                jumped = true;
                if (pointer >= packet.Length || pointer >= pos) return false;
                pos = pointer;
                continue;
            }
            pos++;
            if (pos + len > packet.Length) return false;
            labels.Add(Encoding.UTF8.GetString(packet, pos, len));
            pos += len;
        }
        return false;
    }

    private static bool TrySkipName(byte[] packet, ref int offset) => TryReadName(packet, ref offset, out _);

    private static void WriteHeader(List<byte> p, ushort flags, ushort qd, ushort an, ushort ns, ushort ar)
    {
        WriteU16(p, 0); WriteU16(p, flags); WriteU16(p, qd); WriteU16(p, an); WriteU16(p, ns); WriteU16(p, ar);
    }

    private static void WriteName(List<byte> p, string name)
    {
        foreach (var label in name.Split('.', StringSplitOptions.RemoveEmptyEntries))
        {
            var bytes = Encoding.UTF8.GetBytes(label);
            if (bytes.Length > 63) throw new ArgumentException("DNS label too long");
            p.Add((byte)bytes.Length); p.AddRange(bytes);
        }
        p.Add(0);
    }

    private static void WriteU16(List<byte> p, int value) { p.Add((byte)(value >> 8)); p.Add((byte)value); }
    private static void WriteU32(List<byte> p, uint value) => p.AddRange(BitConverter.GetBytes(value).Reverse());
    private static void PatchU16(List<byte> p, int offset, int value) { p[offset] = (byte)(value >> 8); p[offset + 1] = (byte)value; }
}

/// <summary>UDP multicast mDNS advertiser/browser for _sethu._udp.local.</summary>
public sealed class MdnsDiscovery : IAsyncDisposable
{
    private readonly string _deviceId;
    private readonly int _port;
    private readonly Action<string> _onPeer;
    private readonly int _mdnsPort;
    private readonly byte[] _response;
    private readonly byte[] _query = MdnsCodec.BuildQuery();
    private Socket? _socket;
    private CancellationTokenSource? _cts;
    private Task? _loop;
    private Task? _announce;

    public MdnsDiscovery(string deviceId, int port, Action<string> onPeer, int mdnsPort = MdnsCodec.MulticastPort)
    {
        _deviceId = deviceId;
        _port = port;
        _onPeer = onPeer;
        _mdnsPort = mdnsPort;
        _response = MdnsCodec.BuildResponse(deviceId, port);
    }

    public Task StartAsync(CancellationToken ct = default)
    {
        var socket = new Socket(AddressFamily.InterNetwork, SocketType.Dgram, ProtocolType.Udp);
        socket.SetSocketOption(SocketOptionLevel.Socket, SocketOptionName.ReuseAddress, true);
        try { socket.SetSocketOption(SocketOptionLevel.IP, SocketOptionName.MulticastTimeToLive, 255); } catch { }
        socket.Bind(new IPEndPoint(IPAddress.Any, _mdnsPort));
        try { socket.SetSocketOption(SocketOptionLevel.IP, SocketOptionName.AddMembership,
            new MulticastOption(IPAddress.Parse(MdnsCodec.MulticastAddress), IPAddress.Any)); } catch { }
        _socket = socket;
        _cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
        var token = _cts.Token;
        _loop = Task.Run(() => ReceiveLoopAsync(token), token);
        _announce = Task.Run(() => AnnounceLoopAsync(token), token);
        return Task.CompletedTask;
    }

    private async Task AnnounceLoopAsync(CancellationToken token)
    {
        try { await SendAsync(_query, token).ConfigureAwait(false); } catch { }
        while (!token.IsCancellationRequested)
        {
            try { await SendAsync(_response, token).ConfigureAwait(false); } catch { }
            try { await Task.Delay(3000, token).ConfigureAwait(false); } catch (OperationCanceledException) { break; }
        }
    }

    private async Task SendAsync(byte[] data, CancellationToken token)
    {
        var socket = _socket;
        if (socket is null) return;
        await socket.SendToAsync(data, SocketFlags.None,
            new IPEndPoint(IPAddress.Parse(MdnsCodec.MulticastAddress), _mdnsPort), token).ConfigureAwait(false);
    }

    private async Task ReceiveLoopAsync(CancellationToken token)
    {
        var buffer = new byte[9000];
        var socket = _socket!;
        EndPoint any = new IPEndPoint(IPAddress.Any, 0);
        while (!token.IsCancellationRequested)
        {
            try
            {
                var result = await socket.ReceiveFromAsync(buffer, SocketFlags.None, any, token).ConfigureAwait(false);
                var packet = buffer.AsSpan(0, result.ReceivedBytes).ToArray();
                if (MdnsCodec.IsSethuQuery(packet))
                {
                    try { await SendAsync(_response, token).ConfigureAwait(false); } catch { }
                }
                else
                {
                    foreach (var id in MdnsCodec.ParseServiceDeviceIds(packet))
                    {
                        if (id == _deviceId) continue;
                        try { _onPeer(id); } catch { }
                    }
                }
            }
            catch (OperationCanceledException) { break; }
            catch (ObjectDisposedException) { break; }
            catch (SocketException) { if (token.IsCancellationRequested) break; }
            catch { }
        }
    }

    public async ValueTask DisposeAsync()
    {
        try { _cts?.Cancel(); } catch { }
        try { _socket?.Close(); } catch { }
        var tasks = new[] { _loop, _announce }.Where(t => t is not null).Cast<Task>().ToArray();
        try { if (tasks.Length > 0) await Task.WhenAll(tasks).WaitAsync(TimeSpan.FromSeconds(1)); } catch { }
        _cts?.Dispose();
    }
}
