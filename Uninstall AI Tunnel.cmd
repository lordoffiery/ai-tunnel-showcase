@echo off
REM Double-click to remove AI Tunnel autostart + desktop shortcut. Self-elevates (UAC).
powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process powershell -Verb RunAs -ArgumentList '-NoProfile -ExecutionPolicy Bypass -NoExit -File \"%~dp0windows\uninstall.ps1\"'"
