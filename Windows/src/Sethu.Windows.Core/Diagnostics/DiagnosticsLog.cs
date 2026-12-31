using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;

namespace Sethu.Windows.Core.Diagnostics;

public enum DiagnosticsLevel
{
    Debug,
    Info,
    Warn,
    Error
}

public sealed class DiagnosticsLogFile
{
    public string Name { get; init; } = "";
    public byte[] Data { get; init; } = Array.Empty<byte>();
}

public static class DiagnosticsFilePermissions
{
    /// <summary>0700 directory on Unix; normal %APPDATA% user ACL on Windows.</summary>
    public static void EnsurePrivateDirectory(string path)
    {
        Directory.CreateDirectory(path);
        if (!OperatingSystem.IsWindows())
        {
            try { File.SetUnixFileMode(path, UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute); }
            catch { /* best effort */ }
        }
    }

    /// <summary>0600 file on Unix; per-user profile ACL inherited on Windows.</summary>
    public static void RestrictFile(string path)
    {
        if (!OperatingSystem.IsWindows())
        {
            try { File.SetUnixFileMode(path, UnixFileMode.UserRead | UnixFileMode.UserWrite); }
            catch { /* best effort */ }
        }
    }

    public static void AtomicWriteAllBytes(string path, byte[] data)
    {
        EnsurePrivateDirectory(Path.GetDirectoryName(path) ?? ".");
        var temp = $"{path}.{Environment.ProcessId}.{Guid.NewGuid():N}.tmp";
        File.WriteAllBytes(temp, data);
        RestrictFile(temp);
        File.Move(temp, path, overwrite: true);
        RestrictFile(path);
    }
}

/// <summary>
/// JSON-lines rotating log buffer: at most two files (2.5 MB each => 5 MB
/// total by default) inside a private diagnostics directory. Redaction runs
/// before serialization, so sensitive data never reaches disk.
/// </summary>
public sealed class DiagnosticsLog
{
    public const int DefaultMaxFileBytes = 2_500_000;

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping
    };

    private readonly object _sync = new();
    private readonly Func<DateTimeOffset> _now;

    public string DirectoryPath { get; }
    public string ActiveFilePath { get; }
    public string RotatedFilePath { get; }
    public DiagnosticsRedactor Redactor { get; }
    public int MaxFileBytes { get; }

    public DiagnosticsLog(string directoryPath, DiagnosticsRedactor? redactor = null, int maxFileBytes = DefaultMaxFileBytes, Func<DateTimeOffset>? now = null)
    {
        DirectoryPath = directoryPath;
        ActiveFilePath = Path.Combine(directoryPath, "sethu-diagnostics.log");
        RotatedFilePath = Path.Combine(directoryPath, "sethu-diagnostics.1.log");
        Redactor = redactor ?? new DiagnosticsRedactor();
        MaxFileBytes = Math.Max(256, maxFileBytes);
        _now = now ?? (() => DateTimeOffset.UtcNow);
    }

    public void Debug(string category, string eventName, string message = "", IReadOnlyDictionary<string, string>? fields = null)
        => Log(DiagnosticsLevel.Debug, category, eventName, message, fields);

    public void Info(string category, string eventName, string message = "", IReadOnlyDictionary<string, string>? fields = null)
        => Log(DiagnosticsLevel.Info, category, eventName, message, fields);

    public void Warn(string category, string eventName, string message = "", IReadOnlyDictionary<string, string>? fields = null)
        => Log(DiagnosticsLevel.Warn, category, eventName, message, fields);

    public void Error(string category, string eventName, string message = "", IReadOnlyDictionary<string, string>? fields = null)
        => Log(DiagnosticsLevel.Error, category, eventName, message, fields);

    public void Log(DiagnosticsLevel level, string category, string eventName, string message = "", IReadOnlyDictionary<string, string>? fields = null)
    {
        lock (_sync)
        {
            try
            {
                AppendLocked(level, category, eventName, message, fields);
            }
            catch
            {
                // Diagnostics logging must never break the app.
                try { Console.Error.WriteLine("Sethu diagnostics log write failed"); } catch { }
            }
        }
    }

    public IReadOnlyList<DiagnosticsLogFile> ReadLogFiles()
    {
        lock (_sync)
        {
            var files = new List<DiagnosticsLogFile>();
            if (File.Exists(ActiveFilePath))
                files.Add(new DiagnosticsLogFile { Name = Path.GetFileName(ActiveFilePath), Data = File.ReadAllBytes(ActiveFilePath) });
            if (File.Exists(RotatedFilePath))
                files.Add(new DiagnosticsLogFile { Name = Path.GetFileName(RotatedFilePath), Data = File.ReadAllBytes(RotatedFilePath) });
            return files;
        }
    }

    private void AppendLocked(DiagnosticsLevel level, string category, string eventName, string message, IReadOnlyDictionary<string, string>? fields)
    {
        var timestamp = _now().UtcDateTime.ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'");
        var safeCategory = SanitizeToken(category, "app", 48);
        var safeEvent = SanitizeToken(eventName, "event", 96);
        var safeMessage = Truncate(Redactor.Redact(message), 2000);
        var safeFields = new Dictionary<string, string>(StringComparer.Ordinal);
        foreach (var pair in Redactor.RedactFields(fields))
            safeFields[pair.Key] = Truncate(pair.Value, 2000);

        var record = new Dictionary<string, object?>
        {
            ["ts"] = timestamp,
            ["level"] = level.ToString().ToLowerInvariant(),
            ["category"] = safeCategory,
            ["event"] = safeEvent,
            ["message"] = safeMessage,
            ["fields"] = safeFields
        };
        var line = Encoding.UTF8.GetBytes(JsonSerializer.Serialize(record, JsonOptions) + "\n");
        var limit = MaxFileBytes;
        if (line.Length > limit)
        {
            var fallback = new Dictionary<string, object?>
            {
                ["ts"] = timestamp,
                ["level"] = level.ToString().ToLowerInvariant(),
                ["category"] = safeCategory,
                ["event"] = safeEvent,
                ["message"] = "entry omitted (exceeded buffer limit)",
                ["fields"] = new Dictionary<string, string>()
            };
            line = Encoding.UTF8.GetBytes(JsonSerializer.Serialize(fallback, JsonOptions) + "\n");
        }

        DiagnosticsFilePermissions.EnsurePrivateDirectory(DirectoryPath);
        if (File.Exists(ActiveFilePath))
        {
            var currentSize = new FileInfo(ActiveFilePath).Length;
            if (currentSize > 0 && currentSize + line.Length > limit)
            {
                if (File.Exists(RotatedFilePath)) File.Delete(RotatedFilePath);
                File.Move(ActiveFilePath, RotatedFilePath);
                DiagnosticsFilePermissions.RestrictFile(RotatedFilePath);
            }
        }
        var isNew = !File.Exists(ActiveFilePath);
        using (var stream = new FileStream(ActiveFilePath, FileMode.OpenOrCreate, FileAccess.Write, FileShare.Read))
        {
            stream.Seek(0, SeekOrigin.End);
            stream.Write(line, 0, line.Length);
            stream.Flush();
        }
        if (isNew) DiagnosticsFilePermissions.RestrictFile(ActiveFilePath);
        else DiagnosticsFilePermissions.RestrictFile(ActiveFilePath);
    }

    private static string SanitizeToken(string? value, string fallback, int limit)
    {
        var builder = new StringBuilder();
        foreach (var ch in value ?? "")
        {
            if (char.IsLetterOrDigit(ch) || ch is '.' or '_' or '-' or ':') builder.Append(ch);
            else builder.Append('_');
        }
        var cleaned = builder.ToString().Trim('_');
        return Truncate(cleaned.Length == 0 ? fallback : cleaned, limit);
    }

    private static string Truncate(string value, int limit)
        => value.Length > limit ? value[..limit] + "…" : value;
}
