@echo off
REM Installs the AI-tunnel client probe on Windows (home PC, no corp network).
REM 1) ensures an SSH key exists (for pushing metrics to RU),
REM 2) registers a Scheduled Task running probe.ps1 every 1 minute.
REM ASCII-only. Run by double-click (no admin needed for a per-user task).
setlocal
set HERE=%~dp0
set KEYDIR=%USERPROFILE%\.ssh
set KEY=%KEYDIR%\id_ed25519

if not exist "%KEYDIR%" mkdir "%KEYDIR%"
if not exist "%KEY%" (
  echo No SSH key found - generating one...
  ssh-keygen -t ed25519 -N "" -f "%KEY%" -C "win-home-probe"
  echo.
  echo ================================================================
  echo  SEND THIS PUBLIC KEY so it can be added to RU authorized_keys:
  echo ================================================================
  type "%KEY%.pub"
  echo ================================================================
  echo  Until the key is added on RU, the probe will run but cannot push.
  echo.
)

echo Registering Scheduled Task "AiTunnelProbe" (every 1 min, hidden)...
REM run via wscript+VBS so no PowerShell window flashes every minute
schtasks /create /tn "AiTunnelProbe" /sc minute /mo 1 /f ^
  /tr "wscript \"%HERE%run-probe-hidden.vbs\"" >nul
if %errorlevel%==0 (echo OK - task registered) else (echo FAILED to register task)

echo Running once now (test, visible)...
powershell -NoProfile -ExecutionPolicy Bypass -File "%HERE%probe.ps1"
echo Done. Check Grafana: client_ru / client_de for host = %COMPUTERNAME%
pause
