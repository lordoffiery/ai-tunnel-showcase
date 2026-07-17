@echo off
REM Double-click to install AI Tunnel: autostart (core + tray) + desktop shortcut.
REM Self-elevates to admin (UAC prompt), then runs windows\install.ps1.
powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process powershell -Verb RunAs -ArgumentList '-NoProfile -ExecutionPolicy Bypass -NoExit -File \"%~dp0windows\install.ps1\"'"
