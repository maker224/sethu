using System.Net;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Text.Json;
using System.Text.Json.Nodes;
using Sethu.Windows.Core.Protocol;

namespace Sethu.Windows.Core.Transport;

/// <summary>RSA-2048 self-signed Sethu TLS identity (CN = deviceId).</summary>
public sealed class SethuCertificate : IDisposable
{
    public X509Certificate2 Certificate { get; }
    public string DeviceId { get; }
    public byte[] CertificateDer => Certificate.RawData;
    public byte[] PublicKeySpki => PublicKeySpkiOf(Certificate);
    public string? CommonName => Certificate.GetNameInfo(X509NameType.SimpleName, false);

    private SethuCertificate(X509Certificate2 certificate, string deviceId)
    {
        Certificate = certificate;
        DeviceId = deviceId;
    }

    private static X509KeyStorageFlags StorageFlags =>
        OperatingSystem.IsWindows()
            // SChannel cannot use ephemeral private keys for server auth (TLS
            // initiator role). Persist the key in the user key store on Windows.
            ? X509KeyStorageFlags.Exportable | X509KeyStorageFlags.UserKeySet | X509KeyStorageFlags.PersistKeySet
            : X509KeyStorageFlags.Exportable;

    public static SethuCertificate Generate(string deviceId)
    {
        if (!DeviceIds.IsValid(deviceId)) throw new ArgumentException("Invalid device ID", nameof(deviceId));
        using var rsa = RSA.Create(2048);
        var request = new CertificateRequest($"CN={deviceId}", rsa, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
        request.CertificateExtensions.Add(new X509BasicConstraintsExtension(false, false, 0, true));
        request.CertificateExtensions.Add(new X509KeyUsageExtension(
            X509KeyUsageFlags.DigitalSignature | X509KeyUsageFlags.KeyEncipherment, true));
        request.CertificateExtensions.Add(new X509EnhancedKeyUsageExtension(new OidCollection
        {
            new("1.3.6.1.5.5.7.3.1"), new("1.3.6.1.5.5.7.3.2")
        }, false));
        var raw = request.CreateSelfSigned(
            DateTimeOffset.UtcNow.AddMinutes(-5), DateTimeOffset.UtcNow.AddDays(3650));
        if (!OperatingSystem.IsWindows())
            return new SethuCertificate(raw, deviceId);
        var pfx = raw.Export(X509ContentType.Pfx);
        raw.Dispose();
        var cert = new X509Certificate2(pfx, (string?)null, StorageFlags);
        return new SethuCertificate(cert, deviceId);
    }

    public static SethuCertificate LoadOrCreate(string pfxPath, string deviceId)
    {
        if (File.Exists(pfxPath))
        {
            try
            {
                var der = File.ReadAllBytes(pfxPath);
                var loaded = new X509Certificate2(der, (string?)null, StorageFlags);
                if (CommonNameOf(loaded) == deviceId && loaded.HasPrivateKey)
                    return new SethuCertificate(loaded, deviceId);
                loaded.Dispose();
            }
            catch
            {
                // Regenerate an unreadable or stale local certificate.
            }
        }
        var generated = Generate(deviceId);
        generated.Save(pfxPath);
        return generated;
    }

    /// <summary>Independent X509 copy for a second concurrent TLS context (payload side-channel).</summary>
    public SethuCertificate Clone()
    {
        var pfx = Certificate.Export(X509ContentType.Pfx);
        var copy = new X509Certificate2(pfx, (string?)null, StorageFlags);
        return new SethuCertificate(copy, DeviceId);
    }

    public void Save(string pfxPath)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(pfxPath)!);
        File.WriteAllBytes(pfxPath, Certificate.Export(X509ContentType.Pfx));
        if (!OperatingSystem.IsWindows())
        {
            try { File.SetUnixFileMode(pfxPath, UnixFileMode.UserRead | UnixFileMode.UserWrite); } catch { }
        }
    }

    public static string? CommonNameOf(X509Certificate2 cert) =>
        cert.GetNameInfo(X509NameType.SimpleName, false);

    public static byte[] PublicKeySpkiOf(X509Certificate2 cert) =>
        cert.PublicKey.ExportSubjectPublicKeyInfo();

    public static byte[] PublicKeySpkiOf(byte[] certificateDer)
    {
        using var cert = new X509Certificate2(certificateDer);
        return PublicKeySpkiOf(cert);
    }

    public void Dispose() => Certificate.Dispose();
}

public sealed record PairedDevice(
    string DeviceId,
    string DeviceName,
    string DeviceType,
    string PinnedCertificateBase64,
    DateTimeOffset PairedAt);

public sealed class PairedDeviceStore
{
    public string FilePath { get; }
    private readonly object _lock = new();
    private Dictionary<string, PairedDevice> _paired = new(StringComparer.Ordinal);

    public PairedDeviceStore(string filePath)
    {
        FilePath = filePath;
        Load();
    }

    public void Load()
    {
        try
        {
            if (!File.Exists(FilePath)) return;
            var array = JsonNode.Parse(File.ReadAllText(FilePath))?.AsArray();
            if (array is null) return;
            var loaded = new Dictionary<string, PairedDevice>(StringComparer.Ordinal);
            foreach (var node in array)
            {
                if (node is not JsonObject obj) continue;
                var id = obj["deviceId"]?.GetValue<string>();
                var cert = obj["pinnedCertificateBase64"]?.GetValue<string>();
                if (!DeviceIds.IsValid(id) || string.IsNullOrEmpty(cert)) continue;
                try { Convert.FromBase64String(cert); } catch { continue; }
                var paired = new PairedDevice(
                    id!,
                    obj["deviceName"]?.GetValue<string>() ?? "Device",
                    obj["deviceType"]?.GetValue<string>() ?? "desktop",
                    cert!,
                    DateTimeOffset.TryParse(obj["pairedAt"]?.GetValue<string>(), out var at) ? at : DateTimeOffset.UtcNow);
                loaded[id!] = paired;
            }
            lock (_lock) _paired = loaded;
        }
        catch
        {
            // Ignore corrupt store; pairing can be re-established.
        }
    }

    public bool IsPaired(string deviceId) { lock (_lock) return _paired.ContainsKey(deviceId); }
    public PairedDevice? Get(string deviceId) { lock (_lock) return _paired.GetValueOrDefault(deviceId); }
    public IReadOnlyList<PairedDevice> All() { lock (_lock) return _paired.Values.ToList(); }

    public byte[]? GetPinnedCertificate(string deviceId)
    {
        var paired = Get(deviceId);
        if (paired is null) return null;
        try { return Convert.FromBase64String(paired.PinnedCertificateBase64); } catch { return null; }
    }

    public void MarkPaired(DeviceIdentity identity, byte[] pinnedCertificateDer)
    {
        var paired = new PairedDevice(identity.DeviceId, identity.DeviceName, identity.DeviceType,
            Convert.ToBase64String(pinnedCertificateDer), DateTimeOffset.UtcNow);
        lock (_lock) _paired[identity.DeviceId] = paired;
        Persist();
    }

    public bool Remove(string deviceId)
    {
        bool removed;
        lock (_lock) removed = _paired.Remove(deviceId);
        if (removed) Persist();
        return removed;
    }

    private void Persist()
    {
        List<PairedDevice> values;
        lock (_lock) values = _paired.Values.ToList();
        var array = new JsonArray();
        foreach (var p in values)
        {
            array.Add(new JsonObject
            {
                ["deviceId"] = p.DeviceId,
                ["deviceName"] = p.DeviceName,
                ["deviceType"] = p.DeviceType,
                ["pinnedCertificateBase64"] = p.PinnedCertificateBase64,
                ["pairedAt"] = p.PairedAt.ToString("O")
            });
        }
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(FilePath)!);
            File.WriteAllText(FilePath, array.ToJsonString(new JsonSerializerOptions { WriteIndented = true }));
        }
        catch
        {
            // Best-effort persistence.
        }
    }
}
