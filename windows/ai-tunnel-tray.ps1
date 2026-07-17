# AI Tunnel - tray switcher Off / AI / Full / RU-exit (Windows).
# Off/AI/Full run on the main config (AiTunnelCore, selectors via Clash API).
# RU-exit is a SEPARATE config (AiTunnelRuExit): all traffic exits via the RU
# server (stable RU IP) - so switching in/out of it restarts sing-box, it is not
# a selector flip.
# NOTE: keep this file ASCII-only - Windows PowerShell 5.1 reads .ps1 as ANSI
#       without a BOM, so non-ASCII text breaks the parser.

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$api = 'http://127.0.0.1:9090/proxies'
$script:iconCache = @{}

# --- logging: tray actions go to ai-tunnel\tray.log (sing-box itself logs to tunnel.log) ---
$root = Split-Path -Parent $PSScriptRoot
$script:logFile = Join-Path $root 'tray.log'
function Log($msg) {
    try {
        $line = "{0}  {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg
        Add-Content -Path $script:logFile -Value $line -Encoding ASCII -ErrorAction SilentlyContinue
    } catch {}
}
Log 'tray started'

# fast check whether the Clash API port is listening (instant refuse on closed
# localhost port) - so a stopped tunnel doesn't make the UI hang on slow polls
function Api-Up {
    $c = New-Object System.Net.Sockets.TcpClient
    try {
        $iar = $c.BeginConnect('127.0.0.1', 9090, $null, $null)
        if ($iar.AsyncWaitHandle.WaitOne(200)) { $c.EndConnect($iar); return $true }
        return $false
    } catch { return $false } finally { $c.Close() }
}

function Get-Sel($name) {
    if (-not (Api-Up)) { return $null }
    try { return (Invoke-RestMethod -Uri "$api/$name" -TimeoutSec 1).now } catch { return $null }
}

function Set-Mode($aiVal, $restVal) {
    try {
        Invoke-RestMethod -Method Put -Uri "$api/ai"   -Body (@{ name = $aiVal }   | ConvertTo-Json) -ContentType 'application/json' -TimeoutSec 2 | Out-Null
        Invoke-RestMethod -Method Put -Uri "$api/rest" -Body (@{ name = $restVal } | ConvertTo-Json) -ContentType 'application/json' -TimeoutSec 2 | Out-Null
        Log "Set-Mode ai=$aiVal rest=$restVal ok"
    } catch { Log "Set-Mode FAILED ai=$aiVal rest=$restVal : $($_.Exception.Message)" }
}

function Current-Mode {
    if (-not (Api-Up)) { return 'stopped' }
    $a = Get-Sel 'ai'; $r = Get-Sel 'rest'
    # API up but no ai/rest selectors => the RU-exit config is running
    if (-not $a -and -not $r)                   { return 'ruexit' }
    if ($a -eq 'direct'  -and $r -eq 'direct')  { return 'off' }
    if ($a -eq 'gateway' -and $r -eq 'direct')  { return 'ai' }
    if ($a -eq 'gateway' -and $r -eq 'gateway') { return 'full' }
    return 'custom'
}

function Make-Icon($color) {
    if ($script:iconCache.ContainsKey($color.Name)) { return $script:iconCache[$color.Name] }
    $bmp = New-Object System.Drawing.Bitmap 16, 16
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.Clear([System.Drawing.Color]::Transparent)
    $brush = New-Object System.Drawing.SolidBrush $color
    $g.FillEllipse($brush, 2, 2, 12, 12)
    $g.Dispose()
    $icon = [System.Drawing.Icon]::FromHandle($bmp.GetHicon())
    $script:iconCache[$color.Name] = $icon
    return $icon
}

# elevated cmd helper (single UAC prompt per action). Logs schtasks/taskkill
# output to tray.log so failures are visible.
function Run-Elevated($cmdline) {
    Log "exec: $cmdline"
    try {
        Start-Process cmd.exe -ArgumentList "/c ($cmdline) >> `"$script:logFile`" 2>&1" -Verb RunAs -WindowStyle Hidden
    } catch { Log "Run-Elevated FAILED: $($_.Exception.Message)" }
}

# stop both tunnel tasks + orphaned sing-box
function Stop-All {
    Log 'action: Stop-All'
    Run-Elevated 'schtasks /End /TN AiTunnelCore & schtasks /End /TN AiTunnelRuExit & taskkill /F /IM sing-box.exe'
}
# switch to the main (DE/split) config: stop RU-exit, start Core
function Switch-To-Core {
    Log 'action: Switch-To-Core'
    Run-Elevated 'schtasks /End /TN AiTunnelRuExit & taskkill /F /IM sing-box.exe & timeout /t 1 /nobreak & schtasks /Run /TN AiTunnelCore'
}
# switch to RU-exit: stop Core, start RU-exit
function Switch-To-RuExit {
    Log 'action: Switch-To-RuExit'
    Run-Elevated 'schtasks /End /TN AiTunnelCore & taskkill /F /IM sing-box.exe & timeout /t 1 /nobreak & schtasks /Run /TN AiTunnelRuExit'
}

# Off/AI/Full need the Core config. If we are in RU-exit, bring Core back first.
function Set-CoreMode($aiVal, $restVal) {
    if ((Current-Mode) -eq 'ruexit') {
        Switch-To-Core
        Start-Sleep -Seconds 5
    } elseif ((Current-Mode) -eq 'stopped') {
        Run-Elevated 'schtasks /Run /TN AiTunnelCore'
        Start-Sleep -Seconds 4
    }
    Set-Mode $aiVal $restVal
    Refresh-UI
}

$ni = New-Object System.Windows.Forms.NotifyIcon
$menu = New-Object System.Windows.Forms.ContextMenuStrip
$ni.ContextMenuStrip = $menu

$miStatus = $menu.Items.Add('...')
$miStatus.Enabled = $false
$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator)) | Out-Null
$miOff  = $menu.Items.Add('Off - all direct')
$miAI   = $menu.Items.Add('AI - AI services via DE')
$miFull = $menu.Items.Add('Full - all via DE')
$miRu   = $menu.Items.Add('RU-exit - all via RU (stable)')
$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator)) | Out-Null
$miStart = $menu.Items.Add('Start tunnel')
$miStop  = $menu.Items.Add('Stop tunnel')
$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator)) | Out-Null
$miExit  = $menu.Items.Add('Exit (tray)')

function Refresh-UI {
    switch (Current-Mode) {
        'off'     { $ni.Icon = Make-Icon ([System.Drawing.Color]::Gray);        $ni.Text = 'AI Tunnel: Off';     $miStatus.Text = 'Mode: Off - all direct' }
        'ai'      { $ni.Icon = Make-Icon ([System.Drawing.Color]::Gold);        $ni.Text = 'AI Tunnel: AI';      $miStatus.Text = 'Mode: AI - AI via DE' }
        'full'    { $ni.Icon = Make-Icon ([System.Drawing.Color]::LimeGreen);   $ni.Text = 'AI Tunnel: Full';    $miStatus.Text = 'Mode: Full - all via DE' }
        'ruexit'  { $ni.Icon = Make-Icon ([System.Drawing.Color]::DeepSkyBlue); $ni.Text = 'AI Tunnel: RU-exit'; $miStatus.Text = 'Mode: RU-exit - all via RU' }
        'stopped' { $ni.Icon = Make-Icon ([System.Drawing.Color]::Red);         $ni.Text = 'AI Tunnel: stopped'; $miStatus.Text = 'Tunnel stopped' }
        default   { $ni.Icon = Make-Icon ([System.Drawing.Color]::DodgerBlue);  $ni.Text = 'AI Tunnel: custom';  $miStatus.Text = 'Mode: custom' }
    }
}

$miOff.Add_Click({  Log 'click: Off';     Set-CoreMode 'direct'  'direct'  })
$miAI.Add_Click({   Log 'click: AI';      Set-CoreMode 'gateway' 'direct'  })
$miFull.Add_Click({ Log 'click: Full';    Set-CoreMode 'gateway' 'gateway' })
$miRu.Add_Click({   Log 'click: RU-exit'; Switch-To-RuExit; Start-Sleep -Seconds 5; Refresh-UI })
$miStart.Add_Click({ Log 'click: Start'; Run-Elevated 'schtasks /Run /TN AiTunnelCore'; Start-Sleep -Seconds 3; Refresh-UI })
$miStop.Add_Click({ Log 'click: Stop'; Stop-All; Start-Sleep -Seconds 1; Refresh-UI })
$miExit.Add_Click({ $ni.Visible = $false; $ni.Dispose(); [System.Windows.Forms.Application]::Exit() })

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 5000
$timer.Add_Tick({ Refresh-UI })
$timer.Start()

Refresh-UI
$ni.Visible = $true
[System.Windows.Forms.Application]::Run()
