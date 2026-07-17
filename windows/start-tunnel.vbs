' Desktop-shortcut target: bring tunnel + tray up with no window flash.
' Triggers the scheduled tasks (which hold the elevation) from a hidden host.
Set sh = CreateObject("WScript.Shell")
sh.Run "powershell.exe -NoProfile -Command ""Start-ScheduledTask -TaskName AiTunnelCore; Start-Sleep -Seconds 2; Start-ScheduledTask -TaskName AiTunnelTray""", 0, False
