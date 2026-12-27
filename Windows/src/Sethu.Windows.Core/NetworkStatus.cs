using System.Net;
using System.Net.Sockets;

namespace Sethu.Windows.Core;

public static class NetworkStatus
{
    /// <summary>
    /// Preview-only status probe. Task 2 replaces this with the real UDP discovery
    /// listener that advertises this Sethu identity on port 1716.
    /// </summary>
    public static string DescribeUdpPort(int port = 1716)
    {
        try
        {
            using var udp = new UdpClient(AddressFamily.InterNetwork);
            udp.Client.Bind(new IPEndPoint(IPAddress.Any, port));
            return $"UDP {port} available · discovery listener arrives in Task 2";
        }
        catch (SocketException ex)
        {
            return $"UDP {port} in use ({ex.SocketErrorCode}) · close other Sethu instance";
        }
        catch (Exception ex)
        {
            return $"UDP {port} check failed: {ex.Message}";
        }
    }
}
