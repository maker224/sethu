param([int]$PollMs = 2000)

# Sethu Windows local notification capture helper (Windows PowerShell 5.1).
# Emits one compact JSON object per newly observed toast; the Avalonia app
# reads stdout and adds rows to Focus Feed. Permission is requested through
# UserNotificationListener; if the user has not allowed access it reports an
# error line and keeps polling so access can be enabled in Windows Settings.
$ErrorActionPreference = 'Stop'
try {
    Add-Type -AssemblyName System.Runtime.WindowsRuntime
    [Windows.UI.Notifications.Management.UserNotificationListener, Windows.UI.Notifications.Management, ContentType = WindowsRuntime] | Out-Null
    [Windows.UI.Notifications.NotificationKinds, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null

    $asTaskGeneric = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
        $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
    })[0]
    function Await-WinRt($operation, [Type]$resultType) {
        $asTask = $asTaskGeneric.MakeGenericMethod($resultType)
        $task = $asTask.Invoke($null, @($operation))
        $task.Wait(-1) | Out-Null
        return $task.Result
    }

    $listener = [Windows.UI.Notifications.Management.UserNotificationListener]::Current
    if ($null -eq $listener) {
        Write-Output '{"error":"UserNotificationListener unavailable"}'
        exit 1
    }
    $accessStatusType = [Windows.UI.Notifications.Management.UserNotificationListenerAccessStatus]
    $access = Await-WinRt ([Windows.UI.Notifications.Management.UserNotificationListener]::RequestAccessAsync()) $accessStatusType
    if ($access -ne $accessStatusType::Allowed) {
        Write-Output ('{"error":"access ' + $access + '"}')
    }
    $notificationListType = [System.Collections.Generic.IReadOnlyList[Windows.UI.Notifications.UserNotification]]
    $kinds = [Windows.UI.Notifications.NotificationKinds]::Toast
    $seen = @{}
    while ($true) {
        try {
            $notifications = Await-WinRt ($listener.GetNotificationsAsync($kinds)) $notificationListType
            foreach ($item in $notifications) {
                $created = 0
                try { $created = $item.CreationTime.ToUnixTimeMilliseconds() } catch { }
                $key = [string]$item.Id + '|' + [string]$created
                if ($seen.ContainsKey($key)) { continue }
                $seen[$key] = $true
                if ($seen.Count -gt 500) { $seen.Clear(); $seen[$key] = $true }
                $appName = ''
                try {
                    if ($null -ne $item.AppInfo -and -not [string]::IsNullOrWhiteSpace($item.AppInfo.AppDisplayName)) {
                        $appName = $item.AppInfo.AppDisplayName
                    }
                } catch { }
                $texts = @()
                try {
                    [xml]$xml = $item.Notification.Content.GetXml()
                    $texts = @($xml.SelectNodes("//*[local-name()='text']") | ForEach-Object { $_.InnerText })
                } catch { }
                $title = if ($texts.Count -gt 0) { [string]$texts[0] } else { '' }
                $body = if ($texts.Count -gt 1) { [string]$texts[1] } else { '' }
                if ([string]::IsNullOrWhiteSpace($appName)) { $appName = 'Windows' }
                $obj = [ordered]@{
                    id = $key
                    appName = $appName
                    title = $title
                    text = $body
                    time = $created
                }
                Write-Output ($obj | ConvertTo-Json -Compress)
                [Console]::Out.Flush()
            }
        } catch { }
        Start-Sleep -Milliseconds $PollMs
    }
} catch {
    Write-Output ('{"error":' + (ConvertTo-Json ([string]$_.Exception.Message)) + '}')
    exit 1
}
