# EndfieldStock · 由 Rainmeter 按需启动。物资名只作为文本读取，不进入命令行。
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
$folder=Split-Path -Parent $PSScriptRoot
$request=Join-Path $folder 'StockNotice.tmp'
$answer=Join-Path $folder 'StockNoticeResult.tmp'
$data=[IO.File]::ReadAllLines($request,[Text.Encoding]::UTF8)
if ($data.Length -ne 4 -or $data[0] -notmatch '^\d+-\d+$') { exit 1 }
$ticket=$data[0]
$title=$data[1]
$body=$data[2]
$detail=$data[3]
function Write-NoticeResult([string]$result) {
    [IO.File]::WriteAllText($answer,"$ticket|$result",[Text.UTF8Encoding]::new($true))
}

function Show-StockToast {
    # 使用已安装程序的通知身份，不创建快捷方式或写注册表。
    [Windows.UI.Notifications.ToastNotificationManager,Windows.UI.Notifications,ContentType=WindowsRuntime] | Out-Null
    [Windows.UI.Notifications.ToastNotification,Windows.UI.Notifications,ContentType=WindowsRuntime] | Out-Null
    [Windows.Data.Xml.Dom.XmlDocument,Windows.Data.Xml.Dom.XmlDocument,ContentType=WindowsRuntime] | Out-Null
    $apps=Get-StartApps
    $app=$apps | Where-Object { $_.Name -eq 'Rainmeter' -and $_.AppID -like '*\Rainmeter.exe' } | Select-Object -First 1
    if (!$app) { $app=$apps | Where-Object { $_.Name -eq 'Windows PowerShell' } | Select-Object -First 1 }
    if (!$app.AppID) { throw 'No shortcut' }
    $sender=[Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier([string]$app.AppID)
    # 尊重系统关闭通知的选择，不为被禁用的通知另开弹窗。
    if ($sender.Setting.ToString() -ne 'Enabled') { return 'disabled' }
    $doc=[Windows.Data.Xml.Dom.XmlDocument]::new()
    $doc.LoadXml('<toast><visual><binding template="ToastGeneric"><text/><text/><text/></binding></visual></toast>')
    $nodes=$doc.GetElementsByTagName('text')
    $nodes.Item(0).InnerText=$title
    $nodes.Item(1).InnerText=$body
    $nodes.Item(2).InnerText=$detail
    $toast=[Windows.UI.Notifications.ToastNotification]::new($doc)
    $toast.ExpirationTime=[DateTimeOffset]::Now.AddMinutes(15)
    $sender.Show($toast)
    return 'sent'
}

try {
    $result=Show-StockToast
} catch {
    # 某些便携版或缺少通知身份的桌面环境只能使用系统托盘气泡。
    try {
        Add-Type -AssemblyName System.Windows.Forms
        Add-Type -AssemblyName System.Drawing
        $icon=[Windows.Forms.NotifyIcon]::new()
        $icon.Icon=[Drawing.SystemIcons]::Information
        $icon.Text='终末地 · 库存监控'
        $icon.Visible=$true
        $icon.ShowBalloonTip(8000,$title,"$body`r`n$detail",[Windows.Forms.ToolTipIcon]::Info)
        $result='tray'
    } catch {
        $result='failed'
    }
}
try {
    Write-NoticeResult $result
    if ($result -eq 'tray') {
        # 气泡依赖图标句柄，显示期间保留它，随后结束进程。
        Start-Sleep -Seconds 10
    }
} finally {
    if ($null -ne $icon) { $icon.Visible=$false; $icon.Dispose() }
}

