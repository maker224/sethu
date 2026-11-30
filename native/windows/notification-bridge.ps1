# Windows notification bridge (best effort).
# Tails the NotificationsRuntime operational log and emits one JSON line per
# new toast notification. Enable the log first if it is not already active:
#   wevtutil sl Microsoft-Windows-NotificationsRuntime/Operational /e:true
#
# Use with Sethu:
#   SETHU_NOTIFICATION_HELPER="powershell -NoProfile -ExecutionPolicy Bypass -File C:\path\notification-bridge.ps1"
#   sethu daemon

$ErrorActionPreference = "SilentlyContinue"
$logName = "Microsoft-Windows-NotificationsRuntime/Operational"
$lastId = 0

function ConvertTo-JsonLine($category, $app, $title, $body) {
    $obj = [ordered]@{
        category = $category
        app      = [string]$app
        title    = [string]$title
        body     = [string]$body
    }
    return ($obj | ConvertTo-Json -Compress)
}

# Seed the cursor without printing history.
$initial = Get-WinEvent -FilterHashtable @{ LogName = $logName } -MaxEvents 1 -ErrorAction SilentlyContinue
if ($initial) { $lastId = $initial.RecordId }

while ($true) {
    $events = Get-WinEvent -FilterHashtable @{ LogName = $logName } -MaxEvents 40 -ErrorAction SilentlyContinue |
              Where-Object { $_.RecordId -gt $lastId } | Sort-Object RecordId
    foreach ($event in $events) {
        $lastId = [Math]::Max($lastId, $event.RecordId)
        $xml = [xml]$event.ToXml()
        $strings = @($xml.Event.EventData.Data | ForEach-Object { $_.'#text' })
        if ($strings.Count -lt 2) { continue }
        $app = $strings[0]
        $title = $strings[1]
        $body = if ($strings.Count -gt 2) { $strings[2] } else { "" }
        if ([string]::IsNullOrWhiteSpace($title) -and [string]::IsNullOrWhiteSpace($body)) { continue }

        $lower = ("$app $title").ToLowerInvariant()
        $category = "app"
        if ($lower -match "call|ringing") { $category = "call" }
        elseif ($lower -match "message|whatsapp|telegram") { $category = "message" }
        elseif ($lower -match "system|update") { $category = "system" }

        Write-Output (ConvertTo-JsonLine $category $app $title $body)
        [Console]::Out.Flush()
    }
    Start-Sleep -Milliseconds 700
}
