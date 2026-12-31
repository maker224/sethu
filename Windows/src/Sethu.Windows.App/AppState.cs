using System.Text.Json;
using System.Text.Json.Nodes;
using Avalonia;
using Avalonia.Media;

namespace Sethu.Windows;

public sealed class UserPreferences
{
    public int Version { get; set; } = 2;
    public string Theme { get; set; } = "Catppuccin";
    public string Accent { get; set; } = "White";
    public bool AutoCopyScannerText { get; set; } = false;
    public bool PhoneApprovalForHighRisk { get; set; } = false;
    public string SeamlessScreenEdge { get; set; } = "off";
    public bool ProximityAutoWake { get; set; } = false;
    public double AudioBridgeVolume { get; set; } = 0.7;

    public static readonly string[] Themes =
    {
        "Catppuccin", "Nord", "Gruvbox", "Everforest", "Tokyo Night", "Rose Pine", "Light"
    };

    /// Maps removed legacy theme names to the closest new theme so existing
    /// preferences keep working after upgrading.
    public static string NormalizeTheme(string? raw)
    {
        var value = (raw ?? "").Trim();
        foreach (var theme in Themes)
        {
            if (string.Equals(theme, value, StringComparison.OrdinalIgnoreCase)) return theme;
        }
        return value.ToLowerInvariant() switch
        {
            "ocean" => "Nord",
            "sunset" => "Gruvbox",
            "forest" => "Everforest",
            "aurora" => "Tokyo Night",
            "rose" => "Rose Pine",
            "light" => "Light",
            "daylight" => "Light",
            _ => "Catppuccin"
        };
    }

    public static readonly string[] Accents =
    {
        "White", "Blue", "Purple", "Pink", "Orange", "Green", "Teal", "Red", "Graphite"
    };

    public static string NormalizeAccent(string? raw)
    {
        var value = (raw ?? "").Trim();
        foreach (var accent in Accents)
        {
            if (string.Equals(accent, value, StringComparison.OrdinalIgnoreCase)) return accent;
        }
        return "White";
    }

    public static UserPreferences Load(string path)
    {
        try
        {
            if (File.Exists(path))
            {
                var node = JsonNode.Parse(File.ReadAllText(path))?.AsObject();
                if (node is not null)
                {
                    var version = node["version"]?.GetValue<int>() ?? 0;
                    var theme = node["theme"]?.GetValue<string>() ?? "Catppuccin";
                    var accent = node["accent"]?.GetValue<string>() ?? "White";
                    var autoCopy = node["autoCopyScannerText"]?.GetValue<bool>() ?? false;
                    var phoneApproval = node["phoneApprovalForHighRisk"]?.GetValue<bool>() ?? false;
                    var seamlessEdge = node["seamlessScreenEdge"]?.GetValue<string>() ?? "off";
                    if (seamlessEdge is not ("off" or "left" or "right")) seamlessEdge = "off";
                    var proximityWake = node["proximityAutoWake"]?.GetValue<bool>() ?? false;
                    var audioVolume = Math.Clamp(node["audioBridgeVolume"]?.GetValue<double>() ?? 0.7, 0.0, 1.0);
                    // Blue was the old built-in accent default; migrate it to the
                    // new White default while preserving explicit non-blue choices.
                    if (version < 2 && string.Equals(accent, "Blue", StringComparison.OrdinalIgnoreCase))
                        accent = "White";
                    return new UserPreferences
                    {
                        Version = 2,
                        Theme = NormalizeTheme(theme),
                        Accent = NormalizeAccent(accent),
                        AutoCopyScannerText = autoCopy,
                        PhoneApprovalForHighRisk = phoneApproval,
                        SeamlessScreenEdge = seamlessEdge,
                        ProximityAutoWake = proximityWake,
                        AudioBridgeVolume = audioVolume
                    };
                }
            }
        }
        catch { }
        return new UserPreferences();
    }

    public void Save(string path)
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(path)!);
            File.WriteAllText(path, new JsonObject
                {
                    ["version"] = 2, ["theme"] = Theme, ["accent"] = Accent,
                    ["autoCopyScannerText"] = AutoCopyScannerText,
                    ["phoneApprovalForHighRisk"] = PhoneApprovalForHighRisk,
                    ["seamlessScreenEdge"] = SeamlessScreenEdge,
                    ["proximityAutoWake"] = ProximityAutoWake,
                    ["audioBridgeVolume"] = AudioBridgeVolume
                }.ToJsonString(new JsonSerializerOptions { WriteIndented = true }));
        }
        catch { }
    }
}

public static class ThemeManager
{
    private static readonly Dictionary<string, (string Win, string Side, string Card, string Inset, string Text, string Muted, string Border, string Eyebrow)> Palettes =
        new(StringComparer.OrdinalIgnoreCase)
        {
            // Flag-ship dark Fluent navy surfaces. Theme colour remains in the
            // subtle backend tint, typography accents and eyebrow hue.
            ["Catppuccin"] = ("#0F141E", "#0C121B", "#141C2A", "#1A2436", "#F1F5F9", "#94A3B8", "#263248", "#7DD3FC"),
            ["Nord"] = ("#0F1622", "#0C131D", "#142031", "#1A2A3D", "#E8EEF7", "#9AA8BD", "#283A50", "#88C0D0"),
            ["Gruvbox"] = ("#12151B", "#0F1218", "#1A1E26", "#222832", "#F0E6D2", "#A89984", "#333B47", "#FDBA74"),
            ["Everforest"] = ("#10171A", "#0D1316", "#162126", "#1C2B30", "#E3E8DC", "#9DA9A0", "#2B3D42", "#A7C080"),
            ["Tokyo Night"] = ("#0F1422", "#0C101B", "#161D33", "#1D2743", "#DCE3FF", "#94A3C4", "#29365A", "#7AA2F7"),
            ["Rose Pine"] = ("#14121D", "#100E18", "#1D1A2B", "#262237", "#F0ECF9", "#A29DB8", "#352F4B", "#C4A7E7"),
            ["Light"] = ("#F4F6FB", "#FFFFFF", "#FFFFFF", "#EEF2F8", "#101828", "#5B677A", "#D8E0EE", "#2563EB")
        };

    private static readonly Dictionary<string, Color> AccentColors = new(StringComparer.OrdinalIgnoreCase)
    {
        ["White"] = Color.Parse("#F8FAFC"),
        ["Blue"] = Color.Parse("#60A5FA"),
        ["Purple"] = Color.Parse("#A78BFA"),
        ["Pink"] = Color.Parse("#F472B6"),
        ["Orange"] = Color.Parse("#FB923C"),
        ["Green"] = Color.Parse("#4ADE80"),
        ["Teal"] = Color.Parse("#2DD4BF"),
        ["Red"] = Color.Parse("#F87171"),
        ["Graphite"] = Color.Parse("#94A3B8")
    };

    public static string HexOf(string accent) => "#" + AccentColor(accent).ToString()[3..];

    public static Color AccentColor(string accent) =>
        AccentColors.TryGetValue(accent, out var color) ? color : AccentColors["White"];

    public static void Apply(Application app, UserPreferences prefs)
    {
        var themeName = UserPreferences.NormalizeTheme(prefs.Theme);
        var p = Palettes.TryGetValue(themeName, out var palette) ? palette : Palettes["Catppuccin"];
        bool isLight = themeName == "Light";
        var accent = isLight && string.Equals(prefs.Accent, "White", StringComparison.OrdinalIgnoreCase)
            ? Color.Parse("#2563EB") : AccentColor(prefs.Accent);
        var resources = app.Resources;
        app.RequestedThemeVariant = isLight ? Avalonia.Styling.ThemeVariant.Light : Avalonia.Styling.ThemeVariant.Dark;
        if (isLight)
        {
            resources["WindowBg"] = Brush("#F4F6FB");
            resources["SidebarBg"] = WithAlpha("#FFFFFF", 0.86);
            resources["CardBg"] = WithAlpha("#FFFFFF", 0.90);
            resources["InsetBg"] = Brush("#EEF2F8");
            resources["HeaderBg"] = Brush("#00000000");
            resources["TextPrimary"] = Brush("#101828");
            resources["TextMuted"] = Brush("#5B677A");
            resources["BorderBrush"] = Brush("#D8E0EE");
            resources["BorderStrongBrush"] = Brush("#C3CEDF");
            resources["EyebrowBrush"] = Brush("#2563EB");
            resources["AccentBrush"] = new SolidColorBrush(accent);
            resources["AccentSoft"] = new SolidColorBrush(accent, 0.14);
            resources["SuccessBrush"] = Brush("#047857");
            resources["WarningBrush"] = Brush("#B45309");
            resources["DangerBrush"] = Brush("#DC2626");
            resources["NavHover"] = WithAlpha("#101828", 0.06);
            resources["NavActiveBg"] = WithAlpha("#2563EB", 0.12);
            resources["BrandAccentBrush"] = Brush("#2563EB");
            resources["BrandBlueBrush"] = Brush("#1D4ED8");
            resources["BrandSoftBrush"] = WithAlpha("#2563EB", 0.12);
            resources["BrandBorderBrush"] = WithAlpha("#2563EB", 0.32);
            resources["BackdropGradient"] = Gradient("#F4F6FB", "#F8FAFD", "#E8EEF8");
            resources["BeamBrush"] = HorizontalBeam("#002563EB", "#802563EB", "#FF2563EB", "#804F46E5", "#004F46E5");
            resources["BrandGradientBrush"] = Gradient2("#3B82F6", "#2563EB");
            resources["BrandGradientHoverBrush"] = Gradient2("#60A5FA", "#3B82F6");
            resources["SystemAccentColor"] = Color.Parse("#2563EB");
            resources["SystemAccentColorDark1"] = Color.Parse("#1D4ED8");
            resources["SystemAccentColorDark2"] = Color.Parse("#1E40AF");
            resources["SystemAccentColorDark3"] = Color.Parse("#1E3A8A");
            resources["SystemAccentColorLight1"] = Color.Parse("#3B82F6");
            resources["SystemAccentColorLight2"] = Color.Parse("#60A5FA");
            resources["SystemAccentColorLight3"] = Color.Parse("#93C5FD");
            return;
        }
        resources["WindowBg"] = Brush(p.Win);
        resources["SidebarBg"] = WithAlpha(p.Side, 0.82);
        resources["CardBg"] = WithAlpha("#FFFFFF", 0.05);
        resources["InsetBg"] = WithAlpha("#FFFFFF", 0.035);
        resources["HeaderBg"] = Brush("#00000000");
        resources["TextPrimary"] = Brush(p.Text);
        resources["TextMuted"] = Brush(p.Muted);
        resources["BorderBrush"] = WithAlpha("#FFFFFF", 0.10);
        resources["BorderStrongBrush"] = WithAlpha("#FFFFFF", 0.16);
        resources["EyebrowBrush"] = Brush(p.Eyebrow);
        resources["AccentBrush"] = new SolidColorBrush(accent);
        resources["AccentSoft"] = new SolidColorBrush(accent, 0.18);
        resources["SuccessBrush"] = Brush("#34D399");
        resources["WarningBrush"] = Brush("#FBBF24");
        resources["DangerBrush"] = Brush("#F87171");
        resources["NavHover"] = WithAlpha("#FFFFFF", 0.07);
        resources["NavActiveBg"] = WithAlpha("#38BDF8", 0.14);
        resources["BrandAccentBrush"] = Brush("#38BDF8");
        resources["BrandBlueBrush"] = Brush("#2563EB");
        resources["BrandSoftBrush"] = WithAlpha("#38BDF8", 0.15);
        resources["BrandBorderBrush"] = WithAlpha("#38BDF8", 0.35);
        resources["BackdropGradient"] = Gradient("#0F141E", "#121A27", "#161D2B");
        resources["BeamBrush"] = HorizontalBeam("#0038BDF8", "#8038BDF8", "#FF38BDF8", "#8060A5FA", "#0060A5FA");
        resources["BrandGradientBrush"] = Gradient2("#38BDF8", "#2563EB");
        resources["BrandGradientHoverBrush"] = Gradient2("#5CCBF8", "#3B82F6");
        resources["SystemAccentColor"] = Color.Parse("#38BDF8");
        resources["SystemAccentColorDark1"] = Color.Parse("#0EA5E9");
        resources["SystemAccentColorDark2"] = Color.Parse("#0284C7");
        resources["SystemAccentColorDark3"] = Color.Parse("#0369A1");
        resources["SystemAccentColorLight1"] = Color.Parse("#7DD3FC");
        resources["SystemAccentColorLight2"] = Color.Parse("#BAE6FD");
        resources["SystemAccentColorLight3"] = Color.Parse("#E0F2FE");
    }

    private static IBrush Gradient(string a, string b, string c) => new LinearGradientBrush
    {
        StartPoint = new RelativePoint(0, 0, RelativeUnit.Relative),
        EndPoint = new RelativePoint(1, 1, RelativeUnit.Relative),
        GradientStops =
        {
            new GradientStop(Color.Parse(a), 0),
            new GradientStop(Color.Parse(b), 0.55),
            new GradientStop(Color.Parse(c), 1)
        }
    };

    private static IBrush Gradient2(string a, string b) => new LinearGradientBrush
    {
        StartPoint = new RelativePoint(0, 0, RelativeUnit.Relative),
        EndPoint = new RelativePoint(1, 1, RelativeUnit.Relative),
        GradientStops =
        {
            new GradientStop(Color.Parse(a), 0),
            new GradientStop(Color.Parse(b), 1)
        }
    };

    private static IBrush HorizontalBeam(string a, string b, string c, string d, string e) => new LinearGradientBrush
    {
        StartPoint = new RelativePoint(0, 0.5, RelativeUnit.Relative),
        EndPoint = new RelativePoint(1, 0.5, RelativeUnit.Relative),
        GradientStops =
        {
            new GradientStop(Color.Parse(a), 0),
            new GradientStop(Color.Parse(b), 0.25),
            new GradientStop(Color.Parse(c), 0.5),
            new GradientStop(Color.Parse(d), 0.75),
            new GradientStop(Color.Parse(e), 1)
        }
    };

    private static IBrush Brush(string hex) => new SolidColorBrush(Color.Parse(hex));
    private static IBrush ColorBrush(string raw) => new SolidColorBrush(Color.Parse(raw));

    private static IBrush WithAlpha(string hex, double alpha)
    {
        var c = Color.Parse(hex);
        return new SolidColorBrush(Color.FromArgb((byte)(alpha * 255), c.R, c.G, c.B));
    }
}

public sealed class DeviceRowUi
{
    public string DeviceId { get; init; } = "";
    public string Name { get; init; } = "";
    public string Status { get; init; } = "";
    public string Detail { get; init; } = "";
    public string Badge { get; init; } = "";
    public string BatteryText { get; init; } = "";
}

public sealed class FeedItemUi
{
    public string Id { get; init; } = "";
    public string DeviceId { get; init; } = "";
    public string AppName { get; init; } = "Other";
    public string Title { get; init; } = "";
    public string Text { get; init; } = "";
    public string Category { get; init; } = "Apps";
    public string Sender { get; init; } = "";
    public DateTimeOffset ReceivedAt { get; init; } = DateTimeOffset.Now;
    public string Initial => string.IsNullOrWhiteSpace(AppName) ? "?" : AppName.Trim()[..1].ToUpperInvariant();
    public string Preview => !string.IsNullOrWhiteSpace(Text) ? Text : Title;
    public string TimeText => ReceivedAt.ToLocalTime().ToString("HH:mm");
    public string Meta => string.IsNullOrWhiteSpace(Sender) ? AppName : $"{AppName} · {Sender}";
}

public sealed class ContactRowUi
{
    public string Name { get; init; } = "";
    public string Detail { get; init; } = "";
    public string Initial => string.IsNullOrWhiteSpace(Name) ? "?" : Name.Trim()[..1].ToUpperInvariant();
}

public sealed class SmsRowUi
{
    public string Address { get; init; } = "";
    public string Body { get; init; } = "";
    public string TimeText { get; init; } = "";
    public string Direction { get; init; } = "";
    public string Header => $"{Address} · {Direction} · {TimeText}";
}
