using System.Buffers;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;

namespace Sethu.Windows.Core.Protocol;

/// <summary>Pure Guest Drop security/session helpers shared by the portal and tests.</summary>
public static class GuestDropSupport
{
    public static readonly TimeSpan IdleTimeout = TimeSpan.FromMinutes(15);
    public const int MaxFileBytes = 64 * 1024 * 1024;
    public const int MaxTitleOrNameChars = 180;

    private static readonly Regex DrivePrefixed = new("^[A-Za-z]:", RegexOptions.Compiled);

    public static string GenerateToken()
    {
        Span<byte> bytes = stackalloc byte[16];
        RandomNumberGenerator.Fill(bytes);
        return Convert.ToHexString(bytes).ToLowerInvariant();
    }

    public static bool IsValidToken(string? expected, string? supplied)
    {
        if (string.IsNullOrEmpty(expected) || supplied is null) return false;
        var expectedBytes = Encoding.UTF8.GetBytes(expected);
        var suppliedBytes = Encoding.UTF8.GetBytes(supplied);
        if (expectedBytes.Length != suppliedBytes.Length) return false;
        return CryptographicOperations.FixedTimeEquals(expectedBytes, suppliedBytes);
    }

    public static string? SanitizeFilename(string? raw)
    {
        if (raw is null) return null;
        var name = raw.Trim();
        if (name.Length == 0 || name.Length > MaxTitleOrNameChars) return null;
        if (name.StartsWith('.') || name.Contains("..", StringComparison.Ordinal) ||
            name.Contains('/') || name.Contains('\\') || name.Contains('\0') ||
            DrivePrefixed.IsMatch(name)) return null;
        foreach (var ch in name)
        {
            if (ch < 0x20 || ch == 0x7F) return null;
        }
        return name;
    }

    public static bool IsExpired(DateTimeOffset lastActivity, DateTimeOffset now, TimeSpan? timeout = null)
    {
        var limit = timeout ?? IdleTimeout;
        if (limit <= TimeSpan.Zero) limit = TimeSpan.FromMilliseconds(1);
        return lastActivity == default || now - lastActivity >= limit;
    }

    public static bool IsExpired(long lastActivityTimestamp, long nowTimestamp, TimeSpan? timeout = null)
    {
        if (lastActivityTimestamp <= 0) return true;
        var limit = (timeout ?? IdleTimeout).TotalSeconds;
        if (limit <= 0) limit = 0.001;
        var elapsedSeconds = (nowTimestamp - lastActivityTimestamp) / (double)System.Diagnostics.Stopwatch.Frequency;
        return elapsedSeconds >= limit;
    }

    public sealed record UploadPart(string Filename, byte[] Data);

    private static int IndexOf(byte[] haystack, byte[] needle, int from)
    {
        if (needle.Length == 0) return from < 0 ? 0 : from;
        for (var i = Math.Max(0, from); i <= haystack.Length - needle.Length; i++)
        {
            var match = true;
            for (var j = 0; j < needle.Length; j++)
            {
                if (haystack[i + j] != needle[j]) { match = false; break; }
            }
            if (match) return i;
        }
        return -1;
    }

    public static UploadPart? ParseMultipartUpload(string? contentType, byte[] body, int maxFileBytes = MaxFileBytes)
    {
        if (string.IsNullOrEmpty(contentType) || body.Length == 0) return null;
        string? boundary = null;
        foreach (var part in contentType.Split(';'))
        {
            var trimmed = part.Trim();
            if (trimmed.StartsWith("boundary=", StringComparison.OrdinalIgnoreCase))
                boundary = trimmed["boundary=".Length..].Trim('"');
        }
        if (string.IsNullOrEmpty(boundary)) return null;
        var delimiter = Encoding.Latin1.GetBytes("--" + boundary);
        var headerSeparator = Encoding.Latin1.GetBytes("\r\n\r\n");
        var position = IndexOf(body, delimiter, 0);
        while (position >= 0)
        {
            var partStart = position + delimiter.Length;
            if (partStart + 2 <= body.Length && body[partStart] == '-' && body[partStart + 1] == '-') break;
            if (partStart + 2 <= body.Length && body[partStart] == '\r' && body[partStart + 1] == '\n') partStart += 2;
            var headerEnd = IndexOf(body, headerSeparator, partStart);
            if (headerEnd < 0) break;
            var headers = Encoding.Latin1.GetString(body, partStart, headerEnd - partStart);
            var dataStart = headerEnd + 4;
            var next = IndexOf(body, delimiter, dataStart);
            if (next < 0) break;
            var dataEnd = next;
            if (dataEnd >= dataStart + 2 && body[dataEnd - 2] == '\r' && body[dataEnd - 1] == '\n') dataEnd -= 2;
            string? filename = null;
            foreach (var line in headers.Split("\r\n"))
            {
                if (!line.StartsWith("content-disposition:", StringComparison.OrdinalIgnoreCase)) continue;
                var index = line.IndexOf("filename=", StringComparison.OrdinalIgnoreCase);
                if (index < 0) continue;
                var value = line[(index + "filename=".Length)..].Trim();
                if (value.StartsWith('"'))
                {
                    var end = value.IndexOf('"', 1);
                    value = end > 0 ? value[1..end] : value[1..];
                }
                else
                {
                    var semi = value.IndexOf(';');
                    if (semi >= 0) value = value[..semi];
                }
                filename = value;
            }
            if (filename is not null)
            {
                var length = Math.Max(0, dataEnd - dataStart);
                if (length > maxFileBytes) return null;
                var data = new byte[length];
                Buffer.BlockCopy(body, dataStart, data, 0, length);
                return new UploadPart(filename, data);
            }
            position = next;
        }
        return null;
    }

    public static string PortalHtml(string token)
    {
        var escaped = token.Replace("\\", "\\\\").Replace("'", "\\'");
        return $$$"""
<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Sethu Guest Drop</title>
<style>*{box-sizing:border-box}body{margin:0;min-height:100vh;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',sans-serif;color:#f8fafc;background:radial-gradient(circle at 85% 0%,#1e3a5f 0,transparent 45%),radial-gradient(circle at 5% 100%,#312e81 0,transparent 45%),#0a0f1a;display:flex;justify-content:center;padding:24px}.wrap{width:100%;max-width:620px}.card{background:rgba(255,255,255,.07);border:1px solid rgba(255,255,255,.16);border-radius:22px;padding:22px;box-shadow:0 18px 50px rgba(0,0,0,.35);backdrop-filter:blur(18px);margin-bottom:16px}h1{font-size:24px;margin:0 0 4px}p{color:#94a3b8;font-size:13px;margin:0 0 16px}.drop{border:1.5px dashed rgba(125,211,252,.45);border-radius:18px;padding:26px;text-align:center;background:rgba(56,189,248,.06);cursor:pointer}.drop.over{background:rgba(56,189,248,.16)}button,.btn{appearance:none;border:0;border-radius:12px;padding:10px 16px;background:linear-gradient(135deg,#38bdf8,#2563eb);color:white;font-weight:600;font-size:13px;cursor:pointer;text-decoration:none;display:inline-block}.file{display:flex;align-items:center;gap:10px;padding:10px 0;border-bottom:1px solid rgba(255,255,255,.08)}.file:last-child{border-bottom:0}.name{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;font-size:13px}.meta{color:#94a3b8;font-size:11px}.hidden{display:none}.row{display:flex;gap:10px;align-items:center}</style></head>
<body><div class="wrap"><div class="card"><h1>Sethu Guest Drop</h1><p>Private one-time local transfer. No app needed.</p><div id="drop" class="drop"><strong>Drop files here</strong><div class="meta" style="margin-top:6px">or tap to choose files</div><input id="picker" class="hidden" type="file" multiple></div><div class="row" style="margin-top:14px"><span id="status" class="meta">Ready</span></div></div><div class="card"><div style="font-size:11px;letter-spacing:.12em;color:#7dd3fc;font-weight:700;margin-bottom:8px">HOST SHARED FILES</div><div id="files"><div class="meta">Loading…</div></div></div><p style="text-align:center;font-size:11px">Session ends automatically after 15 minutes idle.</p></div><script>
const token='{{{escaped}}}';const drop=document.getElementById('drop'),picker=document.getElementById('picker'),files=document.getElementById('files'),status=document.getElementById('status');
async function loadFiles(){try{const r=await fetch('/api/files?t='+encodeURIComponent(token));const list=await r.json();files.innerHTML=list.length?'':'<div class="meta">No shared files yet.</div>';for(const f of list){const row=document.createElement('div');row.className='file';row.innerHTML='<div class="name"></div><div class="meta"></div><a class="btn" download>Download</a>';row.querySelector('.name').textContent=f.name;row.querySelector('.meta').textContent=Math.max(1,Math.round(f.size/1024))+' KB';const a=row.querySelector('a');a.href='/download/'+encodeURIComponent(f.name)+'?t='+encodeURIComponent(token);files.appendChild(row);}}catch(e){files.innerHTML='<div class="meta">Could not load files.</div>';}}
async function upload(fs){for(const f of fs){status.textContent='Uploading '+f.name+'…';const fd=new FormData();fd.append('file',f,f.name);const r=await fetch('/upload?t='+encodeURIComponent(token),{method:'POST',body:fd});status.textContent=r.ok?'Sent '+f.name:'Failed '+f.name;}await loadFiles();}
drop.onclick=()=>picker.click();picker.onchange=()=>upload(picker.files);drop.ondragover=e=>{e.preventDefault();drop.classList.add('over')};drop.ondragleave=()=>drop.classList.remove('over');drop.ondrop=e=>{e.preventDefault();drop.classList.remove('over');upload(e.dataTransfer.files)};loadFiles();
</script></body></html>
""";
    }

    public static string LanAddress()
    {
        try
        {
            foreach (var nif in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (nif.OperationalStatus != OperationalStatus.Up) continue;
                if (nif.NetworkInterfaceType is NetworkInterfaceType.Loopback or NetworkInterfaceType.Tunnel) continue;
                foreach (var addr in nif.GetIPProperties().UnicastAddresses)
                {
                    if (addr.Address.AddressFamily != AddressFamily.InterNetwork) continue;
                    var bytes = addr.Address.GetAddressBytes();
                    if (bytes[0] == 127) continue;
                    if (bytes[0] == 192 && bytes[1] == 168) return addr.Address.ToString();
                    if (bytes[0] == 10 || (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31)) return addr.Address.ToString();
                }
            }
            foreach (var nif in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (nif.OperationalStatus != OperationalStatus.Up) continue;
                foreach (var addr in nif.GetIPProperties().UnicastAddresses)
                {
                    if (addr.Address.AddressFamily == AddressFamily.InterNetwork && !IPAddress.IsLoopback(addr.Address))
                        return addr.Address.ToString();
                }
            }
        }
        catch { }
        return "127.0.0.1";
    }
}
