using System.Text.Json.Nodes;
using Sethu.Windows.Core.Protocol;
using Xunit;

namespace Sethu.Windows.Core.Tests;

public class ProtocolTests
{
    [Fact]
    public void PacketRoundTripPreservesUnknownTopLevelAndBodyFields()
    {
        var body = new JsonObject
        {
            ["deviceId"] = "a1a51ca4f8aa451cbc4dcd00fbabbfb4",
            ["futureField"] = new JsonObject { ["nested"] = 7 }
        };
        var extra = new JsonObject { ["futureTop"] = true };
        var packet = new NetworkPacket(SethuConstants.Identity, body, id: 42, extraFields: extra);
        var line = packet.EncodeLine();
        Assert.EndsWith("\n", line);
        Assert.Contains("\"type\":\"sethu.identity\"", line);

        var decoded = NetworkPacket.Decode(line);
        Assert.Equal(42, decoded.Id);
        Assert.Equal(SethuConstants.Identity, decoded.Type);
        Assert.Equal("a1a51ca4f8aa451cbc4dcd00fbabbfb4", decoded.GetString("deviceId"));
        Assert.Equal(7, decoded.Body["futureField"]!["nested"]!.GetValue<int>());
        Assert.True(decoded.ExtraFields["futureTop"]!.GetValue<bool>());
    }

    [Fact]
    public void PayloadFieldsEncodeAndDecodeWithRequiredTransferInfo()
    {
        var transfer = new JsonObject { ["port"] = 1739 };
        var packet = new NetworkPacket(SethuConstants.ShareRequest, new JsonObject { ["filename"] = "a.txt" },
            payloadSize: 128, payloadTransferInfo: transfer);
        var decoded = NetworkPacket.Decode(packet.EncodeLine());
        Assert.Equal(128, decoded.PayloadSize);
        Assert.Equal(1739, decoded.PayloadTransferInfo!["port"]!.GetValue<int>());
        Assert.Throws<PacketCodecException>(() => new NetworkPacket(SethuConstants.ShareRequest, payloadSize: 128));
    }

    [Theory]
    [InlineData("sethu.identity", true)]
    [InlineData("sethu.context.activeApp", true)]
    [InlineData("sethu.studio.mousepad.request", true)]
    [InlineData("kdeconnect.ping", false)]
    [InlineData("sethu.", false)]
    [InlineData("sethu.Foo.bar", false)]
    [InlineData("sethu", false)]
    public void PacketTypeMustBeSethuOwned(string type, bool valid) =>
        Assert.Equal(valid, NetworkPacket.IsValidType(type));

    [Theory]
    [InlineData("")]
    [InlineData("not json")]
    [InlineData("[]")]
    [InlineData("{\"type\":\"kdeconnect.ping\"}")]
    [InlineData("{\"type\":\"sethu.identity\",\"body\":[]}")]
    public void InvalidPacketsAreRejected(string line) =>
        Assert.Throws<PacketCodecException>(() => NetworkPacket.Decode(line));
}

public class IdentityAndPairingTests
{
    [Fact]
    public void DeviceIdentityAndBroadcastRoundTrip()
    {
        var id = DeviceIds.Generate();
        Assert.True(DeviceIds.IsValid(id));
        Assert.Equal(32, id.Length);
        Assert.False(DeviceIds.IsValid("short"));
        Assert.False(DeviceIds.IsValid(id + "!"));

        var identity = DeviceIdentity.Create(id, "QA Windows PC");
        var parsed = DeviceIdentity.FromBody(identity.ToJsonObject());
        Assert.Equal(identity.DeviceId, parsed.DeviceId);
        Assert.Equal(identity.DeviceName, parsed.DeviceName);
        Assert.Equal(identity.DeviceType, parsed.DeviceType);
        Assert.Equal(identity.ProtocolVersion, parsed.ProtocolVersion);
        Assert.Equal(identity.Capabilities.Incoming, parsed.Capabilities.Incoming);
        Assert.Equal(identity.Capabilities.Outgoing, parsed.Capabilities.Outgoing);

        var broadcast = new BroadcastIdentity(id, "QA Windows PC", "desktop", 8, 1716);
        var packet = broadcast.ToPacket();
        var roundTrip = BroadcastIdentity.TryFromPacket(packet);
        Assert.Equal(broadcast, roundTrip);
        Assert.IsType<JsonArray>(packet.Body["incomingCapabilities"]);
        Assert.Empty((JsonArray)packet.Body["incomingCapabilities"]!);
        Assert.Equal("QA Windows PC", DeviceNames.Sanitize("  QA: \"Windows\"  PC  "));
        Assert.Equal("Windows", DeviceNames.Sanitize("..."));
    }

    [Fact]
    public void TargetedIdentityAndPairFreshnessWork()
    {
        var local = "a1a51ca4f8aa451cbc4dcd00fbabbfb4";
        var peer = "72b690ee4b97471b8788d3a9c9c99956";
        var targeted = new TargetedIdentity(local, 8, peer, 8, "Mac", "desktop");
        var parsed = TargetedIdentity.Parse(NetworkPacket.Decode(targeted.ToPacket().EncodeLine()));
        Assert.Equal(peer, parsed.TargetDeviceId);
        Assert.Equal("Mac", parsed.DeviceName);

        var request = new PairRequest(true, 1_700_000_000);
        Assert.True(request.IsFresh(1_700_000_100));
        Assert.False(request.IsFresh(1_700_000_000 + PairRequest.MaxTimestampSkewSeconds + 1));
        Assert.Equal(1_700_000_000, PairRequest.Parse(NetworkPacket.Decode(request.ToPacket().EncodeLine())).Timestamp);
    }

    [Fact]
    public void PairingCodeMatchesSethuVectorAndIsSymmetric()
    {
        var a = new byte[] { 1, 2 };
        var b = new byte[] { 1, 2, 3 };
        Assert.Equal("27772797", PairingVerificationCode.Compute(a, b, 1_700_000_000));
        Assert.Equal("27772797", PairingVerificationCode.Compute(b, a, 1_700_000_000));
        Assert.Equal("F7C3C23A", PairingVerificationCode.Compute(a, a, 1_700_000_000));
    }

    [Theory]
    [InlineData("192.168.1.50", "192.168.1.50", 1716)]
    [InlineData("192.168.1.50:1800", "192.168.1.50", 1800)]
    [InlineData("my-mac.local", "my-mac.local", 1716)]
    [InlineData("[fe80::1]:1717", "fe80::1", 1717)]
    [InlineData("fe80::1", "fe80::1", 1716)]
    public void ManualEndpointParsesSupportedForms(string input, string host, int port)
    {
        var endpoint = ManualEndpoint.Parse(input);
        Assert.Equal(host, endpoint.Host);
        Assert.Equal(port, endpoint.Port);
    }

    [Theory]
    [InlineData("")]
    [InlineData("http://192.168.1.50")]
    [InlineData("192.168.1.50:0")]
    [InlineData("192.168.1.50:99999")]
    [InlineData("bad host")]
    [InlineData("[fe80::1")]
    public void ManualEndpointRejectsInvalidInput(string input) =>
        Assert.Throws<FormatException>(() => ManualEndpoint.Parse(input));

    [Fact]
    public void LocalIdentityStorePersistsStableIdentity()
    {
        var dir = Path.Combine(Path.GetTempPath(), "sethu-win-id-" + Guid.NewGuid().ToString("N"));
        try
        {
            var store = new LocalIdentityStore(dir);
            var first = store.LoadOrCreate();
            var second = new LocalIdentityStore(dir).LoadOrCreate();
            Assert.Equal(first, second);
            Assert.True(DeviceIds.IsValid(first.DeviceId));
            Assert.True(File.Exists(store.FilePath));
        }
        finally
        {
            try { Directory.Delete(dir, recursive: true); } catch { }
        }
    }

    [Fact]
    public void SethuV1ProtocolCapabilitiesAndBrowserPayloadAreValidated()
    {
        Assert.Equal("sethu.v1", SethuProtocolV1.Identifier);
        Assert.Equal("_sethu._tcp", SethuProtocolV1.MdnsService);
        Assert.Contains(SethuConstants.BrowserHandoff, SethuProtocolV1.AllCapabilities);
        Assert.Equal(SethuProtocolV1.AllCapabilities.Count, SethuProtocolV1.AllCapabilities.Distinct().Count());
        Assert.True(NetworkPacket.IsValidType(SethuConstants.BrowserHandoff));
        Assert.True(NetworkPacket.IsValidType(LegacyCompatAdapter.LegacyLockRequestType));
        Assert.False(NetworkPacket.IsValidType("kdeconnect.other"));
        var payload = BrowserHandoffPayload.TryParse(" https://example.com/page ", " Example ", 12.5);
        Assert.NotNull(payload);
        Assert.Equal("https://example.com/page", payload!.Url.ToString());
        Assert.Equal("Example", payload.Title);
        Assert.Equal(12.5, payload.Scroll);
        Assert.Null(BrowserHandoffPayload.TryParse("javascript:alert(1)"));
        Assert.Null(BrowserHandoffPayload.TryParse("file:///etc/passwd"));
    }
}