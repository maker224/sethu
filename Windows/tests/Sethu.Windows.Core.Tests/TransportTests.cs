using System.Net;
using System.Net.Sockets;
using Sethu.Windows.Core.Protocol;
using Sethu.Windows.Core.Transport;
using Xunit;

namespace Sethu.Windows.Core.Tests;

public class TransportTests
{
    [Fact]
    public async Task TlsMutualHandshakePingPinAndWrongPinRejection()
    {
        var aId = DeviceIds.Generate();
        var bId = DeviceIds.Generate();
        var a = DeviceIdentity.Create(aId, "QA Windows A");
        var b = DeviceIdentity.Create(bId, "QA Windows B", "desktop");
        using var certA = SethuCertificate.Generate(aId);
        using var certB = SethuCertificate.Generate(bId);
        var storeA = new PairedDeviceStore(Path.Combine(Path.GetTempPath(), "sethu-pair-" + Guid.NewGuid().ToString("N") + ".json"));
        var storeB = new PairedDeviceStore(Path.Combine(Path.GetTempPath(), "sethu-pair-" + Guid.NewGuid().ToString("N") + ".json"));

        var (linkA, linkB) = await ConnectPairAsync(a, certA, storeA, b, certB, storeB, null, null);
        Assert.Equal(bId, linkA.PeerIdentity.DeviceId);
        Assert.Equal("QA Windows B", linkA.PeerIdentity.DeviceName);
        Assert.Equal(aId, linkB.PeerIdentity.DeviceId);
        Assert.True(linkA.IsInitiator);
        Assert.False(linkB.IsInitiator);

        // Unpaired links may not send application traffic.
        var ping = new NetworkPacket(SethuConstants.Ping, new() { ["message"] = "hello" });
        await Assert.ThrowsAsync<TransportException>(() => linkA.SendAsync(ping));

        // Pairing packets are allowed and delivered in both directions.
        await linkA.SendAsync(new PairRequest(true, 1_700_000_000).ToPacket());
        var pair = PairRequest.Parse((await linkB.ReadAsync())!);
        Assert.True(pair.Pair);
        Assert.Equal(1_700_000_000, pair.Timestamp);
        await linkB.SendAsync(new PairRequest(false).ToPacket());
        Assert.False(PairRequest.Parse((await linkA.ReadAsync())!).Pair);

        var code = PairingVerificationCode.Compute(certA.PublicKeySpki, certB.PublicKeySpki, 1_700_000_000);
        Assert.Equal(code, PairingVerificationCode.Compute(certB.PublicKeySpki, certA.PublicKeySpki, 1_700_000_000));
        linkA.IsPaired = true;
        linkB.IsPaired = true;
        await linkA.SendAsync(ping);
        var received = await linkB.ReadAsync();
        Assert.Equal("hello", received!.GetString("message"));
        linkA.Close();
        linkB.Close();

        // Pinned reconnect with stored peer certificate succeeds.
        storeA.MarkPaired(b, certB.CertificateDer);
        storeB.MarkPaired(a, certA.CertificateDer);
        var (pinnedA, pinnedB) = await ConnectPairAsync(a, certA, storeA, b, certB, storeB, storeA.GetPinnedCertificate(bId), storeB.GetPinnedCertificate(aId));
        Assert.True(pinnedA.IsPaired);
        Assert.True(pinnedB.IsPaired);
        await pinnedA.SendAsync(ping);
        Assert.Equal("hello", (await pinnedB.ReadAsync())!.GetString("message"));
        pinnedA.Close();
        pinnedB.Close();

        // A peer with the same device ID but a different certificate fails pinning.
        using var impostorCert = SethuCertificate.Generate(bId);
        await Assert.ThrowsAnyAsync<Exception>(() => ConnectPairAsync(a, certA, storeA, b, impostorCert, storeB,
            storeA.GetPinnedCertificate(bId), null));
    }

    private static async Task<(TransportLink A, TransportLink B)> ConnectPairAsync(
        DeviceIdentity a, SethuCertificate certA, PairedDeviceStore storeA,
        DeviceIdentity b, SethuCertificate certB, PairedDeviceStore storeB,
        byte[]? pinnedA, byte[]? pinnedB)
    {
        var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        var port = ((IPEndPoint)listener.LocalEndpoint).Port;
        var acceptTask = Task.Run(async () =>
        {
            var client = await listener.AcceptTcpClientAsync();
            return await TransportLinkFactory.AcceptAsync(new AcceptedClient(client), b, certB, storeB);
        });
        try
        {
            var linkA = await TransportLinkFactory.ConnectAsync("127.0.0.1", port, a, certA, b.DeviceId,
                b.ProtocolVersion, pinnedA, pinnedA is not null);
            var linkB = await acceptTask;
            return (linkA, linkB);
        }
        finally
        {
            listener.Stop();
        }
    }
}
