using Sethu.Windows.Core.Protocol;
using Sethu.Windows.Core.Transport;
using Xunit;

namespace Sethu.Windows.Core.Tests;

public class MdnsTests
{
    [Fact]
    public void AdvertisePacketParsesDeviceIdAndQueryIsRecognized()
    {
        var id = DeviceIds.Generate();
        var response = MdnsCodec.BuildResponse(id, 1716, 120);
        Assert.Equal(new[] { id }, MdnsCodec.ParseServiceDeviceIds(response));
        Assert.False(MdnsCodec.IsSethuQuery(response));
        var query = MdnsCodec.BuildQuery();
        Assert.True(MdnsCodec.IsSethuQuery(query));
        Assert.Empty(MdnsCodec.ParseServiceDeviceIds(query));
    }

    [Fact]
    public void ParsesCompressedPtrNameInResponse()
    {
        // A minimal response whose PTR target uses a compression pointer to the
        // service name at offset 12 (standard DNS name compression).
        var id = DeviceIds.Generate();
        var packet = new List<byte>();
        void U16(int v) { packet.Add((byte)(v >> 8)); packet.Add((byte)v); }
        U16(0); U16(0x8400); U16(0); U16(1); U16(0); U16(0);
        var serviceOffset = packet.Count;
        foreach (var label in new[] { "_sethu", "_udp", "local" })
        {
            var bytes = System.Text.Encoding.ASCII.GetBytes(label);
            packet.Add((byte)bytes.Length); packet.AddRange(bytes);
        }
        packet.Add(0);
        U16(12); U16(1); U16(0); U16(1);
        var rdlenPos = packet.Count; U16(0);
        var rdataStart = packet.Count;
        var idBytes = System.Text.Encoding.UTF8.GetBytes(id);
        packet.Add((byte)idBytes.Length); packet.AddRange(idBytes);
        packet.Add(0xC0); packet.Add((byte)serviceOffset);
        var rdlen = packet.Count - rdataStart;
        packet[rdlenPos] = (byte)(rdlen >> 8); packet[rdlenPos + 1] = (byte)rdlen;
        Assert.Equal(new[] { id }, MdnsCodec.ParseServiceDeviceIds(packet.ToArray()));
    }
}
