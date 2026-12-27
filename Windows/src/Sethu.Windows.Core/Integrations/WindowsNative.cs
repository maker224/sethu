using System.Runtime.InteropServices;
using Sethu.Windows.Core.Protocol;

namespace Sethu.Windows.Core.Integrations;

/// <summary>
/// Best-effort Windows-native integrations (SendInput-style mouse/keyboard,
/// lock workstation, battery, waveOut mute). Every method is a no-op on
/// non-Windows hosts so UI/tests still run on macOS/CI Linux.
/// </summary>
public static class WindowsNative
{
    [StructLayout(LayoutKind.Sequential)] private struct POINT { public int X; public int Y; }
    [StructLayout(LayoutKind.Sequential)] private struct SYSTEM_POWER_STATUS
    {
        public byte ACLineStatus; public byte BatteryFlag; public byte BatteryLifePercent;
        public byte SystemStatusFlag; public int BatteryLifeTime; public int BatteryFullLifeTime;
    }

    [DllImport("user32.dll")] private static extern bool GetCursorPos(out POINT lpPoint);
    [DllImport("user32.dll")] private static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] private static extern void mouse_event(uint flags, uint dx, uint dy, int data, UIntPtr extraInfo);
    [DllImport("user32.dll")] private static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extraInfo);
    [DllImport("user32.dll")] private static extern short VkKeyScanW(char ch);
    [DllImport("user32.dll", SetLastError = true)] private static extern bool LockWorkStation();
    [DllImport("kernel32.dll")] private static extern bool GetSystemPowerStatus(out SYSTEM_POWER_STATUS status);
    [DllImport("user32.dll")] private static extern int GetSystemMetrics(int nIndex);
    [DllImport("winmm.dll")] private static extern uint waveOutGetVolume(IntPtr hwo, out uint volume);
    [DllImport("winmm.dll")] private static extern uint waveOutSetVolume(IntPtr hwo, uint volume);

    private const uint MOUSEEVENTF_LEFTDOWN = 0x0002, MOUSEEVENTF_LEFTUP = 0x0004;
    private const uint MOUSEEVENTF_RIGHTDOWN = 0x0008, MOUSEEVENTF_RIGHTUP = 0x0010;
    private const uint MOUSEEVENTF_MIDDLEDOWN = 0x0020, MOUSEEVENTF_MIDDLEUP = 0x0040;
    private const uint MOUSEEVENTF_WHEEL = 0x0800;
    private const uint KEYEVENTF_KEYUP = 0x0002;
    private static bool _savedVolume;
    private static uint _savedVolumeValue;

    public static bool IsSupported => OperatingSystem.IsWindows();

    public static bool LockWorkstation()
    {
        if (!IsSupported) return false;
        try { return LockWorkStation(); } catch { return false; }
    }

    public static (int Percent, bool Charging)? GetBattery()
    {
        if (!IsSupported) return null;
        try
        {
            if (!GetSystemPowerStatus(out var status)) return null;
            var percent = status.BatteryLifePercent == 255 ? -1 : status.BatteryLifePercent;
            if (percent < 0) return null;
            return (percent, status.ACLineStatus == 1 || (status.BatteryFlag & 8) != 0);
        }
        catch { return null; }
    }

    public static bool MuteSystemAudio(bool mute)
    {
        if (!IsSupported) return false;
        try
        {
            if (!_savedVolume)
            {
                if (waveOutGetVolume(IntPtr.Zero, out _savedVolumeValue) != 0) return false;
                _savedVolume = true;
            }
            return waveOutSetVolume(IntPtr.Zero, mute ? 0u : _savedVolumeValue) == 0;
        }
        catch { return false; }
    }

    public static string? HandleMousepadRequest(NetworkPacket packet)
    {
        if (!IsSupported) return null;
        try
        {
            if (packet.Body["scroll"] is not null && packet.GetBool("scroll"))
            {
                var dy = ReadDouble(packet, "dy");
                if (Math.Abs(dy) > 0.01) mouse_event(MOUSEEVENTF_WHEEL, 0, 0, dy > 0 ? -120 : 120, UIntPtr.Zero);
                return "Remote scroll";
            }
            var dx = ReadDouble(packet, "dx");
            var dy2 = ReadDouble(packet, "dy");
            if (Math.Abs(dx) > 0.01 || Math.Abs(dy2) > 0.01)
            {
                if (GetCursorPos(out var point))
                    SetCursorPos(point.X + (int)Math.Round(dx), point.Y + (int)Math.Round(dy2));
                return "Remote pointer move";
            }
            if (packet.GetBool("rightclick")) { mouse_event(MOUSEEVENTF_RIGHTDOWN, 0, 0, 0, UIntPtr.Zero); mouse_event(MOUSEEVENTF_RIGHTUP, 0, 0, 0, UIntPtr.Zero); return "Remote right click"; }
            if (packet.GetBool("middleclick")) { mouse_event(MOUSEEVENTF_MIDDLEDOWN, 0, 0, 0, UIntPtr.Zero); mouse_event(MOUSEEVENTF_MIDDLEUP, 0, 0, 0, UIntPtr.Zero); return "Remote middle click"; }
            if (packet.GetBool("singleclick")) { mouse_event(MOUSEEVENTF_LEFTDOWN, 0, 0, 0, UIntPtr.Zero); mouse_event(MOUSEEVENTF_LEFTUP, 0, 0, 0, UIntPtr.Zero); return "Remote click"; }
            if (packet.GetBool("doubleclick"))
            {
                for (var i = 0; i < 2; i++) { mouse_event(MOUSEEVENTF_LEFTDOWN, 0, 0, 0, UIntPtr.Zero); mouse_event(MOUSEEVENTF_LEFTUP, 0, 0, 0, UIntPtr.Zero); }
                return "Remote double click";
            }
            if (packet.GetLong("specialKey") is { } special)
            {
                if (VirtualKeyForSpecial((int)special) is { } vk) PressKey(vk);
                return $"Remote special key {special}";
            }
            if (packet.GetString("key") is { Length: > 0 } key)
            {
                var ctrl = packet.GetBool("ctrl");
                var alt = packet.GetBool("alt");
                var shift = packet.GetBool("shift");
                var super = packet.GetBool("super");
                if (ctrl) keybd_event(0x11, 0, 0, UIntPtr.Zero);
                if (alt) keybd_event(0x12, 0, 0, UIntPtr.Zero);
                if (shift) keybd_event(0x10, 0, 0, UIntPtr.Zero);
                if (super) keybd_event(0x5B, 0, 0, UIntPtr.Zero);
                foreach (var ch in key)
                {
                    var scan = VkKeyScanW(ch);
                    var vkCode = scan == -1 ? (byte)0 : (byte)(scan & 0xFF);
                    if (vkCode != 0) PressKey(vkCode);
                }
                if (super) keybd_event(0x5B, 0, KEYEVENTF_KEYUP, UIntPtr.Zero);
                if (shift) keybd_event(0x10, 0, KEYEVENTF_KEYUP, UIntPtr.Zero);
                if (alt) keybd_event(0x12, 0, KEYEVENTF_KEYUP, UIntPtr.Zero);
                if (ctrl) keybd_event(0x11, 0, KEYEVENTF_KEYUP, UIntPtr.Zero);
                return "Remote keyboard input";
            }
        }
        catch { }
        return null;
    }


    public static string? HandleMprisRequest(NetworkPacket packet)
    {
        if (!IsSupported) return null;
        var action = packet.GetString("action") ?? "";
        if (action.Length == 0) return null;
        byte? vk = action.ToLowerInvariant() switch
        {
            "playpause" or "toggle" => (byte)0xB3,
            "play" or "pause" or "stop" => (byte)0xB3,
            "next" or "nexttrack" => (byte)0xB0,
            "previous" or "previoustrack" => (byte)0xB1,
            _ => null
        };
        if (vk is null) return null;
        try { PressKey(vk.Value); return $"Media {action}"; } catch { return null; }
    }

    public static int GetSystemVolumePercent()
    {
        if (!IsSupported) return -1;
        try
        {
            if (waveOutGetVolume(IntPtr.Zero, out var volume) != 0) return -1;
            var left = (ushort)(volume & 0xFFFF);
            return (int)Math.Round(left * 100.0 / 65535.0);
        }
        catch { return -1; }
    }

    public static bool SetSystemVolumePercent(int percent)
    {
        if (!IsSupported) return false;
        try
        {
            var p = Math.Clamp(percent, 0, 100);
            var value = (uint)Math.Round(p * 65535.0 / 100.0);
            var combined = value | (value << 16);
            return waveOutSetVolume(IntPtr.Zero, combined) == 0;
        }
        catch { return false; }
    }

    public static string? HandleSystemVolumeRequest(NetworkPacket packet)
    {
        if (!IsSupported) return null;
        if (packet.Body["volume"] is System.Text.Json.Nodes.JsonValue volValue)
        {
            double? raw = volValue.TryGetValue<double>(out var d) ? d : volValue.TryGetValue<long>(out var l) ? l : null;
            if (raw is { } volume)
            {
                var percent = volume <= 100 ? (int)Math.Round(volume) : (int)Math.Round(volume / 65535.0 * 100);
                if (SetSystemVolumePercent(percent)) return $"Volume set to {percent}%";
            }
        }
        if (packet.GetLong("delta") is { } delta)
        {
            var current = GetSystemVolumePercent();
            if (current >= 0 && SetSystemVolumePercent(current + (int)delta)) return $"Volume {current + (int)delta}%";
        }
        if (packet.GetBool("mute")) return MuteSystemAudio(true) ? "Volume muted" : null;
        return null;
    }


    public static string? HandlePresenter(NetworkPacket packet)
    {
        if (!IsSupported) return null;
        try
        {
            if (packet.GetBool("stop")) return "Presenter pointer stopped";
            var dx = ReadDouble(packet, "dx");
            var dy = ReadDouble(packet, "dy");
            var width = Math.Max(1, GetSystemMetrics(0));
            var height = Math.Max(1, GetSystemMetrics(1));
            if (GetCursorPos(out var point))
            {
                var nx = Math.Clamp(point.X + (int)Math.Round(dx * width), 0, width - 1);
                var ny = Math.Clamp(point.Y + (int)Math.Round(dy * height), 0, height - 1);
                SetCursorPos(nx, ny);
                return "Presenter pointer moved";
            }
        }
        catch { }
        return null;
    }

    public static string? HandleDigitizerSession(NetworkPacket packet)
    {
        if (!IsSupported) return null;
        var action = packet.GetString("action") ?? "";
        return action == "start" ? $"Digitizer session started {packet.GetLong("width")}x{packet.GetLong("height")}"
            : action == "end" ? "Digitizer session ended" : null;
    }

    public static string? HandleDigitizerPoint(NetworkPacket packet)
    {
        if (!IsSupported) return null;
        try
        {
            var width = Math.Max(1, GetSystemMetrics(0));
            var height = Math.Max(1, GetSystemMetrics(1));
            var x = Math.Clamp(ReadDouble(packet, "x"), 0, 1);
            var y = Math.Clamp(ReadDouble(packet, "y"), 0, 1);
            SetCursorPos((int)Math.Round(x * (width - 1)), (int)Math.Round(y * (height - 1)));
            return packet.GetBool("touching") ? "Digitizer pen touching" : "Digitizer pen hover";
        }
        catch { return null; }
    }

    private static double ReadDouble(NetworkPacket packet, string field)
    {
        if (packet.Body[field] is System.Text.Json.Nodes.JsonValue value)
        {
            if (value.TryGetValue<double>(out var d)) return d;
            if (value.TryGetValue<long>(out var l)) return l;
        }
        return 0;
    }

    private static void PressKey(byte vk)
    {
        keybd_event(vk, 0, 0, UIntPtr.Zero);
        keybd_event(vk, 0, KEYEVENTF_KEYUP, UIntPtr.Zero);
    }

    private static byte? VirtualKeyForSpecial(int special) => special switch
    {
        1 => 0x08, 2 => 0x09, 3 => 0x0A, 4 => 0x25, 5 => 0x26, 6 => 0x27, 7 => 0x28,
        8 => 0x21, 9 => 0x22, 10 => 0x24, 11 => 0x23, 12 => 0x0D, 13 => 0x2E, 14 => 0x1B,
        17 => 0xA2, 18 => 0xA4, 19 => 0xA0, 20 => 0x5B,
        21 => 0x70, 22 => 0x71, 23 => 0x72, 24 => 0x73, 25 => 0x74,
        26 => 0x75, 27 => 0x76, 28 => 0x77, 29 => 0x78, 30 => 0x79, 31 => 0x7A, 32 => 0x7B,
        _ => null
    };
}
