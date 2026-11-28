@echo off
rem Victory Launcher - double-click entry point.
rem Put this folder inside the VIctory tree, e.g. D:\victory\VIctoryUnified-DLSS\launcher\
setlocal
set "HERE=%~dp0"
title Victory Launcher
powershell -NoProfile -ExecutionPolicy Bypass -File "%HERE%Victory-Launcher.ps1"
if errorlevel 1 (
  echo.
  echo Launcher stopped with an error. The window stays open so you can read it.
  pause
)
endlocal
