<#PSScriptInfo
.VERSION 1.0
.AUTHOR portable-wrapper
#>
<#
.SYNOPSIS
  Clash Verge Rev portable launcher (env-var shim + data/ folder setup).
.DESCRIPTION
  Run from the package root via Start-Portable.bat. This script lives in bin/.
  Redirects APPDATA / LOCALAPPDATA / WEBVIEW2_USER_DATA_FOLDER into the
  data/ folder next to bin/ and creates the portable layout
  (Roaming/<APP_ID>, Local, EBWebView, Tauri). Process-local only, the
  system environment is not modified.
  Usage: keep the package layout (bin\Start-Portable.ps1 plus the two root
  bat files) and run Start-Portable.bat, or:
  powershell -ExecutionPolicy Bypass -File .\bin\Start-Portable.ps1
.PARAMETER ExeName
  Main exe file name, auto-detects clash-verge.exe / Clash Verge.exe by default
.PARAMETER DataDir
  Portable data folder name, default data (<package root>\data)
.PARAMETER DryRun
  Print resolved paths without launching (troubleshooting)
.PARAMETER Admin
  Relaunch this script elevated (UAC prompt, needed for TUN); runs directly if already admin
.EXAMPLE
  .\bin\Start-Portable.ps1 -DryRun
#>
[CmdletBinding()]
param(
  [string]$ExeName = "",
  [string]$DataDir = "data",
  [switch]$DryRun,
  [switch]$Admin
)

$ErrorActionPreference = "Stop"
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}
$AppId = "io.github.clash-verge-rev.clash-verge-rev"
$Bin = $PSScriptRoot
if (-not $Bin) { $Bin = Split-Path -Parent $MyInvocation.MyCommand.Path }
if (-not $Bin) { throw "Cannot locate the script directory; run this script from a file." }
$Root = Split-Path -Parent $Bin
if (-not $Root) { throw "Cannot locate the package root; keep Start-Portable.ps1 inside the bin folder." }
if (-not $DataDir) { $DataDir = "data" }

# 0. Elevate on demand (TUN needs admin; same-user UAC elevation inherits env, and everything here is package-relative)
if ($Admin) {
  $me = [Security.Principal.WindowsPrincipal]([Security.Principal.WindowsIdentity]::GetCurrent())
  if (-not $me.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $cmd = "-NoProfile -ExecutionPolicy Bypass -File " + '"' + $PSCommandPath + '"'
    if ($ExeName) { $cmd += ' -ExeName "' + $ExeName + '"' }
    if ($DataDir -ne "data") { $cmd += ' -DataDir "' + $DataDir + '"' }
    if ($DryRun) { $cmd += " -DryRun" }
    foreach ($a in $args) { $cmd += " " + $a }
    if ($DryRun) {
      Write-Host "[ADMIN-DRYRUN] non-admin, would relaunch elevated:"
      Write-Host "  powershell $cmd"
      return
    }
    Start-Process -FilePath "powershell" -ArgumentList $cmd -Verb RunAs -WorkingDirectory $Root
    return
  }
}

# 1. Locate the main exe
$candidates = @()
if ($ExeName) { $candidates += $ExeName }
$candidates += "clash-verge.exe", "Clash Verge.exe"
$Exe = $null
foreach ($c in $candidates) {
  $p = Join-Path $Bin $c
  if (Test-Path -LiteralPath $p) { $Exe = $p; break }
}
if (-not $Exe) {
  Write-Host "[Error] main exe not found in bin: $($candidates -join ' / ')" -ForegroundColor Red
  Write-Host "Keep the package layout intact (clash-verge.exe and Start-Portable.ps1 in bin)."
  exit 1
}

# 2. Create portable data folders (data/ mirrors a Windows profile:
#    data/Roaming/<APP_ID> is the app home the patched build reads;
#    data/Tauri holds Tauri-owned app dirs via appDirectoriesOverride)
$Data = Join-Path $Root $DataDir
$Roaming = Join-Path $Data "Roaming"
$AppHome = Join-Path $Roaming $AppId
$Local = Join-Path $Data "Local"
$WebView = Join-Path $Data "EBWebView"
$Tauri = Join-Path $Data "Tauri"
foreach ($d in @($AppHome, $Local, $WebView, $Tauri)) {
  if (-not (Test-Path -LiteralPath $d)) {
    New-Item -ItemType Directory -Path $d | Out-Null
  }
}

# 3. Redirect (process-local, Windows only)
$env:APPDATA = $Roaming
$env:LOCALAPPDATA = $Local
$env:WEBVIEW2_USER_DATA_FOLDER = $WebView

Write-Host ""
Write-Host "[Portable mode]" -ForegroundColor Green
Write-Host "  root     : $Root"
Write-Host "  exe      : $Exe"
Write-Host "  data     : $(Join-Path $env:APPDATA $AppId)"
Write-Host "  Tauri    : $Tauri"
Write-Host "  cache    : $env:LOCALAPPDATA"
Write-Host "  WebView  : $env:WEBVIEW2_USER_DATA_FOLDER"
Write-Host ""

if ($DryRun) {
  Write-Host "[DRYRUN] main exe not launched."
  return
}

# 4. Launch (forward extra args)
if ($args.Count -eq 0) {
  Start-Process -FilePath $Exe -WorkingDirectory $Bin
} else {
  Start-Process -FilePath $Exe -ArgumentList $args -WorkingDirectory $Bin
}
