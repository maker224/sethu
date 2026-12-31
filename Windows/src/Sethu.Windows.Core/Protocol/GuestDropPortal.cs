using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;

namespace Sethu.Windows.Core.Protocol;

/// <summary>
/// Ephemeral one-time local HTTP portal for Guest Drop. Binds an ephemeral LAN
/// port, requires a random session token and stops after 15 minutes idle.
/// </summary>
public sealed class GuestDropPortal : IDisposable
{
    private readonly string _directory;
    private readonly string _token;
    private readonly object _gate = new();
    private TcpListener? _listener;
    private CancellationTokenSource? _cts;
    private DateTimeOffset _lastActivity;
    private volatile bool _active;
    private volatile bool _connected;
    private long _lastActivityTicks;

    public int Port { get; private set; }
    public int MaxFileBytes { get; }
    public string Token => _token;
    public string DirectoryPath => _directory;
    public bool IsActive => _active;
    public bool IsConnected => _connected;
    public string Url => $"http://{GuestDropSupport.LanAddress()}:{Port}/?t={_token}";

    public event Action? GuestConnected;
    public event Action<string>? FileReceived;
    public event Action? Stopped;

    public GuestDropPortal(string directory, string? token = null, int maxFileBytes = GuestDropSupport.MaxFileBytes)
    {
        _directory = directory;
        _token = string.IsNullOrEmpty(token) ? GuestDropSupport.GenerateToken() : token;
        MaxFileBytes = Math.Max(1, maxFileBytes);
    }

    public void Start()
    {
        if (_active) return;
        System.IO.Directory.CreateDirectory(_directory);
        var listener = new TcpListener(IPAddress.Any, 0);
        listener.Start();
        _listener = listener;
        Port = ((IPEndPoint)listener.LocalEndpoint).Port;
        _cts = new CancellationTokenSource();
        _lastActivity = DateTimeOffset.UtcNow;
        Volatile.Write(ref _lastActivityTicks, DateTimeOffset.UtcNow.UtcTicks);
        _active = true;
        _connected = false;
        _ = Task.Run(() => AcceptLoopAsync(listener, _cts.Token));
        _ = Task.Run(() => IdleLoopAsync(_cts.Token));
    }

    public void Stop()
    {
        if (!_active) return;
        _active = false;
        try { _cts?.Cancel(); } catch { }
        try { _listener?.Stop(); } catch { }
        _listener = null;
        Stopped?.Invoke();
    }

    public void Dispose() => Stop();

    private async Task IdleLoopAsync(CancellationToken ct)
    {
        try
        {
            while (!ct.IsCancellationRequested && _active)
            {
                await Task.Delay(TimeSpan.FromSeconds(2), ct).ConfigureAwait(false);
                if (GuestDropSupport.IsExpired(Volatile.Read(ref _lastActivityTicks), DateTimeOffset.UtcNow.UtcTicks))
                {
                    Stop();
                    break;
                }
            }
        }
        catch (OperationCanceledException) { }
    }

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

    private static async Task<byte[]?> ReadHeaderAsync(NetworkStream stream, CancellationToken ct)
    {
        var buffer = new List<byte>(1024);
        var one = new byte[1];
        while (buffer.Count < 65_536)
        {
            var read = await stream.ReadAsync(one.AsMemory(0, 1), ct).ConfigureAwait(false);
            if (read <= 0) return null;
            buffer.Add(one[0]);
            var n = buffer.Count;
            if (n >= 4 && buffer[n - 4] == '\r' && buffer[n - 3] == '\n' && buffer[n - 2] == '\r' && buffer[n - 1] == '\n')
                return buffer.ToArray();
        }
        return null;
    }

    private static async Task<byte[]> ReadExactAsync(NetworkStream stream, int length, CancellationToken ct)
    {
        var data = new byte[length];
        var read = 0;
        while (read < length)
        {
            var n = await stream.ReadAsync(data.AsMemory(read, length - read), ct).ConfigureAwait(false);
            if (n <= 0) break;
            read += n;
        }
        if (read == length) return data;
        var shorter = new byte[read];
        Buffer.BlockCopy(data, 0, shorter, 0, read);
        return shorter;
    }

    private async Task HandleClientAsync(TcpClient client)
    {
        using (client)
        {
            try
            {
                client.ReceiveTimeout = 15_000;
                client.SendTimeout = 15_000;
                var stream = client.GetStream();
                using var headerCts = new CancellationTokenSource(TimeSpan.FromSeconds(20));
                var headerBytes = await ReadHeaderAsync(stream, headerCts.Token).ConfigureAwait(false);
                if (headerBytes is null) return;
                var header = Encoding.Latin1.GetString(headerBytes);
                var lines = header.Split("\r\n");
                if (lines.Length == 0) return;
                var requestLine = lines[0].Split(' ');
                if (requestLine.Length < 2) return;
                var method = requestLine[0].ToUpperInvariant();
                var target = requestLine[1];
                var path = target;
                var query = "";
                var q = target.IndexOf('?');
                if (q >= 0) { path = target[..q]; query = target[(q + 1)..]; }
                string? suppliedToken = null;
                foreach (var pair in query.Split('&'))
                {
                    if (pair.StartsWith("t=", StringComparison.Ordinal)) suppliedToken = Uri.UnescapeDataString(pair[2..]);
                }
                var contentLength = 0;
                var contentType = "";
                foreach (var line in lines)
                {
                    var colon = line.IndexOf(':');
                    if (colon <= 0) continue;
                    var key = line[..colon].Trim().ToLowerInvariant();
                    var value = line[(colon + 1)..].Trim();
                    if (key == "content-length") int.TryParse(value, out contentLength);
                    else if (key == "content-type") contentType = value;
                }
                if (!GuestDropSupport.IsValidToken(_token, suppliedToken))
                {
                    await RespondAsync(stream, 403, "text/plain; charset=utf-8", Encoding.UTF8.GetBytes("Forbidden")).ConfigureAwait(false);
                    return;
                }
                Touch();
                if (!_connected) { _connected = true; GuestConnected?.Invoke(); }
                if (contentLength < 0 || contentLength > MaxFileBytes + 1_048_576)
                {
                    await RespondAsync(stream, 413, "text/plain; charset=utf-8", Encoding.UTF8.GetBytes("File too large")).ConfigureAwait(false);
                    return;
                }
                if (method == "GET" && path == "/")
                {
                    await RespondAsync(stream, 200, "text/html; charset=utf-8", Encoding.UTF8.GetBytes(GuestDropSupport.PortalHtml(_token))).ConfigureAwait(false);
                }
                else if (method == "GET" && path == "/api/files")
                {
                    await RespondAsync(stream, 200, "application/json; charset=utf-8", Encoding.UTF8.GetBytes(FileListJson())).ConfigureAwait(false);
                }
                else if (method == "GET" && path.StartsWith("/download/", StringComparison.Ordinal))
                {
                    var raw = Uri.UnescapeDataString(path["/download/".Length..]);
                    var safe = GuestDropSupport.SanitizeFilename(raw);
                    var file = safe is null ? null : Path.Combine(_directory, safe);
                    if (file is null || !IsInsideDirectory(file) || !File.Exists(file))
                    {
                        await RespondAsync(stream, 404, "text/plain; charset=utf-8", Encoding.UTF8.GetBytes("Not found")).ConfigureAwait(false);
                        return;
                    }
                    var info = new FileInfo(file);
                    if (info.Attributes.HasFlag(FileAttributes.ReparsePoint) || info.Length > MaxFileBytes)
                    {
                        await RespondAsync(stream, 404, "text/plain; charset=utf-8", Encoding.UTF8.GetBytes("Not found")).ConfigureAwait(false);
                        return;
                    }
                    var bytes = await File.ReadAllBytesAsync(file).ConfigureAwait(false);
                    await RespondAsync(stream, 200, "application/octet-stream", bytes,
                        $"Content-Disposition: attachment; filename=\"{safe!.Replace("\"", "")}\"\r\n").ConfigureAwait(false);
                }
                else if (method == "POST" && path == "/upload")
                {
                    if (contentLength <= 0)
                    {
                        await RespondAsync(stream, 400, "text/plain; charset=utf-8", Encoding.UTF8.GetBytes("Invalid upload")).ConfigureAwait(false);
                        return;
                    }
                    var body = await ReadExactAsync(stream, contentLength, headerCts.Token).ConfigureAwait(false);
                    var part = GuestDropSupport.ParseMultipartUpload(contentType, body, MaxFileBytes);
                    var safe = part is null ? null : GuestDropSupport.SanitizeFilename(part.Filename);
                    if (part is null || safe is null)
                    {
                        await RespondAsync(stream, 400, "text/plain; charset=utf-8", Encoding.UTF8.GetBytes("Invalid filename")).ConfigureAwait(false);
                        return;
                    }
                    var destination = UniqueTarget(safe);
                    await File.WriteAllBytesAsync(destination, part.Data).ConfigureAwait(false);
                    FileReceived?.Invoke(destination);
                    var json = JsonSerializer.Serialize(new { ok = true, name = Path.GetFileName(destination) });
                    await RespondAsync(stream, 200, "application/json; charset=utf-8", Encoding.UTF8.GetBytes(json)).ConfigureAwait(false);
                }
                else
                {
                    await RespondAsync(stream, 404, "text/plain; charset=utf-8", Encoding.UTF8.GetBytes("Not found")).ConfigureAwait(false);
                }
            }
            catch { }
        }
    }

    private void Touch()
    {
        _lastActivity = DateTimeOffset.UtcNow;
        Volatile.Write(ref _lastActivityTicks, _lastActivity.UtcTicks);
    }

    private bool IsInsideDirectory(string file)
    {
        try
        {
            var dir = Path.GetFullPath(_directory);
            if (!dir.EndsWith(Path.DirectorySeparatorChar)) dir += Path.DirectorySeparatorChar;
            var full = Path.GetFullPath(file);
            return full.StartsWith(dir, StringComparison.OrdinalIgnoreCase);
        }
        catch { return false; }
    }

    private string UniqueTarget(string safeName)
    {
        var candidate = Path.Combine(_directory, safeName);
        if (!File.Exists(candidate) && !Directory.Exists(candidate)) return candidate;
        var baseName = Path.GetFileNameWithoutExtension(safeName);
        var ext = Path.GetExtension(safeName);
        for (var i = 1; i < 1000; i++)
        {
            candidate = Path.Combine(_directory, $"{baseName} ({i}){ext}");
            if (!File.Exists(candidate) && !Directory.Exists(candidate)) return candidate;
        }
        return Path.Combine(_directory, $"{baseName}-{DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()}{ext}");
    }

    private string FileListJson()
    {
        var items = new List<object>();
        try
        {
            foreach (var file in new DirectoryInfo(_directory).EnumerateFiles()
                         .Where(f => GuestDropSupport.SanitizeFilename(f.Name) is not null &&
                                     !f.Attributes.HasFlag(FileAttributes.ReparsePoint))
                         .OrderByDescending(f => f.LastWriteTimeUtc)
                         .Take(100))
            {
                items.Add(new { name = file.Name, size = file.Length, mtime = new DateTimeOffset(file.LastWriteTimeUtc).ToUnixTimeMilliseconds() });
            }
        }
        catch { }
        return JsonSerializer.Serialize(items);
    }

    private static async Task RespondAsync(NetworkStream stream, int status, string contentType, byte[] body, string extraHeaders = "")
    {
        var reason = status switch
        {
            200 => "OK", 400 => "Bad Request", 403 => "Forbidden", 404 => "Not Found",
            413 => "Payload Too Large", 500 => "Internal Server Error", _ => "Error"
        };
        var head = $"HTTP/1.1 {status} {reason}\r\nContent-Type: {contentType}\r\nContent-Length: {body.Length}\r\nCache-Control: no-store\r\nConnection: close\r\n{extraHeaders}\r\n";
        var headBytes = Encoding.Latin1.GetBytes(head);
        var response = new byte[headBytes.Length + body.Length];
        Buffer.BlockCopy(headBytes, 0, response, 0, headBytes.Length);
        Buffer.BlockCopy(body, 0, response, headBytes.Length, body.Length);
        await stream.WriteAsync(response.AsMemory()).ConfigureAwait(false);
        await stream.FlushAsync().ConfigureAwait(false);
    }
}
