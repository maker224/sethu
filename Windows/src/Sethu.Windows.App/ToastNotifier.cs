using System.Diagnostics;
using System.Security;

namespace Sethu.Windows;

/// <summary>
/// Native Windows toast via the built-in WinRT ToastNotificationManager invoked
/// through Windows PowerShell (no extra NuGet dependency). Best-effort; on
/// non-Windows hosts this is a no-op and the in-app Feed still shows the item.
/// </summary>
public static class ToastNotifier
{
    public static void Show(string title, string body)
    {
        if (!OperatingSystem.IsWindows()) return;
        try
        {
            var safeTitle = SecurityElement.Escape(title) ?? "Sethu";
            var safeBody = SecurityElement.Escape(body) ?? "";
            var xml = $"<toast><visual><binding template=\"ToastGeneric\"><text>{safeTitle}</text><text>{safeBody}</text></binding></visual></toast>";
            var script = "$ErrorActionPreference='SilentlyContinue';" +
                "[Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null;" +
                "[Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime] | Out-Null;" +
                "$xml = New-Object Windows.Data.Xml.Dom.XmlDocument;" +
                $"$xml.LoadXml('{xml.Replace("'", "''")}');" +
                "$toast = New-Object Windows.UI.Notifications.ToastNotification($xml);" +
                "[Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier('Sethu.Windows').Show($toast);";
            Process.Start(new ProcessStartInfo
            {
                FileName = "powershell.exe",
                Arguments = "-NoProfile -NonInteractive -WindowStyle Hidden -Command \"" + script.Replace("\"", "\\\"") + "\"",
                CreateNoWindow = true,
                UseShellExecute = false,
                WindowStyle = ProcessWindowStyle.Hidden
            });
        }
        catch
        {
            // Toast failures must never affect notification routing.
        }
    }
}
