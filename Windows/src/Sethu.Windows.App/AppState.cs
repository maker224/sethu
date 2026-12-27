using System.Text.Json;
using System.Text.Json.Nodes;
using Avalonia;
using Avalonia.Media;

namespace Sethu.Windows;

public sealed class UserPreferences
{
    public string Theme { get; set; } = "Glass";
    public string Accent { get; set; } = "Blue";

    public static readonly string[] Themes =
    {
        "System", "Light", "Dark", "Glass", "Midnight", "Ocean", "Sunset", "Forest", "Aurora", "Rose"
    };

    public static readonly string[] Accents =
    {
        "Blue", "Purple", "Pink", "Orange", "Green", "Teal", "Red", "Graphite"
    };

    public static UserPreferences Load(string path)
    {
        try
        {
            if (File.Exists(path))
            {
                var node = JsonNode.Parse(File.ReadAllText(path))?.AsObject();
                if (node is not null)
                {
                    var theme = node["theme"]?.GetValue<string>() ?? "Glass";
                    var accent = node["accent"]?.GetValue<string>() ?? "Blue";
                    return new UserPreferences
                    {
                        Theme = Themes.Contains(theme) ? theme : "Glass",
                        Accent = Accents.Contains(accent) ? accent : "Blue"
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
            File.WriteAllText(path, new JsonObject { ["theme"] = Theme, ["accent"] = Accent }
                .ToJsonString(new JsonSerializerOptions { WriteIndented = true }));
        }
        catch { }
    }
}

public static class ThemeManager
{
    private static readonly Dictionary<string, (string Win, string Side, string Card, string Inset, string Text, string Muted, string Border, string Eyebrow)> Palettes =
        new(StringComparer.OrdinalIgnoreCase)
        {
            ["System"] = ("#0E1328", "#1A2045", "#1A2245", "#131A34", "#F5F7FF", "#9CA9CC", "#55679BD6", "#8EA3D6"),
            ["Light"] = ("#F2F6FF", "#FFFFFF", "#FFFFFF", "#EEF3FF", "#17203A", "#60708F", "#D4DEF2", "#66789B"),
            ["Dark"] = ("#0B0E17", "#121724", "#171D2D", "#0F1420", "#F2F4FA", "#929DB5", "#343E57", "#8B99B8"),
            ["Glass"] = ("#1B2048", "#301F5C", "#1F2752", "#171D3B", "#F6F6FF", "#B3BEE0", "#66A5B5F5", "#A7B6E8"),
            ["Midnight"] = ("#060A19", "#0C1430", "#101B3D", "#0A1128", "#EEF3FF", "#8EA0CA", "#2A3B6B", "#778BC2"),
            ["Ocean"] = ("#07222F", "#0D3443", "#0E3E50", "#0A2D3B", "#EDF9FF", "#9AC3D2", "#2E6376", "#82BBCB"),
            ["Sunset"] = ("#241326", "#3A1B38", "#48233F", "#31182F", "#FFF3F6", "#D8B3C7", "#7B4666", "#E2A8C4"),
            ["Forest"] = ("#0A1F18", "#123327", "#174234", "#0F2B21", "#EEFBF4", "#A7CBB9", "#2F6754", "#8AD0AD"),
            ["Aurora"] = ("#0E1A2C", "#182B45", "#1D3554", "#14253D", "#F0F8FF", "#A7BED7", "#3A6087", "#8FD0E8"),
            ["Rose"] = ("#24131D", "#382033", "#4A2742", "#2F1A2A", "#FFF2F8", "#DAB1C8", "#7B4267", "#ECA9CA")
        };

    private static readonly Dictionary<string, Color> AccentColors = new(StringComparer.OrdinalIgnoreCase)
    {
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
        AccentColors.TryGetValue(accent, out var color) ? color : AccentColors["Blue"];

    public static void Apply(Application app, UserPreferences prefs)
    {
        var p = Palettes.TryGetValue(prefs.Theme, out var palette) ? palette : Palettes["Glass"];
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
