using System.Security.Cryptography;
using System.Text.Json.Nodes;
using Sethu.Windows.Core.Protocol;
using Xunit;

namespace Sethu.Windows.Core.Tests;

public sealed class Phase3ContinuityTests
{
    [Fact]
    public void CameraNegotiationControlsAdaptationAndCleanTeardown()
    {
        var config = CameraStreamConfig.TryCreate("1080p", 30, "wide", true);
        Assert.NotNull(config);
        Assert.Equal(4000, config!.BaseBitrateKbps);
        Assert.Equal(22000, CameraStreamConfig.TryCreate("4k", 60, "front", false)!.BaseBitrateKbps);
        Assert.Null(CameraStreamConfig.TryCreate("720p", 30, "wide"));
        Assert.Null(CameraStreamConfig.TryCreate("1080p", 24, "wide"));
        Assert.Null(CameraStreamConfig.TryCreate("1080p", 30, "macro"));
        Assert.Null(CameraStreamConfig.TryParse(new JsonObject()));
        var parsed = CameraStreamConfig.TryParse(new JsonObject
        {
            ["resolution"] = "4k", ["fps"] = 60, ["lens"] = "ultraWide", ["audioEnabled"] = false
        });
        Assert.Equal("4k", parsed!.Resolution);
        Assert.False(parsed.AudioEnabled);
        Assert.Equal("ultraWide", parsed.ToJsonObject()["lens"]!.GetValue<string>());

        var session = new CameraStreamSession();
        Assert.Equal(CameraStreamPhase.Idle, session.Phase);
        Assert.False(session.Apply(CameraControl.SetTorch(true)!));
        Assert.True(session.Negotiate(config));
        Assert.Equal(CameraStreamPhase.Negotiating, session.Phase);
        Assert.False(session.Negotiate(config));
        Assert.True(session.MarkStreaming());
        Assert.Equal(CameraStreamPhase.Streaming, session.Phase);
        Assert.True(session.Apply(CameraControl.SetTorch(true)!));
        Assert.True(session.TorchOn);
        Assert.True(session.Apply(CameraControl.LensSwitch("ultraWide")!));
        Assert.Equal("ultraWide", session.Lens);
        Assert.True(session.Apply(CameraControl.SetMute(true)!));
        Assert.True(session.Muted);
        Assert.True(session.Apply(CameraControl.SetPause(true)!));
        Assert.Equal(CameraStreamPhase.Paused, session.Phase);
        Assert.False(session.Apply(CameraControl.SetPause(true)!));
        Assert.True(session.Apply(CameraControl.SetPause(false)!));
        Assert.Equal(CameraStreamPhase.Streaming, session.Phase);

        Assert.Null(CameraControl.TryParse(new JsonObject { ["action"] = "torch" }));
        Assert.Null(CameraControl.TryParse(new JsonObject { ["action"] = "lens", ["value"] = "macro" }));
        Assert.Null(CameraControl.TryParse(new JsonObject { ["action"] = "zoom", ["value"] = true }));
        var mute = CameraControl.TryParse(new JsonObject { ["action"] = "mute", ["value"] = true });
        Assert.Equal("mute", mute!.Action);
        Assert.True(mute.Mute);
        Assert.Equal("front", CameraControl.LensSwitch("front")!.ToJsonObject()["value"]!.GetValue<string>());

        Assert.Equal(3000, session.AdaptBitrate(320));
        Assert.Equal(3400, session.AdaptBitrate(40));
        for (var i = 0; i < 20; i++) session.AdaptBitrate(20);
        Assert.Equal(4000, session.BitrateKbps);
        for (var i = 0; i < 30; i++) session.AdaptBitrate(500);
        Assert.Equal(500, session.BitrateKbps);

        Assert.True(session.Teardown());
        Assert.Equal(CameraStreamPhase.Stopped, session.Phase);
        Assert.False(session.TorchOn);
        Assert.False(session.Apply(CameraControl.SetTorch(true)!));
        Assert.True(session.Negotiate(config));
        Assert.True(session.MarkStreaming());
        session.HandleDisconnect();
        Assert.Equal(CameraStreamPhase.Stopped, session.Phase);
        Assert.False(session.MarkStreaming());
    }

    [Fact]
    public void SeamlessHandoffDwellAndFailsafeRelease()
    {
        var state = new SeamlessHandoffState(SeamlessEdge.Right, dwellMs: 350);
        Assert.Equal(SeamlessHandoffActionKind.None, state.UpdatePointer(0.5, 0.5, 0.8, 0).Kind);
        Assert.Equal(SeamlessHandoffActionKind.None, state.UpdatePointer(1.0, 0.5, -0.5, 0).Kind);
        Assert.Equal(SeamlessHandoffActionKind.None, state.UpdatePointer(1.0, 0.5, 0.5, 100).Kind);
        Assert.Equal(SeamlessHandoffActionKind.None, state.UpdatePointer(1.0, 0.5, 0.5, 449).Kind);
        Assert.False(state.Captured);
        Assert.Equal(SeamlessHandoffActionKind.Captured, state.UpdatePointer(1.0, 0.5, 0.5, 450).Kind);
        Assert.True(state.Captured);

        var left = new SeamlessHandoffState(SeamlessEdge.Left, dwellMs: 300);
        Assert.Equal(SeamlessHandoffActionKind.None, left.UpdatePointer(0.0, 0.5, -0.4, 10).Kind);
        Assert.Equal(SeamlessHandoffActionKind.None, left.UpdatePointer(0.0, 0.5, 0.0, 500).Kind);
        Assert.Equal(SeamlessHandoffActionKind.None, left.UpdatePointer(0.0, 0.5, -0.4, 600).Kind);
        Assert.Equal(SeamlessHandoffActionKind.Captured, left.UpdatePointer(0.0, 0.5, -0.4, 900).Kind);

        var off = new SeamlessHandoffState(SeamlessEdge.Off);
        Assert.Equal(SeamlessHandoffActionKind.None, off.UpdatePointer(1.0, 0.5, 2, 0).Kind);
        Assert.Equal(SeamlessHandoffActionKind.None, off.UpdatePointer(1.0, 0.5, 2, 5000).Kind);
        Assert.False(off.Captured);
    }

    [Fact]
    public void SeamlessFailsafeAndEventValidation()
    {
        var state = new SeamlessHandoffState(SeamlessEdge.Right, dwellMs: 300);
        state.UpdatePointer(1.0, 0.5, 1, 0);
        Assert.Equal(SeamlessHandoffActionKind.Captured, state.UpdatePointer(1.0, 0.5, 1, 300).Kind);
        Assert.Equal(SeamlessHandoffActionKind.ForwardedKey, state.HandleKey("a", nowMs: 400).Kind);
        Assert.Equal(SeamlessHandoffActionKind.ForwardedKey, state.HandleKey("escape", nowMs: 500).Kind);
        Assert.Equal(SeamlessHandoffActionKind.ForwardedKey, state.HandleKey("escape", nowMs: 700).Kind);
        Assert.True(state.Captured);
        var released = state.HandleKey("escape", nowMs: 900);
        Assert.Equal(SeamlessHandoffActionKind.Released, released.Kind);
        Assert.Equal(SeamlessReleaseReason.FailsafeEscapeTriple, released.Reason);
        Assert.False(state.Captured);

        state.UpdatePointer(1.0, 0.5, 1, 0);
        state.UpdatePointer(1.0, 0.5, 1, 300);
        Assert.Equal(SeamlessHandoffActionKind.ForwardedKey, state.HandleKey("escape", nowMs: 1000).Kind);
        Assert.Equal(SeamlessHandoffActionKind.ForwardedKey, state.HandleKey("escape", nowMs: 3000).Kind);
        Assert.Equal(SeamlessHandoffActionKind.ForwardedKey, state.HandleKey("escape", nowMs: 5000).Kind);
        Assert.True(state.Captured);
        var ctrlAlt = state.HandleKey("escape", ctrl: true, alt: true, nowMs: 5100);
        Assert.Equal(SeamlessReleaseReason.FailsafeCtrlAltEsc, ctrlAlt.Reason);

        state.UpdatePointer(1.0, 0.5, 1, 0);
        state.UpdatePointer(1.0, 0.5, 1, 300);
        var disabled = state.SetEdge(SeamlessEdge.Off);
        Assert.Equal(SeamlessReleaseReason.EdgeDisabled, disabled.Reason);
        Assert.False(state.Captured);

        state.SetEdge(SeamlessEdge.Left);
        state.UpdatePointer(0.0, 0.5, -1, 0);
        state.UpdatePointer(0.0, 0.5, -1, 400);
        Assert.Equal(SeamlessReleaseReason.Disconnect, state.Release(SeamlessReleaseReason.Disconnect).Reason);
        Assert.Equal(SeamlessHandoffActionKind.None, state.Release(SeamlessReleaseReason.Manual).Kind);

        var pointer = SeamlessPointerEvent.TryParse(new JsonObject { ["dx"] = 12.5, ["dy"] = -3, ["scroll"] = 1, ["buttons"] = 2 });
        Assert.NotNull(pointer);
        Assert.Equal(pointer, SeamlessPointerEvent.TryParse(pointer!.ToJsonObject()));
        Assert.Null(SeamlessPointerEvent.TryParse(new JsonObject { ["dx"] = 20000, ["dy"] = 0 }));
        Assert.Null(SeamlessPointerEvent.TryParse(new JsonObject { ["dx"] = 0, ["dy"] = 0, ["buttons"] = 8 }));
        Assert.Null(SeamlessPointerEvent.TryParse(new JsonObject { ["dx"] = 0, ["dy"] = 0, ["scroll"] = 20000 }));
        var key = SeamlessKeyEvent.TryParse(new JsonObject { ["key"] = "Enter", ["text"] = "hello", ["modifiers"] = "Shift" });
        Assert.Equal("shift", key!.Modifiers);
        Assert.Equal(key, SeamlessKeyEvent.TryParse(key.ToJsonObject()));
        Assert.Null(SeamlessKeyEvent.TryParse(new JsonObject { ["key"] = "" }));
        Assert.Null(SeamlessKeyEvent.TryParse(new JsonObject { ["key"] = "a", ["action"] = "press" }));
        Assert.Null(SeamlessKeyEvent.TryParse(new JsonObject { ["key"] = "a", ["text"] = new string('x', 201) }));
    }

    [Fact]
    public void ProximityHysteresisIgnoresSpikeAndLocksOnlySustainedFarThenWakes()
    {
        var monitor = new ProximityMonitor(new ProximityConfig(8000, -65, -85, 2000, 6000, 3));
        for (var t = 0; t <= 6; t++) Assert.Equal(ProximityAction.None, monitor.Ingest(-55, t * 1000));
        Assert.Equal(ProximityState.Near, monitor.State);

        Assert.Equal(ProximityAction.None, monitor.Ingest(-100, 7000));
        Assert.Equal(ProximityState.Near, monitor.State);
        Assert.True(monitor.RollingAverageDbm > -65);

        int? lockAt = null;
        for (var t = 8; t <= 24; t++)
        {
            var action = monitor.Ingest(-100, t * 1000);
            if (action == ProximityAction.Lock && lockAt is null) lockAt = t;
        }
        Assert.NotNull(lockAt);
        Assert.Equal(ProximityState.Far, monitor.State);
        Assert.True(lockAt >= 12);

        int? wakeAt = null;
        for (var t = 25; t <= 45; t++)
        {
            var action = monitor.Ingest(-55, t * 1000);
            if (action == ProximityAction.Wake && wakeAt is null) wakeAt = t;
        }
        Assert.NotNull(wakeAt);
        Assert.Equal(ProximityState.Near, monitor.State);
        Assert.True(wakeAt > 25);

        Assert.Equal(ProximityAction.None, monitor.Ingest(10, 50_000));
        Assert.Equal(ProximityAction.None, monitor.Ingest(-200, 51_000));
        Assert.Equal(ProximityAction.None, monitor.Ingest(double.NaN, 52_000));
        monitor.Reset();
        Assert.Equal(ProximityState.Unknown, monitor.State);
        Assert.Null(monitor.RollingAverageDbm);
        Assert.Equal(0, monitor.SampleCount);
    }

    [Fact]
    public void AudioBridgeStateTransitionsControlsAndStop()
    {
        var session = new AudioBridgeSession();
        Assert.Equal(AudioBridgePhase.Idle, session.Phase);
        Assert.False(session.Start());
        Assert.False(session.Stop());
        Assert.True(session.Offer(AudioBridgeMode.DesktopToPhone));
        Assert.Equal(AudioBridgePhase.Offering, session.Phase);
        Assert.True(session.Start());
        Assert.Equal(AudioBridgePhase.Streaming, session.Phase);
        session.SetLatency(42.5);
        Assert.Equal(42.5, session.LatencyMs);
        Assert.Equal(1.0, session.SetVolume(1.5));
        Assert.Equal(0.0, session.SetVolume(-0.2));
        Assert.Equal(0.65, session.SetVolume(0.65));
        Assert.True(session.Pause());
        Assert.Equal(AudioBridgePhase.Paused, session.Phase);
        Assert.True(session.Start());
        Assert.True(session.Stop());
        Assert.Equal(AudioBridgePhase.Stopped, session.Phase);
        Assert.Null(session.LatencyMs);
        Assert.False(session.Start());
        Assert.True(session.Offer(AudioBridgeMode.PhoneToDesktop));
        Assert.True(session.Start());
        session.Fail();
        Assert.Equal(AudioBridgePhase.Failed, session.Phase);
        Assert.True(session.Offer(AudioBridgeMode.PhoneToDesktop));

        Assert.Equal(AudioBridgeMode.PhoneToDesktop, AudioBridgeControl.ParseMode("Phone-To-Desktop"));
        Assert.Null(AudioBridgeControl.ParseMode("bluetooth"));
        Assert.Null(AudioBridgeControl.TryParse(new JsonObject { ["action"] = "offer", ["mode"] = "bluetooth" }));
        Assert.Null(AudioBridgeControl.TryParse(new JsonObject { ["action"] = "volume" }));
        Assert.Equal(1.0, AudioBridgeControl.TryParse(new JsonObject { ["action"] = "volume", ["volume"] = 1.7 })!.Volume);
        Assert.Equal("offer", AudioBridgeControl.TryParse(new JsonObject { ["action"] = "offer", ["mode"] = "desktop-to-phone" })!.Action);
        Assert.Equal("stop", AudioBridgeControl.Stop().Action);
    }

    [Fact]
    public void Phase3CapabilitiesAreAdvertised()
    {
        var required = new[]
        {
            SethuConstants.MediaCameraCapability, SethuConstants.MediaCameraStart, SethuConstants.MediaCameraControl,
            SethuConstants.MediaCameraStop, SethuConstants.MediaCameraFrame, SethuConstants.MediaCameraStatus,
            SethuConstants.SeamlessInputCapability, SethuConstants.InputPointer, SethuConstants.InputKey,
            SethuConstants.InputControl, SethuConstants.ProximityCapability, SethuConstants.ProximityRssi,
            SethuConstants.ProximityEnable, SethuConstants.AudioBridgeCapability, SethuConstants.AudioBridgeControl,
            SethuConstants.AudioBridgeState
        };
        foreach (var capability in required)
        {
            Assert.Contains(capability, SethuPacketTypes.IncomingCapabilities);
            Assert.Contains(capability, SethuPacketTypes.OutgoingCapabilities);
            Assert.Contains(capability, SethuProtocolV1.AllCapabilities);
            Assert.True(NetworkPacket.IsValidType(capability));
        }
        Assert.Equal(SethuProtocolV1.AllCapabilities.Count, SethuProtocolV1.AllCapabilities.Distinct().Count());
    }
}

public sealed class AuditCriticalPathTests
{
    [Fact]
    public async Task WindowsUpdaterSha256DigestVerificationFailsClosed()
    {
        var path = Path.Combine(Path.GetTempPath(), "sethu-audit-" + Guid.NewGuid().ToString("N"));
        await File.WriteAllTextAsync(path, "abc");
        try
        {
            const string shaABC = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad";
            Assert.Equal(shaABC, await WindowsUpdateIntegrity.ComputeSha256HexAsync(path));
            Assert.True(WindowsUpdateIntegrity.Sha256DigestEquals("sha256:" + shaABC, shaABC));
            Assert.True(WindowsUpdateIntegrity.Sha256DigestEquals("SHA256:" + shaABC.ToUpperInvariant(), shaABC.ToUpperInvariant()));
            Assert.False(WindowsUpdateIntegrity.Sha256DigestEquals("sha256:" + new string('0', 64), shaABC));
            Assert.False(WindowsUpdateIntegrity.Sha256DigestEquals("sha256:abcd", shaABC));
            Assert.False(WindowsUpdateIntegrity.Sha256DigestEquals("md5:" + shaABC, shaABC));
            Assert.False(WindowsUpdateIntegrity.Sha256DigestEquals("sha256:" + new string('z', 64), shaABC));
            Assert.False(WindowsUpdateIntegrity.Sha256DigestEquals(null, shaABC));
            Assert.False(WindowsUpdateIntegrity.Sha256DigestEquals("", shaABC));
            Assert.False(WindowsUpdateIntegrity.Sha256DigestEquals("sha256:" + shaABC, null));
        }
        finally { try { File.Delete(path); } catch { } }
    }
}
