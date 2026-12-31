using System.IO.Compression;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using Sethu.Windows.Core.Diagnostics;
using Xunit;

namespace Sethu.Windows.Core.Tests;

public sealed class DiagnosticsTests : IDisposable
{
    private readonly List<string> _temporaryDirectories = new();

    public void Dispose()
    {
        foreach (var directory in _temporaryDirectories)
        {
            try { Directory.Delete(directory, recursive: true); } catch { }
        }
    }

    private string MakeTemporaryDirectory(string label)
    {
        var path = Path.Combine(Path.GetTempPath(), $"sethu-{label}-{Guid.NewGuid():N}");
        Directory.CreateDirectory(path);
        _temporaryDirectories.Add(path);
        return path;
    }

    private static DiagnosticsSystemSummary MakeSummary() => new()
    {
        AppVersion = "1.0.0",
        Build = "40",
        Platform = "Windows",
        OsVersion = "Windows 11",
        Architecture = "x64",
        SafeMode = false,
        Capabilities = new List<string> { "sethu.ping", "sethu.notification" },
        Permissions = new Dictionary<string, string> { ["firewallPrivate"] = "granted", ["notifications"] = "allowed" },
        LastErrorCodes = new List<string> { "transport.error" },
        ProtocolHealth = new DiagnosticsProtocolHealth
        {
            MdnsDiscovery = "active",
            TlsPinning = "pinned",
            ActiveTransport = "LAN",
            ConnectedPeers = 1,
            NegotiatedCapabilities = new List<string> { "sethu.ping", "sethu.notification" },
            BoundPort = 1716,
            Listening = true
        }
    };

    [Fact]
    public void RedactionFilterStripsSensitiveFieldsAndValues()
    {
        var redactor = new DiagnosticsRedactor();
        var fields = new Dictionary<string, string>
        {
            ["otp"] = "482 913",
            ["verificationCode"] = "482913",
            ["clipboardText"] = "super-secret clipboard text",
            ["pasteboard"] = "clipboard-preview",
            ["smsBody"] = "Your bank code is 482913",
            ["notificationText"] = "Private notification body",
            ["token"] = "tok_live_abc123",
            ["relayToken"] = "relay-secret-token",
            ["relayEndpoint"] = "relay://relay.example.com:9443",
            ["vaultPath"] = @"C:\Users\alice\AppData\Roaming\Sethu\PrivateVault\passport.pdf",
            ["peerAddress"] = "192.168.1.42",
            ["remoteIp"] = "10.0.0.7"
        };
        var redacted = redactor.RedactFields(fields);
        var combined = string.Join("\n", redacted.Values);
        foreach (var secret in new[]
                 {
                     "482 913", "482913", "super-secret", "clipboard-preview", "Your bank",
                     "Private notification", "tok_live", "relay-secret", "relay.example.com",
                     "passport.pdf", "PrivateVault", "192.168.1.42", "10.0.0.7"
                 })
        {
            Assert.DoesNotContain(secret, combined);
        }
        Assert.Equal("<redacted-otp>", redacted["otp"]);
        Assert.Equal("<redacted-clipboard>", redacted["clipboardText"]);
        Assert.Equal("<redacted-sms>", redacted["smsBody"]);
        Assert.Equal("<redacted-notification>", redacted["notificationText"]);
        Assert.Equal("<redacted-token>", redacted["token"]);
        Assert.Equal("<redacted-token>", redacted["relayToken"]);
        Assert.Equal("<redacted-relay>", redacted["relayEndpoint"]);
        Assert.Equal("<redacted-vault>", redacted["vaultPath"]);
        Assert.Equal("<lan-peer-1>", redacted["peerAddress"]);
        Assert.Equal("<lan-peer-2>", redacted["remoteIp"]);
        Assert.Equal("<lan-peer-1>", redactor.PeerAlias("192.168.1.42:1716"));

        var message = @"OTP 482 913 for 192.168.1.42; clipboard: my-private-clipboard; token=secret-value; relay://relay.example.com:9443; C:\Users\alice\Sethu\PrivateVault\tax.pdf";
        var scrubbed = redactor.Redact(message);
        foreach (var secret in new[] { "482 913", "my-private-clipboard", "secret-value", "relay.example.com", "tax.pdf" })
            Assert.DoesNotContain(secret, scrubbed);
        Assert.Contains("<redacted-otp>", scrubbed);
        Assert.Contains("<lan-peer-1>", scrubbed);
        Assert.Contains("<redacted-clipboard>", scrubbed);
        Assert.Contains("<redacted-token>", scrubbed);
        Assert.Contains("<redacted-relay>", scrubbed);
        Assert.Contains("<redacted-vault>", scrubbed);
    }

    [Fact]
    public void ExportedBundleContainsRedactedLogsAndSystemSummary()
    {
        var root = MakeTemporaryDirectory("bundle");
        var runtime = new DiagnosticsRuntime(root);

        runtime.Info("transport", "transport.handshake.completed", "TLS handshake with 192.168.1.42:1716", new Dictionary<string, string>
        {
            ["peer"] = runtime.Redactor.PeerAlias("192.168.1.42"),
            ["tls"] = "mutual-1.2",
            ["pinned"] = "true"
        });
        runtime.Info("capabilities", "capabilities.negotiated", "", new Dictionary<string, string>
        {
            ["capabilities"] = "sethu.ping,sethu.vault.transfer",
            ["peer"] = "<lan-peer-1>"
        });
        runtime.Info("clipboard", "clipboard.item.added", "clipboard: clipboard-secret-text", new Dictionary<string, string>
        {
            ["clipboardText"] = "clipboard-secret-text",
            ["text"] = "another clipboard secret"
        });
        runtime.Info("clipboard", "clipboard.otp.detected", "OTP 482 913 received", new Dictionary<string, string>
        {
            ["otp"] = "482 913",
            ["verificationCode"] = "482913"
        });
        runtime.Info("notification", "notification.received", "notification: Private notification body", new Dictionary<string, string>
        {
            ["body"] = "Private notification body",
            ["smsBody"] = "SMS secret body"
        });
        runtime.Info("vault", "vault.private.open", @"Opened C:\Users\alice\AppData\Roaming\Sethu\PrivateVault\passport.pdf", new Dictionary<string, string>
        {
            ["vaultPath"] = @"C:\Users\alice\AppData\Roaming\Sethu\PrivateVault\passport.pdf",
            ["filename"] = "passport.pdf"
        });
        runtime.Info("relay", "transport.relay.configured", "relay://relay.example.com:9443", new Dictionary<string, string>
        {
            ["token"] = "tok_live_abc123",
            ["relayToken"] = "relay-secret-token",
            ["relayEndpoint"] = "relay://relay.example.com:9443",
            ["ip"] = "10.0.0.7"
        });
        runtime.Error("transport", "transport.error", "Handshake failed for 192.168.1.42", new Dictionary<string, string>
        {
            ["peerAddress"] = "192.168.1.42"
        });
        runtime.RecordUncaughtException(new InvalidOperationException("OTP 482 913 token=leaky-token"));

        Assert.Equal("crash.uncaught", runtime.RecentErrorCodes().First());
        Assert.Contains("transport.error", runtime.RecentErrorCodes());

        var bundle = runtime.BuildBundle(MakeSummary(), now: DateTimeOffset.FromUnixTimeSeconds(1767225600));
        Assert.True(File.Exists(bundle));
        var name = Path.GetFileName(bundle);
        Assert.Matches(new Regex(@"^sethu-diagnostics-\d{8}-\d{6}\.zip$"), name);
        Assert.StartsWith("sethu-diagnostics-", name);

        using var archive = ZipFile.OpenRead(bundle);
        var entries = archive.Entries.Select(e => e.FullName.Replace('\\', '/')).ToList();
        Assert.Contains("logs/sethu-diagnostics.log", entries);
        Assert.Contains("system-summary.json", entries);
        Assert.Contains("protocol-health.json", entries);
        Assert.Contains("README.txt", entries);
        Assert.Contains("last-crash.json", entries);

        string ReadEntry(string name)
        {
            var entry = archive.Entries.First(e => e.FullName.Replace('\\', '/') == name);
            using var reader = new StreamReader(entry.Open(), Encoding.UTF8);
            return reader.ReadToEnd();
        }

        var logText = ReadEntry("logs/sethu-diagnostics.log");
        Assert.False(string.IsNullOrWhiteSpace(logText));
        foreach (var secret in new[]
                 {
                     "482 913", "482913", "clipboard-secret-text", "another clipboard secret", "Private notification body",
                     "SMS secret body", "passport.pdf", "PrivateVault", "tok_live_abc123", "relay-secret-token",
                     "relay.example.com", "192.168.1.42", "10.0.0.7", "leaky-token"
                 })
        {
            Assert.DoesNotContain(secret, logText);
        }
        Assert.Contains("<redacted-otp>", logText);
        Assert.Contains("<redacted-clipboard>", logText);
        Assert.Contains("<redacted-content>", logText);
        Assert.Contains("<redacted-token>", logText);
        Assert.Contains("<redacted-relay>", logText);
        Assert.Contains("<redacted-vault>", logText);
        Assert.Contains("<lan-peer-1>", logText);
        Assert.Contains("capabilities.negotiated", logText);
        Assert.Contains("transport.handshake.completed", logText);
        Assert.Contains("transport.error", logText);

        var summaryText = ReadEntry("system-summary.json");
        using (var summaryDoc = JsonDocument.Parse(summaryText))
        {
            var rootEl = summaryDoc.RootElement;
            Assert.Equal("1.0.0", rootEl.GetProperty("appVersion").GetString());
            Assert.Equal("Windows", rootEl.GetProperty("platform").GetString());
            Assert.Equal("x64", rootEl.GetProperty("architecture").GetString());
            Assert.False(rootEl.GetProperty("safeMode").GetBoolean());
            Assert.Equal("strict", rootEl.GetProperty("redaction").GetString());
            Assert.Contains("sethu.ping", rootEl.GetProperty("capabilities").EnumerateArray().Select(x => x.GetString()));
            Assert.Equal("granted", rootEl.GetProperty("permissions").GetProperty("firewallPrivate").GetString());
            Assert.Contains("transport.error", rootEl.GetProperty("lastErrorCodes").EnumerateArray().Select(x => x.GetString()));
            var health = rootEl.GetProperty("protocolHealth");
            Assert.Equal("active", health.GetProperty("mdnsDiscovery").GetString());
            Assert.Equal("pinned", health.GetProperty("tlsPinning").GetString());
            Assert.Equal("LAN", health.GetProperty("activeTransport").GetString());
            Assert.Equal(1, health.GetProperty("connectedPeers").GetInt32());
        }

        var healthText = ReadEntry("protocol-health.json");
        using (var healthDoc = JsonDocument.Parse(healthText))
        {
            Assert.Equal("active", healthDoc.RootElement.GetProperty("mdnsDiscovery").GetString());
            Assert.Equal("pinned", healthDoc.RootElement.GetProperty("tlsPinning").GetString());
            Assert.Equal("LAN", healthDoc.RootElement.GetProperty("activeTransport").GetString());
        }

        var readme = ReadEntry("README.txt");
        Assert.Contains("locally", readme);
        Assert.Contains("redacted", readme);

        var allText = logText + summaryText + healthText + readme + ReadEntry("last-crash.json");
        foreach (var secret in new[] { "482 913", "clipboard-secret-text", "passport.pdf", "tok_live_abc123", "192.168.1.42", "leaky-token" })
            Assert.DoesNotContain(secret, allText);
    }

    [Fact]
    public void RotatingLogBufferCapsAtTwoFilesAndSetsPermissions()
    {
        var root = MakeTemporaryDirectory("rotation");
        var logsDir = Path.Combine(root, "logs");
        Assert.Equal(5_000_000, DiagnosticsLog.DefaultMaxFileBytes * 2);
        var log = new DiagnosticsLog(logsDir, maxFileBytes: 512);

        for (var index = 0; index < 40; index++)
        {
            log.Info("transfer", "transfer.state", $"entry-{index} token=secret-token-{index} 192.168.1.42", new Dictionary<string, string>
            {
                ["direction"] = "incoming",
                ["state"] = "in_progress",
                ["bytes"] = index.ToString()
            });
        }

        var active = Path.Combine(logsDir, "sethu-diagnostics.log");
        var rotated = Path.Combine(logsDir, "sethu-diagnostics.1.log");
        Assert.True(File.Exists(active));
        Assert.True(File.Exists(rotated));
        var activeSize = new FileInfo(active).Length;
        var rotatedSize = new FileInfo(rotated).Length;
        Assert.InRange(activeSize, 1, 512);
        Assert.InRange(rotatedSize, 1, 512);
        Assert.True(activeSize + rotatedSize <= 1024);

        Assert.Equal(2, Directory.GetFiles(logsDir, "sethu-diagnostics*").Length);
        if (!OperatingSystem.IsWindows())
        {
            Assert.Equal(UnixFileMode.UserRead | UnixFileMode.UserWrite, File.GetUnixFileMode(active));
            Assert.Equal(UnixFileMode.UserRead | UnixFileMode.UserWrite, File.GetUnixFileMode(rotated));
            Assert.Equal(UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute, File.GetUnixFileMode(logsDir));
        }

        var combined = File.ReadAllText(active) + File.ReadAllText(rotated);
        Assert.Contains("entry-39", combined);
        Assert.DoesNotContain("entry-0\"", combined);
        Assert.DoesNotContain("192.168.1.42", combined);
        Assert.DoesNotContain("secret-token-", combined);
        Assert.Contains("<redacted-token>", combined);
        Assert.Contains("<lan-peer-1>", combined);
    }

    [Fact]
    public void SafeModeTriggersAfterTwoStartupCrashesWithinThirtySecondsAndResets()
    {
        var root = MakeTemporaryDirectory("safe-mode");
        var monitor = new StartupSafetyMonitor(root, TimeSpan.FromSeconds(30));
        var t0 = DateTimeOffset.FromUnixTimeMilliseconds(1_000_000_000);

        var first = monitor.BeginStartup(t0);
        Assert.False(first.SafeMode);
        Assert.Equal(0, first.RecordedCrashCount);

        var second = monitor.BeginStartup(t0.AddSeconds(5));
        Assert.False(second.SafeMode);
        Assert.Equal(1, second.RecordedCrashCount);

        var third = monitor.BeginStartup(t0.AddSeconds(10));
        Assert.True(third.SafeMode);
        Assert.Equal(2, third.RecordedCrashCount);
        Assert.NotNull(third.Reason);
        Assert.True(monitor.IsSafeModeEnabled);

        monitor.MarkStartupHealthy();
        Assert.True(monitor.IsSafeModeEnabled);

        monitor.ResetOptionalModules();
        Assert.False(monitor.IsSafeModeEnabled);
        Assert.Null(monitor.SafeModeReason);

        var afterReset = monitor.BeginStartup(t0.AddSeconds(20));
        Assert.False(afterReset.SafeMode);
        Assert.Equal(0, afterReset.RecordedCrashCount);
        monitor.MarkStartupHealthy();

        var healthyLaunch = monitor.BeginStartup(t0.AddSeconds(25));
        Assert.False(healthyLaunch.SafeMode);
        Assert.Equal(0, healthyLaunch.RecordedCrashCount);
    }

    [Fact]
    public void CrashesOutsideThirtySecondWindowDoNotTriggerSafeMode()
    {
        var root = MakeTemporaryDirectory("safe-window");
        var monitor = new StartupSafetyMonitor(root, TimeSpan.FromSeconds(30));
        var t0 = DateTimeOffset.FromUnixTimeMilliseconds(2_000_000_000);

        _ = monitor.BeginStartup(t0);
        var next = monitor.BeginStartup(t0.AddSeconds(45));
        Assert.False(next.SafeMode);
        Assert.Equal(1, next.RecordedCrashCount);

        var third = monitor.BeginStartup(t0.AddSeconds(90));
        Assert.False(third.SafeMode);
        Assert.Equal(2, third.RecordedCrashCount);
        monitor.MarkStartupHealthy();
    }

    [Fact]
    public void SafeModePolicyPausesOptionalModulesButKeepsCore()
    {
        foreach (var plugin in new[] { "browser-handoff", "dev-tunnel", "document-scanner", "auth-approval", "private-vault", "phase3-continuity" })
        {
            Assert.False(SafeModePolicy.ShouldRegister(plugin, safeMode: true));
            Assert.True(SafeModePolicy.ShouldRegister(plugin, safeMode: false));
            Assert.True(SafeModePolicy.IsPaused(plugin, safeMode: true));
        }
        foreach (var core in new[] { "ping", "sethu-service", "battery", "clipboard", "notification", "share", "handoff", "lockdevice" })
        {
            Assert.True(SafeModePolicy.ShouldRegister(core, safeMode: true));
            Assert.False(SafeModePolicy.IsPaused(core, safeMode: true));
        }
    }

    [Fact]
    public void TransportClassifierDistinguishesLanTailscaleAndRelay()
    {
        Assert.Equal("LAN", DiagnosticsTransportClassifier.Classify(null, new[] { "192.168.1.42" }));
        Assert.Equal("Tailscale", DiagnosticsTransportClassifier.Classify(null, new[] { "100.101.102.103" }));
        Assert.Equal("Relay", DiagnosticsTransportClassifier.Classify("relay://relay.example.com:9443", new[] { "192.168.1.42" }));
        Assert.Equal("None", DiagnosticsTransportClassifier.Classify(null, Array.Empty<string>()));
        Assert.True(DiagnosticsTransportClassifier.IsTailscaleAddress("100.64.0.1:1716"));
        Assert.False(DiagnosticsTransportClassifier.IsTailscaleAddress("192.168.1.42"));
    }
}
