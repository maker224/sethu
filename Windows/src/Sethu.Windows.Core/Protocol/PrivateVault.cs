using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Sethu.Windows.Core.Protocol;

public enum PrivateVaultErrorKind
{
    InvalidKey, InvalidEntryName, InvalidEntryId, InvalidEntryData,
    EntryNotFound, CorruptVault, ChecksumMismatch, StorageUnavailable
}

public sealed class PrivateVaultException : Exception
{
    public PrivateVaultErrorKind Kind { get; }
    public PrivateVaultException(PrivateVaultErrorKind kind, string? message = null) : base(message ?? kind.ToString()) => Kind = kind;
}

public static class PrivateVaultCrypto
{
    public const int KeyByteCount = 32;
    public const int NonceByteCount = 12;
    public const int TagByteCount = 16;

    public static byte[] GenerateKey() => RandomNumberGenerator.GetBytes(KeyByteCount);

    public static byte[] Encrypt(byte[] plaintext, byte[] key)
    {
        if (key is null || key.Length != KeyByteCount) throw new PrivateVaultException(PrivateVaultErrorKind.InvalidKey);
        var nonce = RandomNumberGenerator.GetBytes(NonceByteCount);
        var ciphertext = new byte[plaintext.Length];
        var tag = new byte[TagByteCount];
        using var aes = new AesGcm(key, TagByteCount);
        aes.Encrypt(nonce, plaintext, ciphertext, tag);
        var combined = new byte[NonceByteCount + ciphertext.Length + TagByteCount];
        Buffer.BlockCopy(nonce, 0, combined, 0, NonceByteCount);
        Buffer.BlockCopy(ciphertext, 0, combined, NonceByteCount, ciphertext.Length);
        Buffer.BlockCopy(tag, 0, combined, NonceByteCount + ciphertext.Length, TagByteCount);
        return combined;
    }

    public static byte[] Decrypt(byte[] combined, byte[] key)
    {
        if (key is null || key.Length != KeyByteCount) throw new PrivateVaultException(PrivateVaultErrorKind.InvalidKey);
        if (combined is null || combined.Length < NonceByteCount + TagByteCount) throw new PrivateVaultException(PrivateVaultErrorKind.CorruptVault);
        var nonce = combined.AsSpan(0, NonceByteCount);
        var ciphertextLength = combined.Length - NonceByteCount - TagByteCount;
        var ciphertext = combined.AsSpan(NonceByteCount, ciphertextLength);
        var tag = combined.AsSpan(combined.Length - TagByteCount, TagByteCount);
        var plaintext = new byte[ciphertextLength];
        try
        {
            using var aes = new AesGcm(key, TagByteCount);
            aes.Decrypt(nonce, ciphertext, tag, plaintext);
            return plaintext;
        }
        catch (CryptographicException) { throw new PrivateVaultException(PrivateVaultErrorKind.CorruptVault); }
    }

    public static string Sha256Hex(byte[] data) => Convert.ToHexString(SHA256.HashData(data)).ToLowerInvariant();
}

public sealed record PrivateVaultEntry(string Id, string Name, int Size, string Sha256, long AddedAtMs);

public enum PrivateVaultLockOutcome { Unlocked, Locked, Expired }

/// <summary>Auto-lock policy: Private Vault locks after 2 minutes without activity.</summary>
public static class PrivateVaultAutoLock
{
    public static readonly TimeSpan IdleTimeout = TimeSpan.FromMinutes(2);

    public static bool IsExpired(DateTimeOffset lastActivity, DateTimeOffset now, TimeSpan? timeout = null)
    {
        var limit = timeout ?? IdleTimeout;
        if (limit <= TimeSpan.Zero) limit = TimeSpan.FromMilliseconds(1);
        return lastActivity == default || now - lastActivity >= limit;
    }

    public static bool IsExpired(long lastActivityTimestamp, long nowTimestamp, TimeSpan? timeout = null)
    {
        if (lastActivityTimestamp <= 0) return true;
        var limit = (timeout ?? IdleTimeout).TotalSeconds;
        if (limit <= 0) limit = 0.001;
        var elapsed = (nowTimestamp - lastActivityTimestamp) / (double)System.Diagnostics.Stopwatch.Frequency;
        return elapsed >= limit;
    }
}

public static class PrivateVaultSupport
{
    public const int MaxEntryBytes = 128 * 1024 * 1024;

    public static string? SanitizeEntryName(string? raw)
    {
        if (raw is null) return null;
        var name = raw.Trim();
        if (name.Length == 0 || name.Length > 180) return null;
        if (name.StartsWith('.') || name.Contains("..", StringComparison.Ordinal) ||
            name.Contains('/') || name.Contains('\\') || name.Contains(':')) return null;
        foreach (var ch in name)
            if (ch < 0x20 || ch == 0x7F) return null;
        return name;
    }

    public static bool IsValidChecksum(string? value) =>
        value is { Length: 64 } && value.All(c => c is >= '0' and <= '9' or >= 'a' and <= 'f');

    public static IReadOnlyList<PrivateVaultEntry>? ValidatedSyncEntries(IEnumerable<PrivateVaultEntry>? entries)
    {
        if (entries is null) return null;
        var list = entries.ToList();
        foreach (var entry in list)
        {
            if (!Guid.TryParse(entry.Id, out _)) return null;
            if (SanitizeEntryName(entry.Name) is null) return null;
            if (entry.Size < 0 || entry.Size > MaxEntryBytes) return null;
            if (!IsValidChecksum(entry.Sha256)) return null;
        }
        return list;
    }
}

/// <summary>
/// Master key protection. On Windows the locally generated key is wrapped with
/// DPAPI (CurrentUser). On non-Windows preview hosts a 0600 key file is used.
/// </summary>
public static class PrivateVaultKeyStore
{
    private static readonly byte[] Entropy = Encoding.UTF8.GetBytes("sethu.private-vault.v1");

    public static byte[] LoadOrCreate(string keyPath)
    {
        var dir = Path.GetDirectoryName(keyPath);
        if (!string.IsNullOrEmpty(dir))
        {
            Directory.CreateDirectory(dir);
            TryRestrictDirectory(dir);
        }
        if (File.Exists(keyPath))
        {
            try
            {
                var stored = File.ReadAllBytes(keyPath);
                byte[] key;
                if (OperatingSystem.IsWindows())
                {
                    key = ProtectedData.Unprotect(stored, Entropy, DataProtectionScope.CurrentUser);
                }
                else
                {
                    key = stored;
                }
                if (key.Length == PrivateVaultCrypto.KeyByteCount) return key;
            }
            catch { }
            throw new PrivateVaultException(PrivateVaultErrorKind.StorageUnavailable);
        }
        var generated = PrivateVaultCrypto.GenerateKey();
        var payload = OperatingSystem.IsWindows()
            ? ProtectedData.Protect(generated, Entropy, DataProtectionScope.CurrentUser)
            : generated;
        File.WriteAllBytes(keyPath, payload);
        TryRestrictFile(keyPath);
        return generated;
    }

    internal static void TryRestrictDirectory(string path)
    {
        if (OperatingSystem.IsWindows()) return;
        try { File.SetUnixFileMode(path, UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute); } catch { }
    }

    internal static void TryRestrictFile(string path)
    {
        if (OperatingSystem.IsWindows())
        {
            try
            {
                var info = new FileInfo(path);
                if (!info.Exists) return;
                var security = info.GetAccessControl();
                security.SetAccessRuleProtection(true, false);
                var user = System.Security.Principal.WindowsIdentity.GetCurrent().User;
                if (user is not null)
                {
                    security.AddAccessRule(new System.Security.AccessControl.FileSystemAccessRule(
                        user, System.Security.AccessControl.FileSystemRights.FullControl,
                        System.Security.AccessControl.AccessControlType.Allow));
                }
                info.SetAccessControl(security);
            }
            catch { }
            return;
        }
        try { File.SetUnixFileMode(path, UnixFileMode.UserRead | UnixFileMode.UserWrite); } catch { }
    }
}

/// <summary>Encrypted-at-rest Private Vault storage with AES-256-GCM and encrypted index.</summary>
public sealed class PrivateVaultStore
{
    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase
    };

    public string DirectoryPath { get; }
    private readonly byte[] _key;
    public IReadOnlyList<PrivateVaultEntry> Entries { get; private set; } = Array.Empty<PrivateVaultEntry>();
    private string IndexPath => Path.Combine(DirectoryPath, "index.sethuvault");

    public PrivateVaultStore(string directoryPath, byte[] key)
    {
        if (key is null || key.Length != PrivateVaultCrypto.KeyByteCount)
            throw new PrivateVaultException(PrivateVaultErrorKind.InvalidKey);
        DirectoryPath = directoryPath;
        _key = key.ToArray();
        System.IO.Directory.CreateDirectory(DirectoryPath);
        PrivateVaultKeyStore.TryRestrictDirectory(DirectoryPath);
        Entries = LoadIndex();
    }

    private string BlobPath(string id)
    {
        if (!Guid.TryParse(id, out var parsed)) throw new PrivateVaultException(PrivateVaultErrorKind.InvalidEntryId);
        return Path.Combine(DirectoryPath, parsed.ToString("D") + ".sethuvault");
    }

    public PrivateVaultEntry? Entry(string id) => Entries.FirstOrDefault(e => e.Id == id);

    public PrivateVaultEntry AddEntry(string name, byte[] data, DateTimeOffset? now = null)
    {
        var safeName = PrivateVaultSupport.SanitizeEntryName(name) ?? throw new PrivateVaultException(PrivateVaultErrorKind.InvalidEntryName);
        if (data is null || data.Length > PrivateVaultSupport.MaxEntryBytes) throw new PrivateVaultException(PrivateVaultErrorKind.InvalidEntryData);
        var id = Guid.NewGuid().ToString("D");
        var ciphertext = PrivateVaultCrypto.Encrypt(data, _key);
        var destination = BlobPath(id);
        File.WriteAllBytes(destination, ciphertext);
        PrivateVaultKeyStore.TryRestrictFile(destination);
        var entry = new PrivateVaultEntry(
            id, safeName, data.Length, PrivateVaultCrypto.Sha256Hex(data),
            (now ?? DateTimeOffset.UtcNow).ToUnixTimeMilliseconds());
        var updated = Entries.Append(entry).ToList();
        try
        {
            SaveIndex(updated);
            Entries = updated;
        }
        catch
        {
            try { File.Delete(destination); } catch { }
            throw;
        }
        return entry;
    }

    public PrivateVaultEntry AddFile(string sourcePath, DateTimeOffset? now = null)
    {
        var info = new FileInfo(sourcePath);
        if (!info.Exists) throw new PrivateVaultException(PrivateVaultErrorKind.InvalidEntryData);
        if ((info.Attributes & FileAttributes.ReparsePoint) != 0) throw new PrivateVaultException(PrivateVaultErrorKind.InvalidEntryData);
        if (info.Length > PrivateVaultSupport.MaxEntryBytes) throw new PrivateVaultException(PrivateVaultErrorKind.InvalidEntryData);
        return AddEntry(info.Name, File.ReadAllBytes(sourcePath), now);
    }

    public byte[] DecryptEntry(string id)
    {
        var entry = Entry(id) ?? throw new PrivateVaultException(PrivateVaultErrorKind.EntryNotFound);
        var combined = File.ReadAllBytes(BlobPath(id));
        var plaintext = PrivateVaultCrypto.Decrypt(combined, _key);
        if (!string.Equals(PrivateVaultCrypto.Sha256Hex(plaintext), entry.Sha256, StringComparison.Ordinal))
            throw new PrivateVaultException(PrivateVaultErrorKind.ChecksumMismatch);
        return plaintext;
    }

    public void ExportEntry(string id, string destinationPath)
    {
        var plaintext = DecryptEntry(id);
        var directory = Path.GetDirectoryName(destinationPath);
        if (!string.IsNullOrEmpty(directory)) Directory.CreateDirectory(directory);
        File.WriteAllBytes(destinationPath, plaintext);
        PrivateVaultKeyStore.TryRestrictFile(destinationPath);
    }

    public void RemoveEntry(string id)
    {
        if (Entry(id) is null) throw new PrivateVaultException(PrivateVaultErrorKind.EntryNotFound);
        var path = BlobPath(id);
        var updated = Entries.Where(e => e.Id != id).ToList();
        SaveIndex(updated);
        Entries = updated;
        try { if (File.Exists(path)) File.Delete(path); } catch { }
    }

    public IReadOnlyList<PrivateVaultEntry>? ValidatedSyncManifest() => PrivateVaultSupport.ValidatedSyncEntries(Entries);

    private void SaveIndex(IReadOnlyList<PrivateVaultEntry> entries)
    {
        var plaintext = JsonSerializer.SerializeToUtf8Bytes(entries, JsonOptions);
        var ciphertext = PrivateVaultCrypto.Encrypt(plaintext, _key);
        var temp = IndexPath + ".tmp";
        File.WriteAllBytes(temp, ciphertext);
        PrivateVaultKeyStore.TryRestrictFile(temp);
        File.Move(temp, IndexPath, true);
        PrivateVaultKeyStore.TryRestrictFile(IndexPath);
    }

    private IReadOnlyList<PrivateVaultEntry> LoadIndex()
    {
        if (!File.Exists(IndexPath)) return Array.Empty<PrivateVaultEntry>();
        try
        {
            var combined = File.ReadAllBytes(IndexPath);
            var plaintext = PrivateVaultCrypto.Decrypt(combined, _key);
            var decoded = JsonSerializer.Deserialize<List<PrivateVaultEntry>>(plaintext, JsonOptions) ?? new();
            return PrivateVaultSupport.ValidatedSyncEntries(decoded) ?? throw new PrivateVaultException(PrivateVaultErrorKind.CorruptVault);
        }
        catch (PrivateVaultException) { throw; }
        catch { throw new PrivateVaultException(PrivateVaultErrorKind.CorruptVault); }
    }
}

/// <summary>Validated `sethu.vault.private.sync` manifest.</summary>
public sealed record PrivateVaultSyncManifest(IReadOnlyList<PrivateVaultEntry> Entries, string ManifestChecksum)
{
    public static PrivateVaultSyncManifest? TryCreate(IEnumerable<PrivateVaultEntry>? entries)
    {
        var validated = PrivateVaultSupport.ValidatedSyncEntries(entries);
        if (validated is null) return null;
        return new PrivateVaultSyncManifest(validated, Checksum(validated));
    }

    public static PrivateVaultSyncManifest? TryParse(JsonObject? body)
    {
        if (body?["entries"] is not JsonArray array) return null;
        var expected = body["manifestChecksum"]?.GetValue<string>();
        if (string.IsNullOrEmpty(expected)) return null;
        var decoded = new List<PrivateVaultEntry>();
        foreach (var node in array)
        {
            if (node is not JsonObject obj) return null;
            try
            {
                var entry = new PrivateVaultEntry(
                    obj["id"]?.GetValue<string>() ?? "",
                    obj["name"]?.GetValue<string>() ?? "",
                    obj["size"]?.GetValue<int>() ?? -1,
                    obj["sha256"]?.GetValue<string>() ?? "",
                    obj["addedAtMs"]?.GetValue<long>() ?? 0);
                decoded.Add(entry);
            }
            catch { return null; }
        }
        var validated = PrivateVaultSupport.ValidatedSyncEntries(decoded);
        if (validated is null || Checksum(validated) != expected) return null;
        return new PrivateVaultSyncManifest(validated, expected);
    }

    public JsonObject ToJsonObject()
    {
        var array = new JsonArray();
        foreach (var entry in Entries)
        {
            array.Add(new JsonObject
            {
                ["id"] = entry.Id,
                ["name"] = entry.Name,
                ["size"] = entry.Size,
                ["sha256"] = entry.Sha256,
                ["addedAtMs"] = entry.AddedAtMs
            });
        }
        return new JsonObject { ["entries"] = array, ["manifestChecksum"] = ManifestChecksum };
    }

    private static string Checksum(IEnumerable<PrivateVaultEntry> entries)
    {
        var canonical = string.Join("\n", entries
            .OrderBy(e => e.Id, StringComparer.Ordinal)
            .Select(e => $"{e.Id}|{e.Name}|{e.Size}|{e.Sha256}"));
        return PrivateVaultCrypto.Sha256Hex(Encoding.UTF8.GetBytes(canonical));
    }
}
