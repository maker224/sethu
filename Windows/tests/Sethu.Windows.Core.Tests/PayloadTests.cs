using System.Net;
using System.Net.Sockets;
using System.Text.Json.Nodes;
using Sethu.Windows.Core.Protocol;
using Sethu.Windows.Core.Transport;
using Xunit;

namespace Sethu.Windows.Core.Tests;

public class PayloadTests
{
    [Fact]
    public async Task FilePayloadRoundTripAndSanitizesFilename()
    {
        var aId = DeviceIds.Generate();
        var bId = DeviceIds.Generate();
        var a = DeviceIdentity.Create(aId, "QA Payload A");
        var b = DeviceIdentity.Create(bId, "QA Payload B");
        using var certA = SethuCertificate.Generate(aId);
        using var certB = SethuCertificate.Generate(bId);
        var storeA = new PairedDeviceStore(Path.Combine(Path.GetTempPath(), "sethu-pa-" + Guid.NewGuid().ToString("N") + ".json"));
        var storeB = new PairedDeviceStore(Path.Combine(Path.GetTempPath(), "sethu-pb-" + Guid.NewGuid().ToString("N") + ".json"));
        var root = Path.Combine(Path.GetTempPath(), "sethu-payload-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(root);
        try
        {
            var listener = new TcpListener(IPAddress.Loopback, 0);
            listener.Start();
            var port = ((IPEndPoint)listener.LocalEndpoint).Port;
            var acceptTask = Task.Run(async () =>
            {
                var client = await listener.AcceptTcpClientAsync();
                return await TransportLinkFactory.AcceptAsync(new AcceptedClient(client), b, certB, storeB);
            });
            var linkA = await TransportLinkFactory.ConnectAsync("127.0.0.1", port, a, certA, bId, 8, null, false);
            var linkB = await acceptTask;
            listener.Stop();
            linkA.IsPaired = true;
            linkB.IsPaired = true;

            var source = Path.Combine(root, "source.bin");
            var payload = new byte[150_000];
            new Random(42).NextBytes(payload);
            await File.WriteAllBytesAsync(source, payload);

            var sendTask = linkA.SendFileAsync(SethuConstants.ShareRequest,
                new JsonObject { ["filename"] = "../../escape-test.bin" }, source);
            var packet = await linkB.ReadAsync();
            Assert.NotNull(packet);
            Assert.Equal(payload.Length, packet!.PayloadSize);
            Assert.Equal(SethuConstants.ShareRequest, packet.Type);

            var destination = Path.Combine(root, "downloads");
            var receiveTask = linkB.ReceiveFileAsync(packet, destination, "..\\..\\safe-name.bin");
            try { await Task.WhenAll(sendTask, receiveTask); }
            catch
            {
                var se = sendTask.IsFaulted ? sendTask.Exception!.InnerException?.ToString() ?? sendTask.Exception.ToString() : "send=" + sendTask.Status;
                var re = receiveTask.IsFaulted ? receiveTask.Exception!.InnerException?.ToString() ?? receiveTask.Exception.ToString() : "recv=" + receiveTask.Status;
                throw new Exception($"SEND: {se} || RECV: {re} || info={packet.PayloadTransferInfo?.ToJsonString()} addr={linkB.RemoteAddress}");
            }
            var saved = await receiveTask;
            Assert.Equal(Path.Combine(destination, "safe-name.bin"), saved);
            Assert.Equal(payload, await File.ReadAllBytesAsync(saved));
            Assert.True(File.Exists(Path.Combine(destination, "safe-name.bin")));

            // A second file with the same name gets a collision-safe path.
            await File.WriteAllTextAsync(source, "second");
            var sendTask2 = linkA.SendFileAsync(SethuConstants.ShareRequest,
                new JsonObject { ["filename"] = "safe-name.bin" }, source);
            var packet2 = await linkB.ReadAsync();
            var saved2 = await linkB.ReceiveFileAsync(packet2!, destination);
            await sendTask2;
            Assert.EndsWith("safe-name (1).bin", saved2);
            Assert.Equal("second", await File.ReadAllTextAsync(saved2));

            linkA.Close();
            linkB.Close();
        }
        finally
        {
            try { Directory.Delete(root, true); } catch { }
        }
    }
}
