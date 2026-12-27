using System.Text.Json.Nodes;

namespace Sethu.Windows.Core.Protocol;

public sealed record SethuService(string Id, string Name, string Surface, string Description);

public static class SethuServicesCatalog
{
    public static readonly IReadOnlyList<SethuService> All = new[]
    {
        new SethuService("link", "Sethu Link", "Bridge", "Trusted discovery, pairing and presence"),
        new SethuService("vitals", "Sethu Vitals", "Bridge", "Battery, signal, connectivity and keep-awake"),
        new SethuService("clipboard", "Sethu Clipboard", "Bridge", "Synced clipboard timeline and OTP autofill"),
        new SethuService("vault", "Sethu Vault", "Drop", "Encrypted files, drops, SFTP and synced folders"),
        new SethuService("feed", "Sethu Feed", "Feed", "Mirrored notifications, media previews and SMS"),
        new SethuService("people", "Sethu People", "Feed", "Contacts, call activity and call etiquette"),
        new SethuService("studio", "Sethu Studio", "Remote", "Media, volume, remote input, presentation and Action Deck"),
        new SethuService("sentinel", "Sethu Sentinel", "Safety", "Find phone, lock, Step Away and Context Rules")
    };

    public static JsonObject BuildAnnouncement(long timestampMs, IReadOnlySet<string>? disabled = null)
    {
        var services = new JsonObject();
        foreach (var service in All)
            services[service.Id] = disabled?.Contains(service.Id) == true ? "disabled" : "native";
        return new JsonObject { ["services"] = services, ["timestampMs"] = timestampMs };
    }

    public static Dictionary<string, string> ParseAnnouncement(NetworkPacket packet)
    {
        var result = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        if (packet.Body["services"] is not JsonObject services) return result;
        foreach (var service in All)
        {
            var mode = services[service.Id] is JsonValue value && value.TryGetValue<string>(out var text) ? text : "";
            if (mode is "native" or "compatible" or "disabled" or "unavailable")
                result[service.Id] = mode;
        }
        return result;
    }
}
