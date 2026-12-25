@echo off
title Minecraft setup - backup
if not exist "%~dp0setup.ps1" (
  echo Please extract the whole ZIP first, then run backup.bat from the extracted folder.
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup.ps1" -Action backup %*
set result=%errorlevel%
echo.
pause
exit /b %result%
