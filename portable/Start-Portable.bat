@echo off
rem Portable launcher entry for Clash Verge Rev (package root).
rem Real logic lives in bin\Start-Portable.ps1.
rem Usage: double-click this bat after extracting the package.
setlocal
set "PS1=%~dp0bin\Start-Portable.ps1"
if not exist "%PS1%" (
  echo [Error] bin\Start-Portable.ps1 not found. Keep the package layout intact.
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%PS1%" %*
exit /b %ERRORLEVEL%
