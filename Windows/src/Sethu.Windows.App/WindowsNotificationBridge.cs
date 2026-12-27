using System.Diagnostics;
using System.Reflection;
using System.Text.Json.Nodes;

namespace Sethu.Windows;

/// <summary>
/// Launches the embedded Windows PowerShell UserNotificationListener helper on
/// Windows and forwards new local toast JSON lines to Focus Feed. On non-Windows
/// hosts Start() is a no-op.
/// </summary>
public sealed class WindowsNotificationBridge : IDisposable
{
    private Process? _process;
    public event Action<JsonObject>? NotificationCaptured;
    public event Action<string>? Status;

    public void Start()
    {
        if (!OperatingSystem.IsWindows()) return;
        try
        {
            var assembly = Assembly.GetExecutingAssembly();
            var resourceName = assembly.GetManifestResourceNames()
                .FirstOrDefault(n => n.EndsWith("windows-notification-listener.ps1", StringComparison.OrdinalIgnoreCase));
            if (resourceName is null)
            {
                Status?.Invoke("Notification listener helper resource missing");
                return;
            }
            using var stream = assembly.GetManifestResourceStream(resourceName);
            if (stream is null) return;
            var scriptPath = Path.Combine(Path.GetTempPath(), "sethu-notification-listener.ps1");
            using (var reader = new StreamReader(stream))
                File.WriteAllText(scriptPath, reader.ReadToEnd());

            _process = new Process
            {
                StartInfo = new ProcessStartInfo
                {
                    FileName = "powershell.exe",
                    Arguments = $"-NoProfile -ExecutionPolicy Bypass -File \"{scriptPath}\"",
                    RedirectStandardOutput = true,
                    RedirectStandardError = true,
                    UseShellExecute = false,
                    CreateNoWindow = true,
                    WindowStyle = ProcessWindowStyle.Hidden
                }
            };
            _process.OutputDataReceived += (_, e) =>
            {
                if (string.IsNullOrWhiteSpace(e.Data)) return;
                try
                {
                    var node = JsonNode.Parse(e.Data)?.AsObject();
                    if (node is null) return;
                    if (node["error"] is { } errorNode)
                    {
                        try { Status?.Invoke("Local notification capture: " + errorNode.GetValue<string>()); } catch { }
                        return;
                    }
                    NotificationCaptured?.Invoke(node);
                }
                catch { }
            };
            _process.ErrorDataReceived += (_, e) =>
            {
                if (!string.IsNullOrWhiteSpace(e.Data)) Status?.Invoke("Local notification helper: " + e.Data);
            };
            _process.Start();
            _process.BeginOutputReadLine();
            _process.BeginErrorReadLine();
            Status?.Invoke("Local Windows notification capture started");
        }
        catch (Exception ex)
        {
            Status?.Invoke("Local notification capture unavailable: " + ex.Message);
        }
    }

    public void Dispose()
    {
        try
        {
            if (_process is { HasExited: false }) _process.Kill(entireProcessTree: true);
        }
        catch { }
        _process?.Dispose();
        _process = null;
    }
}
