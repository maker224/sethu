using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

namespace Sethu.Windows.Core.Protocol;

public sealed class PacketCodecException : Exception
{
    public string Code { get; }
    public PacketCodecException(string code, string message) : base(message) { Code = code; }
}

/// <summary>
/// Sethu protocol packet: one compact JSON object per line. Unknown
/// top-level and body fields are preserved for forward compatibility.
/// </summary>
public sealed class NetworkPacket
{
    private static readonly Regex TypePattern =
        new(@"^sethu(\.[a-z][A-Za-z0-9_]*)+$", RegexOptions.Compiled | RegexOptions.CultureInvariant);

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
        WriteIndented = false
    };

    private static readonly HashSet<string> KnownKeys = new(StringComparer.Ordinal)
    {
        "id", "type", "body", "payloadSize", "payloadTransferInfo"
    };

    public long Id { get; set; }
    public string Type { get; set; }
    public JsonObject Body { get; set; }
    public long? PayloadSize { get; set; }
    public JsonObject? PayloadTransferInfo { get; set; }
    public JsonObject ExtraFields { get; } = new();

    public NetworkPacket(
        string type,
        JsonObject? body = null,
        long id = 0,
        long? payloadSize = null,
        JsonObject? payloadTransferInfo = null,
        JsonObject? extraFields = null)
    {
        if (!IsValidType(type))
            throw new PacketCodecException("invalidPacketType", $"Invalid Sethu packet type: {type}");
        if (payloadSize is not null && payloadTransferInfo is null)
            throw new PacketCodecException("missingPayloadTransferInfo", "payloadSize requires payloadTransferInfo");
        if (payloadSize < -1)
            throw new PacketCodecException("invalidField", "payloadSize must be >= -1");

        Id = id;
        Type = type;
        Body = body?.DeepClone().AsObject() ?? new JsonObject();
        PayloadSize = payloadSize;
        PayloadTransferInfo = payloadTransferInfo?.DeepClone().AsObject();
        if (extraFields is not null)
        {
            foreach (var pair in extraFields)
                if (!KnownKeys.Contains(pair.Key))
                    ExtraFields[pair.Key] = pair.Value?.DeepClone();
        }
    }

    public static bool IsValidType(string? type) =>
        LegacyCompatAdapter.IsValidLegacyType(type)
        || (!string.IsNullOrEmpty(type) && TypePattern.IsMatch(type));

    public string EncodeLine() => EncodeJson() + "\n";

    public string EncodeJson()
    {
        var root = new JsonObject();
        foreach (var pair in ExtraFields)
            if (!KnownKeys.Contains(pair.Key))
                root[pair.Key] = pair.Value?.DeepClone();
        root["id"] = Id;
        root["type"] = Type;
        root["body"] = Body.DeepClone();
        if (PayloadSize is { } size)
            root["payloadSize"] = size;
        if (PayloadTransferInfo is { } info)
            root["payloadTransferInfo"] = info.DeepClone();
        return root.ToJsonString(JsonOptions);
    }

    public static NetworkPacket Decode(string line)
    {
        var text = line.Trim();
        JsonNode? node;
        try
        {
            node = JsonNode.Parse(text);
        }
        catch (JsonException ex)
        {
            throw new PacketCodecException("invalidJSON", $"Invalid packet JSON: {ex.Message}");
        }
        if (node is not JsonObject root)
            throw new PacketCodecException("invalidJSON", "Packet must be a JSON object");

        if (root["type"] is not JsonValue typeValue || !typeValue.TryGetValue<string>(out var type))
            throw new PacketCodecException("missingType", "Packet is missing type");
        if (!IsValidType(type))
            throw new PacketCodecException("invalidPacketType", $"Invalid Sethu packet type: {type}");

        long id = 0;
        if (root["id"] is { } idNode && idNode is not null)
        {
            if (idNode is not JsonValue idValue || !idValue.TryGetValue<long>(out id))
                throw new PacketCodecException("invalidField", "id must be an integer");
        }

        var body = new JsonObject();
        if (root["body"] is { } bodyNode)
        {
            if (bodyNode is not JsonObject bodyObject)
                throw new PacketCodecException("invalidField", "body must be an object");
            body = bodyObject.DeepClone().AsObject();
        }

        long? payloadSize = null;
        if (root["payloadSize"] is { } sizeNode)
        {
            if (sizeNode is not JsonValue sizeValue || !sizeValue.TryGetValue<long>(out var parsedSize))
                throw new PacketCodecException("invalidField", "payloadSize must be an integer");
            payloadSize = parsedSize;
        }

        JsonObject? transferInfo = null;
        if (root["payloadTransferInfo"] is { } infoNode)
        {
            if (infoNode is not JsonObject infoObject)
                throw new PacketCodecException("invalidField", "payloadTransferInfo must be an object");
            transferInfo = infoObject.DeepClone().AsObject();
        }

        var extra = new JsonObject();
        foreach (var pair in root)
            if (!KnownKeys.Contains(pair.Key))
                extra[pair.Key] = pair.Value?.DeepClone();

        return new NetworkPacket(type, body, id, payloadSize, transferInfo, extra);
    }

    public string? GetString(string field)
    {
        if (Body[field] is JsonValue value && value.TryGetValue<string>(out var result)) return result;
        return null;
    }

    public long? GetLong(string field) =>
        TryGetLong(Body[field], out var value) ? value : null;

    public static bool TryGetLong(JsonNode? node, out long value)
    {
        value = 0;
        if (node is not JsonValue jsonValue) return false;
        if (jsonValue.TryGetValue<long>(out value)) return true;
        if (jsonValue.TryGetValue<int>(out var i)) { value = i; return true; }
        if (jsonValue.TryGetValue<short>(out var s)) { value = s; return true; }
        if (jsonValue.TryGetValue<byte>(out var b)) { value = b; return true; }
        if (jsonValue.TryGetValue<uint>(out var ui)) { value = ui; return true; }
        if (jsonValue.TryGetValue<ulong>(out var ul) && ul <= long.MaxValue) { value = (long)ul; return true; }
        if (jsonValue.TryGetValue<double>(out var d) && d == Math.Truncate(d) && d >= long.MinValue && d <= long.MaxValue)
        {
            value = (long)d;
            return true;
        }
        if (jsonValue.TryGetValue<System.Text.Json.JsonElement>(out var element)
            && element.ValueKind == System.Text.Json.JsonValueKind.Number
            && element.TryGetInt64(out value)) return true;
        return false;
    }

    public bool GetBool(string field, bool fallback = false)
    {
        if (Body[field] is JsonValue value && value.TryGetValue<bool>(out var result)) return result;
        return fallback;
    }

    public IReadOnlyList<string> GetStringArray(string field)
    {
        if (Body[field] is not JsonArray array) return Array.Empty<string>();
        var result = new List<string>();
        foreach (var node in array)
            if (node is JsonValue value && value.TryGetValue<string>(out var text) && !string.IsNullOrEmpty(text))
                result.Add(text);
        return result;
    }

    public static JsonArray ToJsonArray(IEnumerable<string> values)
    {
        var array = new JsonArray();
        foreach (var value in values) array.Add(value);
        return array;
    }
}
