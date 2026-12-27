using System.Text.Json.Nodes;
using Sethu.Windows.Core.Protocol;
using Sethu.Windows.Core.Transport;

string data = "/tmp/sethu-win-interop";
int udp = 18176, tcpStart = 1720, tcpEnd = 1730;
string name = "Windows QA Node";
bool autoAccept = false;
string? sendFile = null;
for (var i = 0; i < args.Length; i++)
{
    switch (args[i])
    {
        case "--data" when i + 1 < args.Length: data = args[++i]; break;
        case "--udp" when i + 1 < args.Length: udp = int.Parse(args[++i]); break;
        case "--tcp-start" when i + 1 < args.Length: tcpStart = int.Parse(args[++i]); break;
        case "--tcp-end" when i + 1 < args.Length: tcpEnd = int.Parse(args[++i]); break;
        case "--name" when i + 1 < args.Length: name = args[++i]; break;
        case "--auto-accept": autoAccept = true; break;
        case "--send-file" when i + 1 < args.Length: sendFile = args[++i]; break;
    }
}
await using var node = new SethuNode(data, name, udp, tcpStart, tcpEnd, TimeSpan.FromMinutes(5));
node.PairingRequested += (peer, code) =>
{
    Console.WriteLine($"PAIR_CODE {peer} {code}");
    Console.Out.Flush();
    if (autoAccept)
        _ = Task.Run(async () => { await Task.Delay(2000); await node.AcceptPairingAsync(); Console.WriteLine("AUTO_ACCEPTED"); });
};
node.Paired += async identity =>
{
    Console.WriteLine($"PAIRED {identity.DeviceId} {identity.DeviceName}");
    Console.Out.Flush();
    try
    {
        await Task.Delay(600);
        await node.SendAsync(new NetworkPacket(SethuConstants.Ping, new JsonObject { ["message"] = "Ping from Windows QA Node" }));
        Console.WriteLine("PING_SENT"); Console.Out.Flush();
        if (sendFile is not null && File.Exists(sendFile))
        {
            await Task.Delay(500);
            await node.Link!.SendFileAsync(SethuConstants.ShareRequest,
                new JsonObject { ["filename"] = Path.GetFileName(sendFile), ["size"] = new FileInfo(sendFile).Length }, sendFile);
            Console.WriteLine("FILE_SENT"); Console.Out.Flush();
        }
    }
    catch (Exception ex) { Console.WriteLine("AUTO_ACTION_FAIL " + ex.Message); }
};
node.PacketReceived += packet =>
{
    Console.WriteLine("PACKET " + packet.Type + (packet.GetString("message") is { } m ? " msg=" + m : ""));
    Console.Out.Flush();
};
node.Changed += () =>
{
    var link = node.Link;
    Console.WriteLine("STATE link=" + (link is null ? "none" : $"{link.PeerIdentity.DeviceName} paired={link.IsPaired}")
        + " pair=" + (node.Pairing?.State.ToString() ?? "none")
        + " devices=" + string.Join(",", node.Devices.Select(d => $"{d.Name}:{d.State}")));
    Console.Out.Flush();
};
await node.StartAsync();
Console.WriteLine($"NODE {node.Identity.DeviceId} UDP {udp} TCP {node.BoundTcpPort}");
Console.Out.Flush();
await Task.Delay(Timeout.Infinite);
