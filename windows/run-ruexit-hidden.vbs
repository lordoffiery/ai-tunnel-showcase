' Launches sing-box with the RU-exit profile, hidden window (no console).
' Window mode 0 = hidden; waitOnReturn True keeps this script alive while
' sing-box runs, so the Scheduled Task can stop the whole tree via /End.
Set fso = CreateObject("Scripting.FileSystemObject")
scriptDir = fso.GetParentFolderName(WScript.ScriptFullName)   ' ...\ai-tunnel\windows
root = fso.GetParentFolderName(scriptDir)                     ' ...\ai-tunnel
exe = root & "\sing-box.exe"
cfg = root & "\singbox-ruexit.json"
Set sh = CreateObject("WScript.Shell")
' Disable quic-go GSO on Windows (see run-core-hidden.vbs) - fixes wsasend
' ENOBUFS on UDP bursts.
sh.Environment("Process")("QUIC_GO_DISABLE_GSO") = "true"
sh.CurrentDirectory = root
sh.Run """" & exe & """ run -c """ & cfg & """", 0, True
