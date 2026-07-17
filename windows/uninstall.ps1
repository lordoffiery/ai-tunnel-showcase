# Removes AI-tunnel autostart + desktop shortcut. Run in an ADMIN PowerShell
# (or double-click "Uninstall AI Tunnel.cmd" in the repo root - it self-elevates).
$ErrorActionPreference = 'SilentlyContinue'

# stop running instances
schtasks.exe /End /TN AiTunnelCore | Out-Null
schtasks.exe /End /TN AiTunnelRuExit | Out-Null
Stop-ScheduledTask -TaskName 'AiTunnelTray'

Unregister-ScheduledTask -TaskName 'AiTunnelCore' -Confirm:$false
Unregister-ScheduledTask -TaskName 'AiTunnelRuExit' -Confirm:$false
Unregister-ScheduledTask -TaskName 'AiTunnelTray' -Confirm:$false

# remove desktop shortcut
Remove-Item (Join-Path ([Environment]::GetFolderPath('Desktop')) 'AI Tunnel.lnk') -Force

# in case sing-box is still alive
Get-Process sing-box -ErrorAction SilentlyContinue | Stop-Process -Force

Write-Host 'Removed: tasks AiTunnelCore/AiTunnelTray, desktop shortcut, sing-box stopped.'
