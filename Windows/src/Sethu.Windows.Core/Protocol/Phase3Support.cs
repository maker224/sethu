using System.Globalization;
using System.Text.Json.Nodes;

namespace Sethu.Windows.Core.Protocol;

// MARK: - Continuity Camera & Wireless Mic (sethu.media.camera.*)

public sealed record CameraStreamConfig(string Resolution, int Fps, string Lens, bool AudioEnabled)
{
    public static readonly string[] ValidResolutions = { "1080p", "4k" };
    public static readonly string[] ValidLenses = { "wide", "ultraWide", "front" };

    public static CameraStreamConfig? TryCreate(string? resolution, int fps, string? lens, bool audioEnabled = true)
    {
        var res = (resolution ?? "").Trim().ToLowerInvariant();
        var cleanLens = (lens ?? "").Trim();
        if (!ValidResolutions.Contains(res)) return null;
        if (fps != 30 && fps != 60) return null;
        if (!ValidLenses.Contains(cleanLens)) return null;
        return new CameraStreamConfig(res, fps, cleanLens, audioEnabled);
    }

    public static CameraStreamConfig? TryParse(JsonObject? body)
    {
        if (body is null) return null;
        var resolution = body["resolution"]?.GetValue<string>();
        var fps = body["fps"]?.GetValue<int>() ?? 0;
        var lens = body["lens"]?.GetValue<string>();
        var audio = body["audioEnabled"]?.GetValue<bool>() ?? true;
        return TryCreate(resolution, fps, lens, audio);
    }

    public JsonObject ToJsonObject() => new()
    {
        ["resolution"] = Resolution,
        ["fps"] = Fps,
        ["lens"] = Lens,
        ["audioEnabled"] = AudioEnabled
    };

    public int BaseBitrateKbps => (Resolution, Fps) switch
    {
        ("1080p", 30) => 4000,
        ("1080p", 60) => 6000,
        ("4k", 30) => 14000,
        ("4k", 60) => 22000,
        _ => 4000
    };
}

public sealed record CameraControl(string Action, string? Lens, bool? Torch, bool? Pause, bool? Mute)
{
    public static CameraControl? SetTorch(bool on) => new("torch", null, on, null, null);
    public static CameraControl LensSwitch(string lens) =>
        CameraStreamConfig.ValidLenses.Contains(lens) ? new("lens", lens, null, null, null) : null;
    public static CameraControl SetPause(bool paused) => new("pause", null, null, paused, null);
    public static CameraControl SetMute(bool muted) => new("mute", null, null, null, muted);

    public static CameraControl? TryParse(JsonObject? body)
    {
        if (body is null) return null;
        var action = (body["action"]?.GetValue<string>() ?? "").Trim().ToLowerInvariant();
        var value = body["value"];
        try
        {
            switch (action)
            {
                case "torch":
                    if (value is null) return null;
                    return SetTorch(value.GetValue<bool>());
                case "lens":
                    var lens = value?.GetValue<string>() ?? "";
                    return LensSwitch(lens);
                case "pause":
                    if (value is null) return null;
                    return SetPause(value.GetValue<bool>());
                case "mute":
                case "audiomute":
                    if (value is null) return null;
                    return SetMute(value.GetValue<bool>());
                default: return null;
            }
        }
        catch { return null; }
    }

    public JsonObject ToJsonObject()
    {
        var body = new JsonObject { ["action"] = Action };
        switch (Action)
        {
            case "torch": body["value"] = Torch ?? false; break;
            case "lens": body["value"] = Lens ?? "wide"; break;
            case "pause": body["value"] = Pause ?? false; break;
            case "mute": body["value"] = Mute ?? false; break;
        }
        return body;
    }
}

public enum CameraStreamPhase { Idle, Negotiating, Streaming, Paused, Stopped, Failed }

public sealed class CameraStreamSession
{
    public CameraStreamPhase Phase { get; private set; } = CameraStreamPhase.Idle;
    public CameraStreamConfig? Config { get; private set; }
    public string Lens { get; private set; } = "wide";
    public bool TorchOn { get; private set; }
    public bool Paused { get; private set; }
    public bool Muted { get; private set; }
    public int TargetBitrateKbps { get; private set; }
    public int BitrateKbps { get; private set; }
    public double? LastAdaptedLatencyMs { get; private set; }
    public bool IsActive => Phase is CameraStreamPhase.Negotiating or CameraStreamPhase.Streaming or CameraStreamPhase.Paused;

    public bool Negotiate(CameraStreamConfig config)
    {
        if (Phase is not (CameraStreamPhase.Idle or CameraStreamPhase.Stopped or CameraStreamPhase.Failed)) return false;
        Config = config;
        Lens = config.Lens;
        TorchOn = false;
        Paused = false;
        Muted = !config.AudioEnabled;
        TargetBitrateKbps = config.BaseBitrateKbps;
        BitrateKbps = TargetBitrateKbps;
        LastAdaptedLatencyMs = null;
        Phase = CameraStreamPhase.Negotiating;
        return true;
    }

    public bool MarkStreaming()
    {
        if (Phase is not (CameraStreamPhase.Negotiating or CameraStreamPhase.Paused)) return false;
        Phase = CameraStreamPhase.Streaming;
        Paused = false;
        return true;
    }

    public bool Apply(CameraControl control)
    {
        if (!IsActive) return false;
        switch (control.Action)
        {
            case "torch": TorchOn = control.Torch ?? false; break;
            case "lens": if (control.Lens is not null) Lens = control.Lens; break;
            case "mute": Muted = control.Mute ?? false; break;
            case "pause":
                var shouldPause = control.Pause ?? false;
                if (shouldPause)
                {
                    if (Phase != CameraStreamPhase.Streaming) return false;
                    Phase = CameraStreamPhase.Paused;
                    Paused = true;
                }
                else
                {
                    if (Phase != CameraStreamPhase.Paused) return false;
                    Phase = CameraStreamPhase.Streaming;
                    Paused = false;
                }
                break;
            default: return false;
        }
        return true;
    }

    public int AdaptBitrate(double latencyMs)
    {
        if (Phase != CameraStreamPhase.Streaming || double.IsNaN(latencyMs) || double.IsInfinity(latencyMs)) return BitrateKbps;
        LastAdaptedLatencyMs = latencyMs;
        if (latencyMs > 250) BitrateKbps = Math.Max(500, BitrateKbps * 3 / 4);
        else if (latencyMs < 80 && BitrateKbps < TargetBitrateKbps)
            BitrateKbps = Math.Min(TargetBitrateKbps, BitrateKbps + Math.Max(100, TargetBitrateKbps / 10));
        return BitrateKbps;
    }

    public bool Teardown()
    {
        if (Phase is CameraStreamPhase.Idle or CameraStreamPhase.Stopped) return false;
        var wasActive = IsActive;
        Phase = CameraStreamPhase.Stopped;
        Paused = false;
        TorchOn = false;
        LastAdaptedLatencyMs = null;
        return wasActive;
    }

    public void HandleDisconnect() => Teardown();
}

// MARK: - Universal Cursor & Keyboard (sethu.input.seamless)

public enum SeamlessEdge { Off, Left, Right }

public enum SeamlessReleaseReason { Manual, FailsafeEscapeTriple, FailsafeCtrlAltEsc, EdgeDisabled, Disconnect }

public enum SeamlessHandoffActionKind { None, Captured, Released, ForwardedKey }

public sealed record SeamlessHandoffAction(SeamlessHandoffActionKind Kind, SeamlessReleaseReason? Reason = null)
{
    public static readonly SeamlessHandoffAction None = new(SeamlessHandoffActionKind.None);
    public static readonly SeamlessHandoffAction Captured = new(SeamlessHandoffActionKind.Captured);
    public static readonly SeamlessHandoffAction ForwardedKey = new(SeamlessHandoffActionKind.ForwardedKey);
    public static SeamlessHandoffAction Released(SeamlessReleaseReason reason) => new(SeamlessHandoffActionKind.Released, reason);
}

public sealed class SeamlessHandoffState
{
    public SeamlessEdge Edge { get; private set; }
    public double DwellMs { get; }
    public double EscapeWindowMs { get; }
    public bool Captured { get; private set; }
    private double? _edgeSinceMs;
    private readonly List<double> _escapeTimes = new();

    public SeamlessHandoffState(SeamlessEdge edge = SeamlessEdge.Off, double dwellMs = 350, double escapeWindowMs = 1500)
    {
        Edge = edge;
        DwellMs = Math.Max(1, dwellMs);
        EscapeWindowMs = Math.Max(100, escapeWindowMs);
    }

    public SeamlessHandoffAction UpdatePointer(double normalizedX, double normalizedY, double velocityX, double nowMs)
    {
        if (Edge == SeamlessEdge.Off || Captured) return SeamlessHandoffAction.None;
        var atEdge = Edge switch
        {
            SeamlessEdge.Left => normalizedX <= 0.008 && velocityX < -0.05,
            SeamlessEdge.Right => normalizedX >= 0.992 && velocityX > 0.05,
            _ => false
        };
        if (!atEdge) { _edgeSinceMs = null; return SeamlessHandoffAction.None; }
        _edgeSinceMs ??= nowMs;
        if (nowMs - _edgeSinceMs.Value >= DwellMs)
        {
            Captured = true;
            _edgeSinceMs = null;
            _escapeTimes.Clear();
            return SeamlessHandoffAction.Captured;
        }
        return SeamlessHandoffAction.None;
    }

    public SeamlessHandoffAction HandleKey(string key, bool ctrl = false, bool alt = false, double nowMs = 0)
    {
        var normalized = (key ?? "").Trim().ToLowerInvariant();
        var isEscape = normalized is "escape" or "esc";
        if (isEscape && ctrl && alt) return Captured ? Release(SeamlessReleaseReason.FailsafeCtrlAltEsc) : SeamlessHandoffAction.None;
        if (!Captured) return SeamlessHandoffAction.None;
        if (isEscape)
        {
            _escapeTimes.Add(nowMs);
            _escapeTimes.RemoveAll(t => nowMs - t > EscapeWindowMs);
            if (_escapeTimes.Count >= 3) return Release(SeamlessReleaseReason.FailsafeEscapeTriple);
            return SeamlessHandoffAction.ForwardedKey;
        }
        return SeamlessHandoffAction.ForwardedKey;
    }

    public SeamlessHandoffAction Release(SeamlessReleaseReason reason)
    {
        if (!Captured) return SeamlessHandoffAction.None;
        Captured = false;
        _edgeSinceMs = null;
        _escapeTimes.Clear();
        return SeamlessHandoffAction.Released(reason);
    }

    public SeamlessHandoffAction SetEdge(SeamlessEdge edge)
    {
        var wasCaptured = Captured;
        Edge = edge;
        _edgeSinceMs = null;
        if (edge == SeamlessEdge.Off && wasCaptured)
        {
            Captured = false;
            _escapeTimes.Clear();
            return SeamlessHandoffAction.Released(SeamlessReleaseReason.EdgeDisabled);
        }
        return SeamlessHandoffAction.None;
    }
}

public sealed record SeamlessPointerEvent(double Dx, double Dy, double Scroll, int Buttons)
{
    private static bool ReadNumber(JsonNode? node, out double value)
    {
        value = 0;
        if (node is null) return true;
        return double.TryParse(node.ToJsonString(), NumberStyles.Float, CultureInfo.InvariantCulture, out value);
    }

    public static SeamlessPointerEvent? TryParse(JsonObject? body)
    {
        if (body is null) return null;
        if (!ReadNumber(body["dx"], out var dx) || !ReadNumber(body["dy"], out var dy) ||
            !ReadNumber(body["scroll"], out var scroll)) return null;
        var buttons = 0;
        if (body["buttons"] is not null &&
            !int.TryParse(body["buttons"]!.ToJsonString(), NumberStyles.Integer, CultureInfo.InvariantCulture, out buttons)) return null;
        if (!double.IsFinite(dx) || !double.IsFinite(dy) || !double.IsFinite(scroll)) return null;
        if (Math.Abs(dx) > 10_000 || Math.Abs(dy) > 10_000 || Math.Abs(scroll) > 10_000) return null;
        if (buttons is < 0 or > 7) return null;
        return new SeamlessPointerEvent(dx, dy, scroll, buttons);
    }

    public JsonObject ToJsonObject() => new()
    {
        ["dx"] = Dx, ["dy"] = Dy, ["scroll"] = Scroll, ["buttons"] = Buttons
    };
}

public sealed record SeamlessKeyEvent(string Key, string? Text, string Modifiers, string Action)
{
    public static SeamlessKeyEvent? TryParse(JsonObject? body)
    {
        if (body is null) return null;
        try
        {
            var key = (body["key"]?.GetValue<string>() ?? "").Trim();
            var text = body["text"]?.GetValue<string>();
            var modifiers = (body["modifiers"]?.GetValue<string>() ?? "").ToLowerInvariant();
            var action = (body["action"]?.GetValue<string>() ?? "tap").ToLowerInvariant();
            if (key.Length is < 1 or > 32) return null;
            if (action is not ("down" or "up" or "tap")) return null;
            if (modifiers.Length > 32) return null;
            if (text is not null && text.Length > 200) return null;
            return new SeamlessKeyEvent(key, string.IsNullOrEmpty(text) ? null : text, modifiers, action);
        }
        catch { return null; }
    }

    public JsonObject ToJsonObject()
    {
        var body = new JsonObject { ["key"] = Key, ["modifiers"] = Modifiers, ["action"] = Action };
        if (!string.IsNullOrEmpty(Text)) body["text"] = Text;
        return body;
    }
}

// MARK: - BLE Proximity Hysteresis (sethu.proximity.*)

public sealed record ProximityConfig(
    double WindowMs = 8000,
    double NearThresholdDbm = -65,
    double FarThresholdDbm = -85,
    double NearHoldMs = 2000,
    double FarHoldMs = 6000,
    int MinSamples = 3)
{
    public double WindowMs { get; init; } = Math.Max(1000, WindowMs);
    public double NearThresholdDbm { get; init; } = Math.Min(-1, NearThresholdDbm);
    public double FarThresholdDbm { get; init; } = Math.Min(Math.Min(-1, NearThresholdDbm) - 1, FarThresholdDbm);
    public double NearHoldMs { get; init; } = Math.Max(1, NearHoldMs);
    public double FarHoldMs { get; init; } = Math.Max(1, FarHoldMs);
    public int MinSamples { get; init; } = Math.Max(1, MinSamples);
}

public enum ProximityState { Unknown, Near, Far }
public enum ProximityAction { None, Lock, Wake }

public sealed class ProximityMonitor
{
    public ProximityConfig Config { get; }
    public ProximityState State { get; private set; } = ProximityState.Unknown;
    public double? RollingAverageDbm { get; private set; }
    public int SampleCount { get; private set; }

    private readonly List<double> _sampleTimes = new();
    private readonly List<double> _sampleValues = new();
    private double? _nearSinceMs;
    private double? _farSinceMs;

    public ProximityMonitor(ProximityConfig? config = null) { Config = config ?? new ProximityConfig(); }

    public ProximityAction Ingest(double rssiDbm, double nowMs)
    {
        if (!double.IsFinite(rssiDbm) || rssiDbm > 0 || rssiDbm < -127) return ProximityAction.None;
        _sampleTimes.Add(nowMs);
        _sampleValues.Add(rssiDbm);
        while (_sampleTimes.Count > 0 && nowMs - _sampleTimes[0] > Config.WindowMs)
        {
            _sampleTimes.RemoveAt(0);
            _sampleValues.RemoveAt(0);
        }
        while (_sampleTimes.Count > 240)
        {
            _sampleTimes.RemoveAt(0);
            _sampleValues.RemoveAt(0);
        }
        SampleCount++;
        var average = _sampleValues.Average();
        RollingAverageDbm = average;

        if (average >= Config.NearThresholdDbm)
        {
            _nearSinceMs ??= nowMs;
            _farSinceMs = null;
        }
        else if (average <= Config.FarThresholdDbm)
        {
            _farSinceMs ??= nowMs;
            _nearSinceMs = null;
        }
        else
        {
            _nearSinceMs = null;
            _farSinceMs = null;
        }

        if (_nearSinceMs is { } nearSince && nowMs - nearSince >= Config.NearHoldMs && State != ProximityState.Near)
        {
            if (_sampleTimes.Count < Config.MinSamples) return ProximityAction.None;
            var previous = State;
            State = ProximityState.Near;
            _farSinceMs = null;
            return previous == ProximityState.Far ? ProximityAction.Wake : ProximityAction.None;
        }
        if (_farSinceMs is { } farSince && nowMs - farSince >= Config.FarHoldMs && State != ProximityState.Far)
        {
            if (_sampleTimes.Count < Config.MinSamples) return ProximityAction.None;
            var previous = State;
            State = ProximityState.Far;
            _nearSinceMs = null;
            return previous == ProximityState.Near ? ProximityAction.Lock : ProximityAction.None;
        }
        return ProximityAction.None;
    }

    public void Reset()
    {
        State = ProximityState.Unknown;
        RollingAverageDbm = null;
        SampleCount = 0;
        _sampleTimes.Clear();
        _sampleValues.Clear();
        _nearSinceMs = null;
        _farSinceMs = null;
    }
}

// MARK: - Wireless Audio Bridge (sethu.audio.bridge)

public enum AudioBridgeMode { PhoneToDesktop, DesktopToPhone }
public enum AudioBridgePhase { Idle, Offering, Streaming, Paused, Stopped, Failed }

public sealed record AudioBridgeControl(string Action, AudioBridgeMode? Mode, double? Volume)
{
    public static AudioBridgeControl Offer(AudioBridgeMode mode) => new("offer", mode, null);
    public static AudioBridgeControl Start() => new("start", null, null);
    public static AudioBridgeControl Stop() => new("stop", null, null);
    public static AudioBridgeControl Pause() => new("pause", null, null);
    public static AudioBridgeControl SetVolume(double volume) => new("volume", null, volume);

    public static string ModeString(AudioBridgeMode mode) =>
        mode == AudioBridgeMode.PhoneToDesktop ? "phone-to-desktop" : "desktop-to-phone";

    public static AudioBridgeMode? ParseMode(string? raw) => (raw ?? "").Trim().ToLowerInvariant() switch
    {
        "phone-to-desktop" or "phone_to_desktop" or "phone" => AudioBridgeMode.PhoneToDesktop,
        "desktop-to-phone" or "desktop_to_phone" or "desktop" => AudioBridgeMode.DesktopToPhone,
        _ => null
    };

    public static AudioBridgeControl? TryParse(JsonObject? body)
    {
        if (body is null) return null;
        var action = (body["action"]?.GetValue<string>() ?? "").Trim().ToLowerInvariant();
        try
        {
            switch (action)
            {
                case "offer":
                    var mode = ParseMode(body["mode"]?.GetValue<string>());
                    return mode is null ? null : Offer(mode.Value);
                case "start": return Start();
                case "stop": return Stop();
                case "pause": return Pause();
                case "volume":
                    var volume = body["volume"]?.GetValue<double>() ?? double.NaN;
                    if (!double.IsFinite(volume)) return null;
                    return SetVolume(Math.Clamp(volume, 0, 1));
                default: return null;
            }
        }
        catch { return null; }
    }

    public JsonObject ToJsonObject()
    {
        var body = new JsonObject { ["action"] = Action };
        if (Mode is not null) body["mode"] = ModeString(Mode.Value);
        if (Volume is not null) body["volume"] = Math.Clamp(Volume.Value, 0, 1);
        return body;
    }
}

public sealed class AudioBridgeSession
{
    public AudioBridgePhase Phase { get; private set; } = AudioBridgePhase.Idle;
    public AudioBridgeMode? Mode { get; private set; }
    public double Volume { get; private set; } = 0.7;
    public double? LatencyMs { get; private set; }

    public bool Offer(AudioBridgeMode mode)
    {
        if (Phase is not (AudioBridgePhase.Idle or AudioBridgePhase.Stopped or AudioBridgePhase.Failed)) return false;
        Mode = mode;
        LatencyMs = null;
        Phase = AudioBridgePhase.Offering;
        return true;
    }

    public bool Start()
    {
        if (Phase is not (AudioBridgePhase.Offering or AudioBridgePhase.Paused)) return false;
        Phase = AudioBridgePhase.Streaming;
        return true;
    }

    public bool Pause()
    {
        if (Phase != AudioBridgePhase.Streaming) return false;
        Phase = AudioBridgePhase.Paused;
        return true;
    }

    public double SetVolume(double value)
    {
        if (!double.IsFinite(value)) return Volume;
        Volume = Math.Clamp(value, 0, 1);
        return Volume;
    }

    public void SetLatency(double ms)
    {
        if (!double.IsFinite(ms) || ms < 0) return;
        LatencyMs = ms;
    }

    public bool Stop()
    {
        if (Phase is AudioBridgePhase.Idle or AudioBridgePhase.Stopped) return false;
        Phase = AudioBridgePhase.Stopped;
        LatencyMs = null;
        return true;
    }

    public void Fail()
    {
        if (Phase is AudioBridgePhase.Idle or AudioBridgePhase.Stopped) return;
        Phase = AudioBridgePhase.Failed;
        LatencyMs = null;
    }
}
