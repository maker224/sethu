using System.IO.Compression;
using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace Sethu.Windows.Core.Diagnostics;

public sealed record StartupSafetyDecision(bool SafeMode, int RecordedCrashCount, string? Reason);

/// <summary>
/// Startup crash detector: each launch writes a marker; a launch that never
/// calls MarkStartupHealthy() is counted as a startup crash next time. Two
/// crashes whose attempts started within 30 seconds enter Safe Mode until the
/// user resets optional modules.
/// </summary>
public sealed class StartupSafetyMonitor
{
    private readonly object _sync = new();
    private readonly Func<DateTimeOffset> _now;
    private readonly string _markerPath;
    private readonly string _statePath;

    public string DirectoryPath { get; }
    public TimeSpan CrashWindow { get; }

    private sealed class Marker
    {
        public double StartedAt { get; set; }
        public int? Pid { get; set; }
    }

    private sealed class SafetyState
    {
        public List<double> CrashTimestamps { get; set; } = new();
        public bool SafeMode { get; set; }
        public string? SafeModeReason { get; set; }
    }

    public StartupSafetyMonitor(string directoryPath, TimeSpan? crashWindow = null, Func<DateTimeOffset>? now = null)
    {
        DirectoryPath = directoryPath;
        CrashWindow = crashWindow ?? TimeSpan.FromSeconds(30);
        _now = now ?? (() => DateTimeOffset.UtcNow);
        _markerPath = Path.Combine(directoryPath, "startup-in-progress.json");
        _statePath = Path.Combine(directoryPath, "startup-safety.json");
    }

    public bool IsSafeModeEnabled
    {
        get { lock (_sync) return LoadStateLocked().SafeMode; }
    }

    public string? SafeModeReason
    {
        get { lock (_sync) return LoadStateLocked().SafeModeReason; }
    }

    public StartupSafetyDecision BeginStartup(DateTimeOffset? at = null)
    {
        var date = at ?? _now();
        lock (_sync)
        {
            try { DiagnosticsFilePermissions.EnsurePrivateDirectory(DirectoryPath); } catch { }
            var state = LoadStateLocked();
            var previousCrashCount = 0;
            if (File.Exists(_markerPath))
            {
                try
                {
                    var marker = JsonSerializer.Deserialize<Marker>(File.ReadAllText(_markerPath));
                    if (marker is not null)
                    {
                        state.CrashTimestamps.Add(marker.StartedAt);
                        state.CrashTimestamps.Sort();
                        if (state.CrashTimestamps.Count > 8)
                            state.CrashTimestamps = state.CrashTimestamps.Skip(state.CrashTimestamps.Count - 8).ToList();
                        previousCrashCount = state.CrashTimestamps.Count;
                        if (HasConsecutiveCrashesWithinWindow(state.CrashTimestamps))
                        {
                            state.SafeMode = true;
                            state.SafeModeReason = $"Repeated startup crashes within {(int)CrashWindow.TotalSeconds}s";
                        }
                    }
                }
                catch
                {
                    // Corrupt marker: ignore and overwrite below.
                }
            }
            SaveStateLocked(state);
            var markerData = JsonSerializer.SerializeToUtf8Bytes(new Marker
            {
                StartedAt = date.ToUnixTimeMilliseconds() / 1000.0,
                Pid = Environment.ProcessId
            });
            try { DiagnosticsFilePermissions.AtomicWriteAllBytes(_markerPath, markerData); } catch { }
            return new StartupSafetyDecision(state.SafeMode, previousCrashCount, state.SafeMode ? state.SafeModeReason : null);
        }
    }

    public void MarkStartupHealthy()
    {
        lock (_sync)
        {
            var state = LoadStateLocked();
            state.CrashTimestamps.Clear();
            SaveStateLocked(state);
            try { if (File.Exists(_markerPath)) File.Delete(_markerPath); } catch { }
        }
    }

    public void ResetOptionalModules()
    {
        lock (_sync)
        {
            SaveStateLocked(new SafetyState());
            try { if (File.Exists(_markerPath)) File.Delete(_markerPath); } catch { }
        }
    }

    private bool HasConsecutiveCrashesWithinWindow(List<double> timestamps)
    {
        if (timestamps.Count < 2) return false;
        var sorted = timestamps.OrderBy(x => x).ToList();
        for (var i = 1; i < sorted.Count; i++)
        {
            var delta = sorted[i] - sorted[i - 1];
            if (delta >= 0 && delta <= CrashWindow.TotalSeconds) return true;
        }
        return false;
    }

    private SafetyState LoadStateLocked()
    {
        try
        {
            if (File.Exists(_statePath))
            {
                var state = JsonSerializer.Deserialize<SafetyState>(File.ReadAllText(_statePath));
                if (state is not null) return state;
            }
        }
        catch { /* corrupt state -> clean defaults */ }
        return new SafetyState();
    }

    private void SaveStateLocked(SafetyState state)
    {
        try
        {
            DiagnosticsFilePermissions.EnsurePrivateDirectory(DirectoryPath);
            DiagnosticsFilePermissions.AtomicWriteAllBytes(_statePath, JsonSerializer.SerializeToUtf8Bytes(state));
        }
        catch { /* best effort */ }
    }
}

/// <summary>Optional Phase 1–3 modules paused in Safe Mode.</summary>
public static class SafeModePolicy
{
    public static readonly IReadOnlySet<string> PausedPluginIDs = new HashSet<string>(StringComparer.Ordinal)
    {
        "browser-handoff",
        "dev-tunnel",
        "document-scanner",
        "auth-approval",
        "private-vault",
        "phase3-continuity"
    };

    public static bool ShouldRegister(string pluginID, bool safeMode)
        => !safeMode || !PausedPluginIDs.Contains(pluginID);

    public static bool IsPaused(string pluginID, bool safeMode)
        => safeMode && PausedPluginIDs.Contains(pluginID);
}

public sealed class DiagnosticsProtocolHealth
{
    public string GeneratedAt { get; set; } = "";
    public string MdnsDiscovery { get; set; } = "unknown";
    public string TlsPinning { get; set; } = "no_active_link";
    public string ActiveTransport { get; set; } = "None";
    public int ConnectedPeers { get; set; }
    public List<string> NegotiatedCapabilities { get; set; } = new();
    public int? BoundPort { get; set; }
    public bool Listening { get; set; }
}

public sealed class DiagnosticsSystemSummary
{
    public int SchemaVersion { get; set; } = 1;
    public string GeneratedAt { get; set; } = "";
    public string AppVersion { get; set; } = "";
    public string Build { get; set; } = "";
    public string Platform { get; set; } = "Windows";
    public string OsVersion { get; set; } = "";
    public string Architecture { get; set; } = "";
    public bool SafeMode { get; set; }
    public string Redaction { get; set; } = "strict";
    public List<string> Capabilities { get; set; } = new();
    public Dictionary<string, string> Permissions { get; set; } = new();
    public List<string> LastErrorCodes { get; set; } = new();
    public DiagnosticsProtocolHealth ProtocolHealth { get; set; } = new();
}

public static class DiagnosticsTransportClassifier
{
    public static string Classify(string? relayEndpoint, IEnumerable<string>? peerAddresses)
    {
        var addresses = (peerAddresses ?? Array.Empty<string>()).Where(a => !string.IsNullOrWhiteSpace(a)).ToList();
        if (addresses.Count == 0) return "None";
        if (!string.IsNullOrWhiteSpace(relayEndpoint)) return "Relay";
        if (addresses.Any(IsTailscaleAddress)) return "Tailscale";
        return "LAN";
    }

    public static bool IsTailscaleAddress(string raw)
    {
        var host = (raw ?? "").Trim();
        var scheme = host.IndexOf("://", StringComparison.Ordinal);
        if (scheme >= 0) host = host[(scheme + 3)..];
        var slash = host.IndexOf('/');
        if (slash >= 0) host = host[..slash];
        var colon = host.IndexOf(':');
        if (colon >= 0) host = host[..colon];
        var parts = host.Split('.');
        if (parts.Length != 4 || parts[0] != "100") return false;
        return int.TryParse(parts[1], out var second) && second is >= 64 and <= 127;
    }
}

public static class DiagnosticsFormat
{
    public static string Iso8601(DateTimeOffset? date = null)
        => (date ?? DateTimeOffset.UtcNow).UtcDateTime.ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'");

    public static string FileTimestamp(DateTimeOffset date)
        => date.UtcDateTime.ToString("yyyyMMdd-HHmmss");
}

public sealed class DiagnosticsRuntime
{
    public const int MaxErrorCodes = 8;
    private static readonly Lazy<DiagnosticsRuntime> SharedLazy = new(() => new DiagnosticsRuntime());
    public static DiagnosticsRuntime Shared => SharedLazy.Value;

    private readonly object _errorLock = new();
    private readonly List<string> _errorCodes = new();
    private readonly object _handlerLock = new();
    private bool _crashHandlerInstalled;

    public string RootPath { get; }
    public string LogsPath { get; }
    public string ExportsPath { get; }
    public DiagnosticsRedactor Redactor { get; }
    public DiagnosticsLog Log { get; }
    public StartupSafetyMonitor SafetyMonitor { get; }

    public DiagnosticsRuntime(string? rootPath = null)
    {
        RootPath = rootPath ?? Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Sethu-Windows", "Diagnostics");
        LogsPath = Path.Combine(RootPath, "logs");
        ExportsPath = Path.Combine(RootPath, "exports");
        Redactor = new DiagnosticsRedactor();
        Log = new DiagnosticsLog(LogsPath, Redactor);
        SafetyMonitor = new StartupSafetyMonitor(RootPath);
    }

    public void Debug(string category, string eventName, string message = "", IReadOnlyDictionary<string, string>? fields = null)
        => Log.Debug(category, eventName, message, fields);

    public void Info(string category, string eventName, string message = "", IReadOnlyDictionary<string, string>? fields = null)
        => Log.Info(category, eventName, message, fields);

    public void Warn(string category, string eventName, string message = "", IReadOnlyDictionary<string, string>? fields = null)
        => Log.Warn(category, eventName, message, fields);

    public void Error(string category, string eventName, string message = "", IReadOnlyDictionary<string, string>? fields = null)
    {
        Log.Error(category, eventName, message, fields);
        RecordErrorCode(eventName);
    }

    public void RecordErrorCode(string code)
    {
        var safe = new string(code.Select(ch => char.IsLetterOrDigit(ch) || ch is '.' or '_' or '-' ? ch : '_').ToArray()).Trim('_');
        if (safe.Length == 0) return;
        lock (_errorLock)
        {
            _errorCodes.Remove(safe);
            _errorCodes.Insert(0, safe);
            if (_errorCodes.Count > MaxErrorCodes) _errorCodes.RemoveRange(MaxErrorCodes, _errorCodes.Count - MaxErrorCodes);
        }
    }

    public IReadOnlyList<string> RecentErrorCodes()
    {
        lock (_errorLock) return _errorCodes.ToList();
    }

    public void InstallCrashHandler()
    {
        lock (_handlerLock)
        {
            if (_crashHandlerInstalled) return;
            _crashHandlerInstalled = true;
        }
        AppDomain.CurrentDomain.UnhandledException += (_, args) =>
        {
            if (args.ExceptionObject is Exception exception) RecordUncaughtException(exception);
        };
        TaskScheduler.UnobservedTaskException += (_, args) =>
        {
            if (args.Exception is { } exception) RecordUncaughtException(exception);
        };
    }

    public void RecordUncaughtException(Exception exception)
    {
        var reason = Redactor.Redact(exception.Message);
        Error("crash", "crash.uncaught", reason, new Dictionary<string, string>
        {
            ["exception"] = exception.GetType().Name
        });
        try
        {
            DiagnosticsFilePermissions.EnsurePrivateDirectory(RootPath);
            var payload = new Dictionary<string, string>
            {
                ["timestamp"] = DiagnosticsFormat.Iso8601(),
                ["exception"] = exception.GetType().Name,
                ["reason"] = reason
            };
            DiagnosticsFilePermissions.AtomicWriteAllBytes(
                Path.Combine(RootPath, "last-crash.json"),
                JsonSerializer.SerializeToUtf8Bytes(payload));
        }
        catch { /* best effort */ }
    }

    public string BuildBundle(DiagnosticsSystemSummary summary, string? exportDirectory = null, DateTimeOffset? now = null)
    {
        Info("diagnostics", "diagnostics.export", "Diagnostics bundle export requested");
        return DiagnosticsBundleBuilder.Build(Log.ReadLogFiles(), RootPath, summary, exportDirectory ?? ExportsPath, now);
    }
}

public static class DiagnosticsBundleBuilder
{
    public const string Readme = """
        Sethu Diagnostics Bundle
        ========================
        This archive was generated locally by Sethu on your device. No telemetry,
        analytics or network upload occurred.

        Contents:
          logs/sethu-diagnostics.log     Current redacted rotating log (JSON lines)
          logs/sethu-diagnostics.1.log   Previous rotated log (if present)
          system-summary.json            App/OS version, capabilities, permission states, error codes
          protocol-health.json           mDNS discovery, TLS pinning and active transport snapshot
          last-crash.json                Redacted uncaught-exception marker (if present)
          README.txt                     This file

        Privacy:
          Passwords, OTP/pairing codes, clipboard text, SMS and notification bodies,
          Private Vault file names/paths, relay tokens/endpoints and raw IP addresses
          are redacted before logs are written to disk and before this archive is built.

        Sharing:
          Nothing is sent automatically. Attach this ZIP to a GitHub issue only if
          you choose to share it: https://github.com/maker224/sethu/issues/new/choose
        """;

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        WriteIndented = true,
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
        DefaultIgnoreCondition = JsonIgnoreCondition.Never
    };

    public static string Build(
        IReadOnlyList<DiagnosticsLogFile> logs,
        string rootPath,
        DiagnosticsSystemSummary summary,
        string exportDirectory,
        DateTimeOffset? now = null)
    {
        var created = now ?? DateTimeOffset.UtcNow;
        DiagnosticsFilePermissions.EnsurePrivateDirectory(exportDirectory);
        var staging = Path.Combine(Path.GetTempPath(), "sethu-diagnostics-staging-" + Guid.NewGuid().ToString("N"));
        try
        {
            DiagnosticsFilePermissions.EnsurePrivateDirectory(staging);
            var logsDirectory = Path.Combine(staging, "logs");
            DiagnosticsFilePermissions.EnsurePrivateDirectory(logsDirectory);
            var wroteLog = false;
            foreach (var file in logs)
            {
                var safeName = Path.GetFileName(file.Name.Replace('/', '_'));
                var destination = Path.Combine(logsDirectory, safeName);
                DiagnosticsFilePermissions.AtomicWriteAllBytes(destination, file.Data);
                wroteLog = true;
            }
            if (!wroteLog)
            {
                DiagnosticsFilePermissions.AtomicWriteAllBytes(Path.Combine(logsDirectory, "sethu-diagnostics.log"), Array.Empty<byte>());
            }

            var generated = DiagnosticsFormat.Iso8601(created);
            summary.GeneratedAt = generated;
            summary.ProtocolHealth.GeneratedAt = generated;

            DiagnosticsFilePermissions.AtomicWriteAllBytes(
                Path.Combine(staging, "system-summary.json"),
                JsonSerializer.SerializeToUtf8Bytes(summary, JsonOptions));
            DiagnosticsFilePermissions.AtomicWriteAllBytes(
                Path.Combine(staging, "protocol-health.json"),
                JsonSerializer.SerializeToUtf8Bytes(summary.ProtocolHealth, JsonOptions));
            DiagnosticsFilePermissions.AtomicWriteAllBytes(
                Path.Combine(staging, "README.txt"),
                Encoding.UTF8.GetBytes(Readme + "\n"));

            var lastCrash = Path.Combine(rootPath, "last-crash.json");
            if (File.Exists(lastCrash))
            {
                DiagnosticsFilePermissions.AtomicWriteAllBytes(
                    Path.Combine(staging, "last-crash.json"),
                    File.ReadAllBytes(lastCrash));
            }

            var zipPath = Path.Combine(exportDirectory, $"sethu-diagnostics-{DiagnosticsFormat.FileTimestamp(created)}.zip");
            if (File.Exists(zipPath)) File.Delete(zipPath);
            ZipFile.CreateFromDirectory(staging, zipPath, CompressionLevel.Optimal, includeBaseDirectory: false);
            DiagnosticsFilePermissions.RestrictFile(zipPath);
            return zipPath;
        }
        finally
        {
            try { if (Directory.Exists(staging)) Directory.Delete(staging, recursive: true); } catch { }
        }
    }
}
