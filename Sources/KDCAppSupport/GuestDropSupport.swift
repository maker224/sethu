import Foundation

/// Pure, testable Guest Drop security/session helpers.
public enum GuestDropSupport {
    public static let idleTimeout: TimeInterval = 15 * 60
    public static let maxFileBytes = 64 * 1024 * 1024

    public static func generateToken() -> String {
        var rng = SystemRandomNumberGenerator()
        var bytes = [UInt8](repeating: 0, count: 16)
        for index in bytes.indices { bytes[index] = UInt8.random(in: 0...255, using: &rng) }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    public static func isValidToken(expected: String, supplied: String?) -> Bool {
        guard let supplied, !expected.isEmpty, expected.utf8.count == supplied.utf8.count else { return false }
        var diff: UInt8 = 0
        for (a, b) in zip(expected.utf8, supplied.utf8) { diff |= a ^ b }
        return diff == 0
    }

    public static func sanitizeFilename(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 180 else { return nil }
        guard !name.hasPrefix("."), !name.contains(".."), !name.contains("/"), !name.contains("\\"), !name.contains("\0") else { return nil }
        guard !name.contains(":") else { return nil }
        for scalar in name.unicodeScalars {
            if scalar.value < 0x20 || scalar.value == 0x7F { return nil }
        }
        return name
    }

    public static func isExpired(lastActivity: Date, now: Date = Date(), timeout: TimeInterval = idleTimeout) -> Bool {
        now.timeIntervalSince(lastActivity) >= max(1, timeout)
    }

    public struct UploadPart: Equatable, Sendable {
        public let filename: String
        public let data: Data
    }

    public static func parseMultipartUpload(contentType: String, body: Data, maxFileBytes: Int = GuestDropSupport.maxFileBytes) -> UploadPart? {
        guard let boundaryRange = contentType.range(of: "boundary=", options: .caseInsensitive) else { return nil }
        var boundary = String(contentType[boundaryRange.upperBound...]).trimmingCharacters(in: .whitespaces)
        if let semi = boundary.firstIndex(of: ";") { boundary = String(boundary[..<semi]) }
        boundary = boundary.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        guard !boundary.isEmpty else { return nil }
        let delimiter = Data(("--" + boundary).utf8)
        let headerSeparator = Data([13, 10, 13, 10])
        let crlf = Data([13, 10])
        var searchStart = body.startIndex
        while let delimiterRange = body.range(of: delimiter, options: [], in: searchStart..<body.endIndex) {
            var partStart = delimiterRange.upperBound
            if body[partStart...].starts(with: Data([45, 45])) { break }
            if body[partStart...].starts(with: crlf) { partStart += 2 }
            guard let headerEnd = body.range(of: headerSeparator, options: [], in: partStart..<body.endIndex) else { break }
            let headers = String(decoding: body[partStart..<headerEnd.lowerBound], as: UTF8.self)
            let dataStart = headerEnd.upperBound
            guard let nextDelimiter = body.range(of: delimiter, options: [], in: dataStart..<body.endIndex) else { break }
            var dataEnd = nextDelimiter.lowerBound
            if dataEnd >= dataStart + 2, body[dataEnd - 2] == 13, body[dataEnd - 1] == 10 { dataEnd -= 2 }
            if let filename = filenameFromDisposition(headers) {
                guard dataEnd - dataStart <= maxFileBytes else { return nil }
                return UploadPart(filename: filename, data: body.subdata(in: dataStart..<dataEnd))
            }
            searchStart = nextDelimiter.lowerBound
        }
        return nil
    }

    private static func filenameFromDisposition(_ headers: String) -> String? {
        for line in headers.components(separatedBy: "\r\n") where line.lowercased().hasPrefix("content-disposition:") {
            guard let range = line.range(of: "filename=") else { continue }
            var value = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            if value.hasPrefix("\"") {
                value.removeFirst()
                if let end = value.firstIndex(of: "\"") { value = String(value[..<end]) }
            } else if let semi = value.firstIndex(of: ";") {
                value = String(value[..<semi])
            }
            return value
        }
        return nil
    }

    public static func portalHTML(token: String) -> String {
        let escaped = token.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
        return """
        <!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Sethu Guest Drop</title>
        <style>*{box-sizing:border-box}body{margin:0;min-height:100vh;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',sans-serif;color:#f8fafc;background:radial-gradient(circle at 85% 0%,#1e3a5f 0,transparent 45%),radial-gradient(circle at 5% 100%,#312e81 0,transparent 45%),#0a0f1a;display:flex;justify-content:center;padding:24px}.wrap{width:100%;max-width:620px}.card{background:rgba(255,255,255,.07);border:1px solid rgba(255,255,255,.16);border-radius:22px;padding:22px;box-shadow:0 18px 50px rgba(0,0,0,.35);backdrop-filter:blur(18px);margin-bottom:16px}h1{font-size:24px;margin:0 0 4px}p{color:#94a3b8;font-size:13px;margin:0 0 16px}.drop{border:1.5px dashed rgba(125,211,252,.45);border-radius:18px;padding:26px;text-align:center;background:rgba(56,189,248,.06);cursor:pointer}.drop.over{background:rgba(56,189,248,.16)}button,.btn{appearance:none;border:0;border-radius:12px;padding:10px 16px;background:linear-gradient(135deg,#38bdf8,#2563eb);color:white;font-weight:600;font-size:13px;cursor:pointer;text-decoration:none;display:inline-block}.file{display:flex;align-items:center;gap:10px;padding:10px 0;border-bottom:1px solid rgba(255,255,255,.08)}.file:last-child{border-bottom:0}.name{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;font-size:13px}.meta{color:#94a3b8;font-size:11px}.hidden{display:none}.row{display:flex;gap:10px;align-items:center}</style></head>
        <body><div class="wrap"><div class="card"><h1>Sethu Guest Drop</h1><p>Private one-time local transfer. No app needed.</p><div id="drop" class="drop"><strong>Drop files here</strong><div class="meta" style="margin-top:6px">or tap to choose files</div><input id="picker" class="hidden" type="file" multiple></div><div class="row" style="margin-top:14px"><span id="status" class="meta">Ready</span></div></div><div class="card"><div style="font-size:11px;letter-spacing:.12em;color:#7dd3fc;font-weight:700;margin-bottom:8px">HOST SHARED FILES</div><div id="files"><div class="meta">Loading…</div></div></div><p style="text-align:center;font-size:11px">Session ends automatically after 15 minutes idle.</p></div><script>
        const token='\(escaped)';const drop=document.getElementById('drop'),picker=document.getElementById('picker'),files=document.getElementById('files'),status=document.getElementById('status');
        async function loadFiles(){try{const r=await fetch('/api/files?t='+encodeURIComponent(token));const list=await r.json();files.innerHTML=list.length?'':'<div class="meta">No shared files yet.</div>';for(const f of list){const row=document.createElement('div');row.className='file';row.innerHTML='<div class="name"></div><div class="meta"></div><a class="btn" download>Download</a>';row.querySelector('.name').textContent=f.name;row.querySelector('.meta').textContent=Math.max(1,Math.round(f.size/1024))+' KB';const a=row.querySelector('a');a.href='/download/'+encodeURIComponent(f.name)+'?t='+encodeURIComponent(token);files.appendChild(row);}}catch(e){files.innerHTML='<div class="meta">Could not load files.</div>';}}
        async function upload(fs){for(const f of fs){status.textContent='Uploading '+f.name+'…';const fd=new FormData();fd.append('file',f,f.name);const r=await fetch('/upload?t='+encodeURIComponent(token),{method:'POST',body:fd});status.textContent=r.ok?'Sent '+f.name:'Failed '+f.name;}await loadFiles();}
        drop.onclick=()=>picker.click();picker.onchange=()=>upload(picker.files);drop.ondragover=e=>{e.preventDefault();drop.classList.add('over')};drop.ondragleave=()=>drop.classList.remove('over');drop.ondrop=e=>{e.preventDefault();drop.classList.remove('over');upload(e.dataTransfer.files)};loadFiles();
        </script></body></html>
        """
    }
}
