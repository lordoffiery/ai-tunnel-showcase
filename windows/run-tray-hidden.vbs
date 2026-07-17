' Launches the tray switcher hidden (no PowerShell window).
' Window mode 0 = hidden; waitOnReturn True keeps this alive so the
' Scheduled Task can stop the tray via /End.
Set fso = CreateObject("Scripting.FileSystemObject")
scriptDir = fso.GetParentFolderName(WScript.ScriptFullName)   ' ...\ai-tunnel\windows
root = fso.GetParentFolderName(scriptDir)                     ' ...\ai-tunnel
tray = scriptDir & "\ai-tunnel-tray.ps1"
Set sh = CreateObject("WScript.Shell")
sh.CurrentDirectory = root
sh.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -File """ & tray & """", 0, True
