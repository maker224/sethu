using System.Text.Json;
using System.Text.Json.Nodes;
using Sethu.Windows.Core.Protocol;

namespace Sethu.Windows.Core;

/// <summary>Local Windows/macOS preview identity persisted outside the repo.</summary>
public sealed class LocalIdentityStore
{
    public string DirectoryPath { get; }
    public string FilePath => Path.Combine(DirectoryPath, "identity.json");

    public LocalIdentityStore(string? directoryPath = null)
    {
        DirectoryPath = directoryPath ?? Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Sethu-Windows");
    }

    public DeviceIdentity LoadOrCreate()
    {
        try
        {
            if (File.Exists(FilePath))
            {
                var parsed = JsonNode.Parse(File.ReadAllText(FilePath))?.AsObject();
                if (parsed is not null)
                {
                    var id = parsed["deviceId"]?.GetValue<string>() ?? "";
                    if (DeviceIds.IsValid(id))
                    {
                        var name = DeviceNames.Sanitize(parsed["deviceName"]?.GetValue<string>(), DefaultName());
                        var type = parsed["deviceType"]?.GetValue<string>() ?? "desktop";
                        if (!DeviceTypes.IsValid(type)) type = "desktop";
                        return DeviceIdentity.Create(id, name, type);
                    }
                }
            }
        }
        catch
        {
            // Corrupt local identity falls through to a fresh one.
        }

        var identity = DeviceIdentity.Create(DeviceIds.Generate(), DefaultName(), "desktop");
        Save(identity);
        return identity;
    }

    public void Save(DeviceIdentity identity)
    {
        try
        {
            Directory.CreateDirectory(DirectoryPath);
            var json = new JsonObject
            {
                ["deviceId"] = identity.DeviceId,
                ["deviceName"] = identity.DeviceName,
                ["deviceType"] = identity.DeviceType,
                ["protocolVersion"] = identity.ProtocolVersion
            }.ToJsonString(new JsonSerializerOptions { WriteIndented = true });
            File.WriteAllText(FilePath, json);
        }
        catch
        {
            // Preview identity persistence is best-effort.
        }
    }

    private static string DefaultName() => DeviceNames.Sanitize(Environment.MachineName, "Windows PC");
}
