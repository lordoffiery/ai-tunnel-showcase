' Launches sing-box with a hidden window (no console on screen).
' Window mode 0 = hidden; waitOnReturn True = this script stays alive while
' sing-box runs, so the Scheduled Task can stop the whole tree via /End.
Set fso = CreateObject("Scripting.FileSystemObject")
scriptDir = fso.GetParentFolderName(WScript.ScriptFullName)   ' ...\ai-tunnel\windows
root = fso.GetParentFolderName(scriptDir)                     ' ...\ai-tunnel
exe = root & "\sing-box.exe"
cfg = root & "\singbox-profile.json"
Set sh = CreateObject("WScript.Shell")
' Disable quic-go GSO on Windows: GSO + UDP burst (e.g. Telegram opening many
' conns at once) causes "wsasend: system lacked sufficient buffer space"
' and drops connections on bursts. Disabling GSO fixes it on Windows.
sh.Environment("Process")("QUIC_GO_DISABLE_GSO") = "true"
sh.CurrentDirectory = root
sh.Run """" & exe & """ run -c """ & cfg & """", 0, True
