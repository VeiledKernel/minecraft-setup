@echo off
title Minecraft setup - remove
if not exist "%~dp0setup.ps1" (
  echo Please extract the whole ZIP first, then run remove.bat from the extracted folder.
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup.ps1" -Action remove %*
set result=%errorlevel%
echo.
pause
exit /b %result%
