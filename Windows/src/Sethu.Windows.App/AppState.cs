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
            // Catppuccin Mocha (catppuccin.com)
            ["Catppuccin"] = ("#11111B", "#181825", "#1E1E2E", "#313244", "#CDD6F4", "#A6ADC8", "#45475A", "#CBA6F7"),
            // Nord Polar Night + Frost (nordtheme.com)
            ["Nord"] = ("#2E3440", "#272C36", "#3B4252", "#434C5E", "#ECEFF4", "#D8DEE9", "#4C566A", "#88C0D0"),
            // Gruvbox Dark Medium (gruvbox.org)
            ["Gruvbox"] = ("#282828", "#1D2021", "#3C3836", "#504945", "#EBDBB2", "#A89984", "#665C54", "#FE8019"),
            // Everforest Dark Medium (everforest.vercel.app)
            ["Everforest"] = ("#272E33", "#1E2326", "#2E383C", "#414B50", "#D3C6AA", "#9DA9A0", "#4F5B58", "#A7C080"),
            // Tokyo Night — Night (tokyonight.nvim)
            ["Tokyo Night"] = ("#1A1B26", "#16161E", "#24283B", "#292E42", "#C0CAF5", "#9AA5CE", "#3B4261", "#7AA2F7"),
            // Rose Pine main dark (rosepinetheme.com)
            ["Rose Pine"] = ("#191724", "#16141F", "#1F1D2E", "#26233A", "#E0DEF4", "#908CAA", "#403D52", "#C4A7E7")
        };

    private static readonly Dictionary<string, Color> AccentColors = new(StringComparer.OrdinalIgnoreCase)
    {
        ["White"] = Color.Parse("#FFFFFF"),
        ["Blue"] = Color.Parse("#4F6BFF"),
        ["Purple"] = Color.Parse("#8B5CF6"),
        ["Pink"] = Color.Parse("#EC4899"),
        ["Orange"] = Color.Parse("#F97316"),
        ["Green"] = Color.Parse("#22C55E"),
        ["Teal"] = Color.Parse("#14B8A6"),
        ["Red"] = Color.Parse("#EF4444"),
        ["Graphite"] = Color.Parse("#6B7280")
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
        resources["SidebarBg"] = Brush(p.Side);
        resources["CardBg"] = WithAlpha(p.Card, 0.86);
        resources["InsetBg"] = WithAlpha(p.Inset, 0.78);
        resources["HeaderBg"] = WithAlpha(p.Side, 0.62);
        resources["TextPrimary"] = Brush(p.Text);
        resources["TextMuted"] = Brush(p.Muted);
        resources["BorderBrush"] = ColorBrush(p.Border);
        resources["EyebrowBrush"] = Brush(p.Eyebrow);
        resources["AccentBrush"] = new SolidColorBrush(accent);
        resources["AccentSoft"] = new SolidColorBrush(accent, 0.20);
        resources["SuccessBrush"] = Brush("#34D399");
        resources["WarningBrush"] = Brush("#FBBF24");
        resources["DangerBrush"] = Brush("#F87171");
        resources["NavActiveBg"] = new SolidColorBrush(accent, 0.32);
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
