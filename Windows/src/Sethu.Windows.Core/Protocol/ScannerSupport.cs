using System.Text.Json.Nodes;

namespace Sethu.Windows.Core.Protocol;

public sealed record ScanRequest(string ScanId, string TargetFormat, bool EnableOcr)
{
    public static bool IsValidScanId(string? value) =>
        !string.IsNullOrEmpty(value) && value.Length is >= 1 and <= 80 &&
        value.All(c => char.IsAsciiLetterOrDigit(c) || c == '-' || c == '_');

    public static ScanRequest? TryCreate(string? scanId, string targetFormat = "pdf", bool enableOcr = true)
    {
        var id = (scanId ?? "").Trim();
        var format = (targetFormat ?? "pdf").Trim().ToLowerInvariant();
        if (!IsValidScanId(id)) return null;
        if (format is not ("pdf" or "png")) return null;
        return new ScanRequest(id, format, enableOcr);
    }

    public static ScanRequest? TryParse(JsonObject? body)
    {
        if (body is null) return null;
        var id = body["scanId"]?.GetValue<string>();
        var format = body["targetFormat"]?.GetValue<string>() ?? "pdf";
        var enableOcr = body["enableOcr"]?.GetValue<bool>() ?? true;
        return TryCreate(id, format, enableOcr);
    }

    public JsonObject ToJsonObject() => new()
    {
        ["scanId"] = ScanId,
        ["targetFormat"] = TargetFormat,
        ["enableOcr"] = EnableOcr
    };
}

public sealed record ScanStatus(string ScanId, string Status, string? Message)
{
    public static readonly string[] ValidStatuses = { "scanning", "processing", "cancelled", "failed", "completed" };

    public static ScanStatus? TryParse(JsonObject? body)
    {
        if (body is null) return null;
        var id = (body["scanId"]?.GetValue<string>() ?? "").Trim();
        var status = (body["status"]?.GetValue<string>() ?? "").Trim().ToLowerInvariant();
        if (!ScanRequest.IsValidScanId(id) || !ValidStatuses.Contains(status, StringComparer.Ordinal)) return null;
        var message = (body["message"]?.GetValue<string>() ?? "").Trim();
        if (message.Length > 200) message = message[..200];
        return new ScanStatus(id, status, message.Length == 0 ? null : message);
    }

    public JsonObject ToJsonObject()
    {
        var body = new JsonObject { ["scanId"] = ScanId, ["status"] = Status };
        if (!string.IsNullOrEmpty(Message)) body["message"] = Message;
        return body;
    }
}

/// <summary>Lifecycle of one desktop-triggered phone scan.</summary>
public sealed class ScanProgress
{
    public enum ScanPhase { Requested, Scanning, Processing, Completed, Cancelled, Failed }
    public string ScanId { get; }
    public ScanPhase Phase { get; private set; } = ScanPhase.Requested;
    public string? Message { get; private set; }
    public bool IsTerminal => Phase is ScanPhase.Completed or ScanPhase.Cancelled or ScanPhase.Failed;

    private ScanProgress(string scanId) { ScanId = scanId; }

    public static ScanProgress? TryCreate(string? scanId) =>
        ScanRequest.IsValidScanId(scanId?.Trim()) ? new ScanProgress(scanId!.Trim()) : null;

    public void Transition(ScanPhase phase, string? message = null)
    {
        if (phase == Phase) return;
        var allowed = (Phase, phase) switch
        {
            (ScanPhase.Requested, ScanPhase.Scanning or ScanPhase.Cancelled or ScanPhase.Failed) => true,
            (ScanPhase.Scanning, ScanPhase.Processing or ScanPhase.Cancelled or ScanPhase.Failed) => true,
            (ScanPhase.Processing, ScanPhase.Completed or ScanPhase.Cancelled or ScanPhase.Failed) => true,
            _ => false
        };
        if (!allowed) return;
        Phase = phase;
        var clean = (message ?? "").Trim();
        Message = clean.Length == 0 ? null : clean.Length > 200 ? clean[..200] : clean;
    }

    public bool Apply(ScanStatus status)
    {
        switch (status.Status)
        {
            case "scanning": Transition(ScanPhase.Scanning, status.Message); break;
            case "processing": Transition(ScanPhase.Processing, status.Message); break;
            case "cancelled": Transition(ScanPhase.Cancelled, status.Message); break;
            case "failed": Transition(ScanPhase.Failed, status.Message); break;
            case "completed": Transition(ScanPhase.Completed, status.Message); break;
            default: return false;
        }
        return true;
    }
}
