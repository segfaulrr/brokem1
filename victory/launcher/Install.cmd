@echo off
rem Victory Launcher - one-click installer. Downloads the installer script and runs it.
setlocal
title Victory Launcher - install
set "PS1=%TEMP%\victory-launcher-install.ps1"
set "URL=https://raw.githubusercontent.com/segfaulrr/brokem1/claude/crez-engineering-spec-4qhchj/victory/launcher/Install.ps1"
echo.
echo   Downloading installer...
curl -L -s -o "%PS1%" "%URL%"
if not exist "%PS1%" (
  echo   curl failed, trying PowerShell...
  powershell -NoProfile -ExecutionPolicy Bypass -Command "[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; Invoke-WebRequest '%URL%' -OutFile '%PS1%' -UseBasicParsing"
)
if not exist "%PS1%" (
  echo   Could not download the installer. Check your internet connection.
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%PS1%" %1
echo.
pause
endlocal
