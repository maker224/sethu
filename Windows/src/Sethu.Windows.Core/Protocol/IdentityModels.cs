using System.Security.Cryptography;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

namespace Sethu.Windows.Core.Protocol;

public static class DeviceIds
{
    public static string Generate() =>
        Convert.ToHexString(RandomNumberGenerator.GetBytes(16)).ToLowerInvariant();

    public static bool IsValid(string? value) =>
        !string.IsNullOrEmpty(value) && Regex.IsMatch(value, "^[A-Za-z0-9_-]{32,38}$");
}

public static class DeviceNames
{
    private static readonly char[] Forbidden = "\"',;:.!?()[]<>".ToCharArray();

    public static string Sanitize(string? raw, string fallback = "Windows")
    {
        var filtered = (raw ?? string.Empty).Where(ch => !Forbidden.Contains(ch)).ToArray();
        var cleaned = string.Join(' ', new string(filtered).Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries));
        var trimmed = cleaned.Length > SethuConstants.MaxDeviceNameLength
            ? cleaned[..SethuConstants.MaxDeviceNameLength].Trim()
            : cleaned.Trim();
        return trimmed.Length == 0 ? fallback : trimmed;
    }

    public static bool IsValid(string? value) =>
        !string.IsNullOrEmpty(value) && value.Length <= SethuConstants.MaxDeviceNameLength
        && value == value.Trim() && !value.Any(Forbidden.Contains);
}

public static class DeviceTypes
{
    public static readonly IReadOnlyList<string> All = new[] { "desktop", "laptop", "phone", "tablet", "tv" };
    public static bool IsValid(string? value) => value is not null && All.Contains(value);
}

public sealed record DeviceIdentity(
    string DeviceId,
    string DeviceName,
    string DeviceType,
    int ProtocolVersion,
    Capabilities Capabilities)
{
    public static DeviceIdentity Create(string deviceId, string deviceName, string deviceType = "desktop", Capabilities? capabilities = null)
    {
        if (!DeviceIds.IsValid(deviceId)) throw new ArgumentException("Invalid device ID", nameof(deviceId));
        if (!DeviceNames.IsValid(deviceName)) throw new ArgumentException("Invalid device name", nameof(deviceName));
        if (!DeviceTypes.IsValid(deviceType)) throw new ArgumentException("Invalid device type", nameof(deviceType));
        return new DeviceIdentity(deviceId, deviceName, deviceType, SethuConstants.ProtocolVersion, capabilities ?? Capabilities.Default);
    }

    public JsonObject ToJsonObject(bool includeCapabilities = true)
    {
        var body = new JsonObject
        {
            ["deviceId"] = DeviceId,
            ["deviceName"] = DeviceName,
            ["deviceType"] = DeviceType,
            ["protocolVersion"] = ProtocolVersion
        };
        if (includeCapabilities)
        {
            body["incomingCapabilities"] = NetworkPacket.ToJsonArray(Capabilities.Incoming);
            body["outgoingCapabilities"] = NetworkPacket.ToJsonArray(Capabilities.Outgoing);
        }
        return body;
    }

    public static DeviceIdentity FromBody(JsonObject body)
    {
        var id = body["deviceId"]?.GetValue<string>() ?? "";
        if (!DeviceIds.IsValid(id)) throw new PacketCodecException("invalidField", "Invalid deviceId");
        var name = DeviceNames.Sanitize(body["deviceName"]?.GetValue<string>());
        var type = body["deviceType"]?.GetValue<string>() ?? "desktop";
        if (!DeviceTypes.IsValid(type)) type = "desktop";
        var version = ReadLong(body, "protocolVersion") ?? 0;
        if (version < SethuConstants.MinSupportedProtocolVersion || version > SethuConstants.ProtocolVersion)
            throw new PacketCodecException("invalidField", $"Unsupported protocolVersion {version}");
        var incoming = ReadStrings(body, "incomingCapabilities");
        var outgoing = ReadStrings(body, "outgoingCapabilities");
        return DeviceIdentity.Create(id, name, type, new Capabilities(incoming, outgoing));
    }

    public static long? ReadLong(JsonObject body, string field) =>
        NetworkPacket.TryGetLong(body[field], out var parsed) ? parsed : null;

    public static List<string> ReadStrings(JsonObject body, string field)
    {
        var result = new List<string>();
        if (body[field] is JsonArray array)
            foreach (var node in array)
                if (node is JsonValue value && value.TryGetValue<string>(out var text) && !string.IsNullOrEmpty(text))
                    result.Add(text);
        return result;
    }
}

public sealed record BroadcastIdentity(
    string DeviceId,
    string DeviceName,
    string DeviceType,
    int ProtocolVersion,
    int TcpPort)
{
    public NetworkPacket ToPacket()
    {
        if (!DeviceIds.IsValid(DeviceId)) throw new ArgumentException("Invalid device ID");
        if (!DeviceNames.IsValid(DeviceName)) throw new ArgumentException("Invalid device name");
        if (!DeviceTypes.IsValid(DeviceType)) throw new ArgumentException("Invalid device type");
        if (TcpPort is < 1 or > 65535) throw new ArgumentException("Invalid TCP port");
        var body = new JsonObject
        {
            ["deviceId"] = DeviceId,
            ["deviceName"] = DeviceName,
            ["deviceType"] = DeviceType,
            ["protocolVersion"] = ProtocolVersion,
            ["incomingCapabilities"] = new JsonArray(),
            ["outgoingCapabilities"] = new JsonArray(),
            ["tcpPort"] = TcpPort
        };
        return new NetworkPacket(SethuConstants.Identity, body);
    }

    public static BroadcastIdentity? TryFromPacket(NetworkPacket packet, int defaultTcpPort = SethuConstants.DefaultTcpPort)
    {
        if (packet.Type != SethuConstants.Identity) return null;
        var id = packet.GetString("deviceId");
        if (!DeviceIds.IsValid(id)) return null;
        var version = (int)(packet.GetLong("protocolVersion") ?? 0);
        if (version < SethuConstants.MinSupportedProtocolVersion || version > SethuConstants.ProtocolVersion) return null;
        var name = DeviceNames.Sanitize(packet.GetString("deviceName") ?? "Unknown");
        var type = packet.GetString("deviceType") ?? "desktop";
        if (!DeviceTypes.IsValid(type)) type = "desktop";
        var port = (int)(packet.GetLong("tcpPort") ?? defaultTcpPort);
        if (port is < 1 or > 65535) port = defaultTcpPort;
        return new BroadcastIdentity(id!, name, type, version, port);
    }
}

public sealed record TargetedIdentity(
    string DeviceId,
    int ProtocolVersion,
    string TargetDeviceId,
    int TargetProtocolVersion,
    string? DeviceName = null,
    string? DeviceType = null)
{
    public NetworkPacket ToPacket()
    {
        if (!DeviceIds.IsValid(DeviceId) || !DeviceIds.IsValid(TargetDeviceId))
            throw new ArgumentException("Invalid device ID");
        var body = new JsonObject
        {
            ["deviceId"] = DeviceId,
            ["protocolVersion"] = ProtocolVersion,
            ["targetDeviceId"] = TargetDeviceId,
            ["targetProtocolVersion"] = TargetProtocolVersion
        };
        if (DeviceName is not null) body["deviceName"] = DeviceName;
        if (DeviceType is not null) body["deviceType"] = DeviceType;
        return new NetworkPacket(SethuConstants.Identity, body);
    }

    public static TargetedIdentity Parse(NetworkPacket packet)
    {
        if (packet.Type != SethuConstants.Identity)
            throw new PacketCodecException("invalidField", "Expected sethu.identity");
        var id = packet.GetString("deviceId") ?? "";
        var target = packet.GetString("targetDeviceId") ?? "";
        if (!DeviceIds.IsValid(id) || !DeviceIds.IsValid(target))
            throw new PacketCodecException("invalidField", "Invalid targeted identity device IDs");
        var version = (int)(packet.GetLong("protocolVersion") ?? 0);
        var targetVersion = (int)(packet.GetLong("targetProtocolVersion") ?? 0);
        return new TargetedIdentity(id, version, target, targetVersion,
            packet.GetString("deviceName"), packet.GetString("deviceType"));
    }
}

public sealed record PairRequest(bool Pair, long? Timestamp = null)
{
    public const long MaxTimestampSkewSeconds = 1_800;

    public bool IsFresh(long nowSeconds) =>
        Timestamp is { } ts && ts >= nowSeconds - MaxTimestampSkewSeconds && ts <= nowSeconds + MaxTimestampSkewSeconds;

    public NetworkPacket ToPacket()
    {
        var body = new JsonObject { ["pair"] = Pair };
        if (Timestamp is { } ts) body["timestamp"] = ts;
        return new NetworkPacket(SethuConstants.Pair, body);
    }

    public static PairRequest Parse(NetworkPacket packet)
    {
        if (packet.Type != SethuConstants.Pair)
            throw new PacketCodecException("invalidField", "Expected sethu.pair");
        if (packet.Body["pair"] is not JsonValue pairValue || !pairValue.TryGetValue<bool>(out var pair))
            throw new PacketCodecException("invalidField", "Pair packet requires boolean pair field");
        return new PairRequest(pair, packet.GetLong("timestamp"));
    }
}
