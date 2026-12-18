@echo off
rem Portable launcher entry, elevated: delegates to bin\Start-Portable.ps1 -Admin (one UAC prompt, for TUN).
setlocal
set "PS1=%~dp0bin\Start-Portable.ps1"
if not exist "%PS1%" (
  echo [Error] bin\Start-Portable.ps1 not found. Keep the package layout intact.
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%PS1%" -Admin %*
exit /b %ERRORLEVEL%
