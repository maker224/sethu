using System.Net;
using System.Net.Sockets;
using System.Text;

namespace Sethu.Windows.Core.Protocol;

/// <summary>
/// Authenticated localhost tunnel proxy (Windows host -> Android client).
/// Forwards raw TCP (HTTP keep-alive and WebSocket included) to
/// 127.0.0.1:&lt;targetPort&gt; once the one-time session token is presented via
/// query string or cookie, then remembers that peer IP for the session.
/// </summary>
public sealed class LocalhostTunnelProxy : IDisposable
{
    private readonly object _gate = new();
    private readonly HashSet<string> _authorizedPeers = new(StringComparer.Ordinal);
    private TcpListener? _listener;
    private CancellationTokenSource? _cts;
    private volatile bool _active;

    public string TunnelId { get; }
    public string Label { get; }
    public int TargetPort { get; }
    public string Token { get; }
    public int ProxyPort { get; private set; }
    public bool IsActive => _active;
    public string Url => $"http://{GuestDropSupport.LanAddress()}:{ProxyPort}/?t={Token}";

    public LocalhostTunnelProxy(string label, int targetPort, string? tunnelId = null, string? token = null)
    {
        TargetPort = targetPort;
        Label = string.IsNullOrWhiteSpace(label) ? $"localhost:{targetPort}" : label.Trim();
        TunnelId = string.IsNullOrEmpty(tunnelId) ? Guid.NewGuid().ToString() : tunnelId;
        Token = string.IsNullOrEmpty(token) ? GuestDropSupport.GenerateToken() : token;
    }

    public void Start()
    {
        if (_active) return;
        if (TargetPort is < 1 or > 65535) throw new ArgumentOutOfRangeException(nameof(TargetPort));
        var listener = new TcpListener(IPAddress.Any, 0);
        listener.Start();
        _listener = listener;
        ProxyPort = ((IPEndPoint)listener.LocalEndpoint).Port;
        _cts = new CancellationTokenSource();
        _active = true;
        lock (_gate) _authorizedPeers.Clear();
        _ = Task.Run(() => AcceptLoopAsync(listener, _cts.Token));
    }

    public void Stop()
    {
        if (!_active) return;
        _active = false;
        try { _cts?.Cancel(); } catch { }
        try { _listener?.Stop(); } catch { }
        _listener = null;
        lock (_gate) _authorizedPeers.Clear();
    }

    public void Dispose() => Stop();

    private async Task AcceptLoopAsync(TcpListener listener, CancellationToken ct)
    {
        while (!ct.IsCancellationRequested && _active)
        {
            TcpClient client;
            try { client = await listener.AcceptTcpClientAsync(ct).ConfigureAwait(false); }
            catch (OperationCanceledException) { break; }
            catch (ObjectDisposedException) { break; }
            catch (SocketException) { if (!_active) break; continue; }
            _ = Task.Run(() => HandleClientAsync(client), CancellationToken.None);
        }
    }

    private bool IsPeerAuthorized(string? peer)
    {
        if (peer is null) return false;
        lock (_gate) return _authorizedPeers.Contains(peer);
    }

    private void AuthorizePeer(string? peer)
    {
        if (peer is null) return;
        lock (_gate) _authorizedPeers.Add(peer);
    }

    private async Task HandleClientAsync(TcpClient client)
    {
        var openedTarget = false;
        try
        {
            client.NoDelay = true;
            var peer = (client.Client.RemoteEndPoint as IPEndPoint)?.Address.ToString();
            var clientStream = client.GetStream();
            byte[] initial = Array.Empty<byte>();
            if (!IsPeerAuthorized(peer))
            {
                using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(15));
                var buffer = new List<byte>(1024);
                var one = new byte[1];
                var found = false;
                while (buffer.Count < 65_536)
                {
                    var read = await clientStream.ReadAsync(one.AsMemory(0, 1), cts.Token).ConfigureAwait(false);
                    if (read <= 0) break;
                    buffer.Add(one[0]);
                    var n = buffer.Count;
                    if (n >= 4 && buffer[n - 4] == '\r' && buffer[n - 3] == '\n' && buffer[n - 2] == '\r' && buffer[n - 1] == '\n')
                    {
                        found = true;
                        break;
                    }
                }
                if (!found) { client.Close(); return; }
                initial = buffer.ToArray();
                var header = Encoding.Latin1.GetString(initial);
                var lines = header.Split("\r\n");
                var requestLine = (lines.FirstOrDefault() ?? "").Split(' ');
                var target = requestLine.Length >= 2 ? requestLine[1] : "";
                var queryToken = "";
                var q = target.IndexOf('?');
                if (q >= 0)
                {
                    foreach (var pair in target[(q + 1)..].Split('&'))
                    {
                        if (pair.StartsWith("t=", StringComparison.Ordinal))
                            queryToken = Uri.UnescapeDataString(pair[2..]);
                    }
                }
                var cookieToken = "";
                var cookieLine = lines.FirstOrDefault(l => l.StartsWith("cookie:", StringComparison.OrdinalIgnoreCase));
                if (cookieLine is not null)
                {
                    var marker = cookieLine.IndexOf("sethu_tunnel=", StringComparison.Ordinal);
                    if (marker >= 0)
                    {
                        var rest = cookieLine[(marker + "sethu_tunnel=".Length)..];
                        cookieToken = rest.Split(';')[0].Trim();
                    }
                }
                var authorized = GuestDropSupport.IsValidToken(Token, queryToken) ||
                                 GuestDropSupport.IsValidToken(Token, cookieToken);
                if (!authorized && !IsPeerAuthorized(peer))
                {
                    var body = Encoding.UTF8.GetBytes("Forbidden");
                    var head = Encoding.Latin1.GetBytes($"HTTP/1.1 403 Forbidden\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: {body.Length}\r\nConnection: close\r\n\r\n");
                    await clientStream.WriteAsync(head).ConfigureAwait(false);
                    await clientStream.WriteAsync(body).ConfigureAwait(false);
                    await clientStream.FlushAsync().ConfigureAwait(false);
                    client.Close();
                    return;
                }
                AuthorizePeer(peer);
            }

            var targetClient = new TcpClient { NoDelay = true };
            try
            {
                using var connectCts = new CancellationTokenSource(TimeSpan.FromSeconds(8));
                await targetClient.ConnectAsync(IPAddress.Loopback, TargetPort, connectCts.Token).ConfigureAwait(false);
            }
            catch
            {
                var body = Encoding.UTF8.GetBytes("Local server unavailable");
                var head = Encoding.Latin1.GetBytes($"HTTP/1.1 502 Bad Gateway\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: {body.Length}\r\nConnection: close\r\n\r\n");
                await clientStream.WriteAsync(head).ConfigureAwait(false);
                await clientStream.WriteAsync(body).ConfigureAwait(false);
                await clientStream.FlushAsync().ConfigureAwait(false);
                targetClient.Dispose();
                client.Close();
                return;
            }
            openedTarget = true;
            using (targetClient)
            {
                var targetStream = targetClient.GetStream();
                if (initial.Length > 0)
                    await targetStream.WriteAsync(initial).ConfigureAwait(false);
                var up = clientStream.CopyToAsync(targetStream);
                var down = targetStream.CopyToAsync(clientStream);
                await Task.WhenAny(up, down).ConfigureAwait(false);
                try { targetClient.Client.Shutdown(SocketShutdown.Send); } catch { }
                try { client.Client.Shutdown(SocketShutdown.Send); } catch { }
            }
        }
        catch { }
        finally
        {
            if (!openedTarget) client.Close();
            else client.Close();
        }
    }
}
