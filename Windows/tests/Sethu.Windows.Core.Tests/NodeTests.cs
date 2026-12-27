using System.Net;
using System.Net.Sockets;
using Sethu.Windows.Core.Transport;
using Xunit;

namespace Sethu.Windows.Core.Tests;

public class NodeTests
{
    private static int FreeUdpPort()
    {
        using var udp = new UdpClient(new IPEndPoint(IPAddress.Loopback, 0));
        return ((IPEndPoint)udp.Client.LocalEndPoint!).Port;
    }

    private static int FreeTcpPort()
    {
        var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        var port = ((IPEndPoint)listener.LocalEndpoint).Port;
        listener.Stop();
        return port;
    }

    private static async Task WaitForAsync(Func<bool> condition, string what, int timeoutMs = 8000)
    {
        var end = DateTime.UtcNow.AddMilliseconds(timeoutMs);
        while (DateTime.UtcNow < end)
        {
            if (condition()) return;
            await Task.Delay(25);
        }
        throw new TimeoutException("Timed out waiting for " + what);
    }

    [Fact]
    public async Task ManualDiscoveryAutoConnectPairThenReconnectWithPin()
    {
        var root = Path.Combine(Path.GetTempPath(), "sethu-node-" + Guid.NewGuid().ToString("N"));
        var dirA = Path.Combine(root, "a");
        var dirB = Path.Combine(root, "b");
        var udpA = FreeUdpPort();
        var udpB = FreeUdpPort();
        var tcpA = FreeTcpPort();
        var tcpB = FreeTcpPort();
        await using var nodeA = new SethuNode(dirA, "QA Node A", udpA, tcpA, tcpA, TimeSpan.FromMinutes(1));
        await using var nodeB = new SethuNode(dirB, "QA Node B", udpB, tcpB, tcpB, TimeSpan.FromMinutes(1));
        try
        {
            await nodeA.StartAsync();
            await nodeB.StartAsync();

            // Inject A's identity into B; B discovers A and connects back over TCP/TLS.
            await nodeA.AddManualEndpointAsync($"127.0.0.1:{udpB}");
            await WaitForAsync(() => nodeA.Link is not null && nodeB.Link is not null, "auto-connect");

            Assert.Equal(nodeB.Identity.DeviceId, nodeA.Link!.PeerIdentity.DeviceId);
            Assert.Equal(nodeA.Identity.DeviceId, nodeB.Link!.PeerIdentity.DeviceId);
            Assert.False(nodeA.Link.IsPaired);
            Assert.True(nodeA.Link.IsInitiator == false);
            Assert.True(nodeB.Link.IsInitiator);

            await nodeA.RequestPairingAsync();
            await WaitForAsync(() => nodeB.Pairing?.State == PairingState.Incoming, "incoming pair request");
            Assert.NotEmpty(nodeB.Pairing!.PairCode);
            Assert.Equal(nodeA.Pairing!.PairCode, nodeB.Pairing.PairCode);

            await nodeB.AcceptPairingAsync();
            await WaitForAsync(() => nodeA.Link.IsPaired && nodeB.Link.IsPaired, "pair completion");
            Assert.True(nodeA.PairedStore.IsPaired(nodeB.Identity.DeviceId));
            Assert.True(nodeB.PairedStore.IsPaired(nodeA.Identity.DeviceId));
            await WaitForAsync(() => new PairedDeviceStore(Path.Combine(dirA, "paired-devices.json")).IsPaired(nodeB.Identity.DeviceId), "pairing persisted before reload");

            // Ping works after pairing.
            var pingReceived = new TaskCompletionSource<string>(TaskCreationOptions.RunContinuationsAsynchronously);
            nodeB.PacketReceived += packet =>
            {
                if (packet.Type == Protocol.SethuConstants.Ping)
                    pingReceived.TrySetResult(packet.GetString("message") ?? "");
            };
            await nodeA.SendAsync(new Protocol.NetworkPacket(Protocol.SethuConstants.Ping, new() { ["message"] = "win-ping" }));
            Assert.Equal("win-ping", await pingReceived.Task.WaitAsync(TimeSpan.FromSeconds(3)));

            // Closing the active link triggers paired reconnect with pinned certificate.
            var oldLink = nodeA.Link;
            nodeA.Disconnect();
            await WaitForAsync(() => nodeA.Link is not null && nodeA.Link != oldLink && nodeA.Link.IsPaired, "pinned reconnect");
            Assert.True(nodeB.Link is not null && nodeB.Link.IsPaired);
        }
        finally
        {
            try { Directory.Delete(root, true); } catch { }
        }
    }
}
