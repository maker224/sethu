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

    public static readonly string[] Themes =
    {
        "Catppuccin", "Nord", "Gruvbox", "Everforest", "Tokyo Night", "Rose Pine"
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
                    // Blue was the old built-in accent default; migrate it to the
                    // new White default while preserving explicit non-blue choices.
                    if (version < 2 && string.Equals(accent, "Blue", StringComparison.OrdinalIgnoreCase))
                        accent = "White";
                    return new UserPreferences
                    {
                        Version = 2,
                        Theme = NormalizeTheme(theme),
                        Accent = NormalizeAccent(accent)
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
                    ["version"] = 2, ["theme"] = Theme, ["accent"] = Accent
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
            ["Rose Pine"] = ("#14121D", "#100E18", "#1D1A2B", "#262237", "#F0ECF9", "#A29DB8", "#352F4B", "#C4A7E7")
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
        var p = Palettes.TryGetValue(UserPreferences.NormalizeTheme(prefs.Theme), out var palette) ? palette : Palettes["Catppuccin"];
        var accent = AccentColor(prefs.Accent);
        var resources = app.Resources;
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
        resources["BrandGradientBrush"] = new LinearGradientBrush
        {
            StartPoint = new RelativePoint(0, 0, RelativeUnit.Relative),
            EndPoint = new RelativePoint(1, 1, RelativeUnit.Relative),
            GradientStops =
            {
                new GradientStop(Color.Parse("#38BDF8"), 0),
                new GradientStop(Color.Parse("#2563EB"), 1)
            }
        };
        resources["BrandGradientHoverBrush"] = new LinearGradientBrush
        {
            StartPoint = new RelativePoint(0, 0, RelativeUnit.Relative),
            EndPoint = new RelativePoint(1, 1, RelativeUnit.Relative),
            GradientStops =
            {
                new GradientStop(Color.Parse("#5CCBF8"), 0),
                new GradientStop(Color.Parse("#3B82F6"), 1)
            }
        };
        // Fluent controls (ToggleSwitch, focus rings) use the cyan-blue
        // flagship accent regardless of the legacy accent preference.
        resources["SystemAccentColor"] = Color.Parse("#38BDF8");
        resources["SystemAccentColorDark1"] = Color.Parse("#0EA5E9");
        resources["SystemAccentColorDark2"] = Color.Parse("#0284C7");
        resources["SystemAccentColorDark3"] = Color.Parse("#0369A1");
        resources["SystemAccentColorLight1"] = Color.Parse("#7DD3FC");
        resources["SystemAccentColorLight2"] = Color.Parse("#BAE6FD");
        resources["SystemAccentColorLight3"] = Color.Parse("#E0F2FE");
    }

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
