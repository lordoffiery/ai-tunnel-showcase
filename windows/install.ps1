# Sets up AI-tunnel autostart on Windows + a desktop shortcut. Run in an ADMIN PowerShell
# (or just double-click "Install AI Tunnel.cmd" in the repo root - it self-elevates).
#   AiTunnelCore - sing-box (elevated) at logon = the tunnel itself.
#   AiTunnelTray - tray switcher Off/AI/Full (normal rights).
# NOTE: ASCII-only on purpose - Windows PowerShell 5.1 reads .ps1 as ANSI without a BOM.

$ErrorActionPreference = 'Stop'

$root  = Split-Path -Parent $PSScriptRoot          # the ai-tunnel folder
$exe   = Join-Path $root 'sing-box.exe'
$cfg   = Join-Path $root 'singbox-profile.json'
$tray  = Join-Path $PSScriptRoot 'ai-tunnel-tray.ps1'
$vbs     = Join-Path $PSScriptRoot 'run-core-hidden.vbs'
$trayVbs = Join-Path $PSScriptRoot 'run-tray-hidden.vbs'
$startVbs = Join-Path $PSScriptRoot 'start-tunnel.vbs'
$ruexitVbs = Join-Path $PSScriptRoot 'run-ruexit-hidden.vbs'
$ruexitCfg = Join-Path $root 'singbox-ruexit.json'
$user  = "$env:USERDOMAIN\$env:USERNAME"

foreach ($p in @($exe, $cfg, $tray, $vbs, $trayVbs, $startVbs, $ruexitVbs, $ruexitCfg)) {
    if (-not (Test-Path $p)) { throw "file not found: $p" }
}

# stop any prior instances before re-setup. NOTE: schtasks /End ends the task
# but leaves its child (sing-box / tray powershell) ORPHANED and alive - so we
# also kill those directly, otherwise the tray ends up duplicated.
# /End may fail if a task doesn't exist yet (first install) - swallow it so
# $ErrorActionPreference='Stop' doesn't abort the install on a harmless error.
try { schtasks.exe /End /TN AiTunnelCore   2>&1 | Out-Null } catch {}
try { schtasks.exe /End /TN AiTunnelRuExit 2>&1 | Out-Null } catch {}
try { schtasks.exe /End /TN AiTunnelTray   2>&1 | Out-Null } catch {}
Start-Sleep -Seconds 1
Get-Process sing-box -ErrorAction SilentlyContinue | Stop-Process -Force
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
    Where-Object { $_.CommandLine -like '*ai-tunnel-tray*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force }

$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
    -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1) -ExecutionTimeLimit ([TimeSpan]::Zero)

# --- core: sing-box elevated at logon, launched hidden via VBScript (no console window) ---
$coreAction    = New-ScheduledTaskAction -Execute 'wscript.exe' -Argument "`"$vbs`"" -WorkingDirectory $root
$coreTrigger   = New-ScheduledTaskTrigger -AtLogOn -User $user
$corePrincipal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
Register-ScheduledTask -TaskName 'AiTunnelCore' -Action $coreAction -Trigger $coreTrigger `
    -Principal $corePrincipal -Settings $settings -Force | Out-Null
Write-Host 'AiTunnelCore registered (tunnel, elevated at logon)'

# --- RU-exit: sing-box via RU server as exit point (on-demand from tray, NO autostart) ---
# Not started at logon (default is Core/DE); tray switches into it on demand.
$ruexitAction    = New-ScheduledTaskAction -Execute 'wscript.exe' -Argument "`"$ruexitVbs`"" -WorkingDirectory $root
$ruexitPrincipal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
Register-ScheduledTask -TaskName 'AiTunnelRuExit' -Action $ruexitAction `
    -Principal $ruexitPrincipal -Settings $settings -Force | Out-Null
Write-Host 'AiTunnelRuExit registered (RU-exit mode, on-demand)'

# --- tray: Off/AI/Full switcher, launched hidden via VBScript (no flash) ---
$trayAction    = New-ScheduledTaskAction -Execute 'wscript.exe' -Argument "`"$trayVbs`""
$trayTrigger   = New-ScheduledTaskTrigger -AtLogOn -User $user
$trayPrincipal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
Register-ScheduledTask -TaskName 'AiTunnelTray' -Action $trayAction -Trigger $trayTrigger `
    -Principal $trayPrincipal -Settings $settings -Force | Out-Null
Write-Host 'AiTunnelTray registered (tray icon at logon)'

# --- desktop shortcut: one click brings tunnel + tray up (no UAC - tasks hold the rights) ---
$desktop = [Environment]::GetFolderPath('Desktop')
$wsh = New-Object -ComObject WScript.Shell
$sc = $wsh.CreateShortcut((Join-Path $desktop 'AI Tunnel.lnk'))
$sc.TargetPath = 'wscript.exe'
$sc.Arguments  = "`"$startVbs`""
$sc.WorkingDirectory = $root
$sc.IconLocation = "$exe,0"
$sc.Description = 'Start AI Tunnel (core + tray)'
$sc.Save()
Write-Host 'Desktop shortcut "AI Tunnel" created'

# --- start now, without waiting for re-login ---
Start-ScheduledTask -TaskName 'AiTunnelCore'
Start-Sleep -Seconds 2
Start-ScheduledTask -TaskName 'AiTunnelTray'
Write-Host ''
Write-Host 'Done. Tunnel + tray are up now and will auto-start at every login.'
Write-Host 'Default mode is AI. Use the tray icon to switch Off / AI / Full.'
