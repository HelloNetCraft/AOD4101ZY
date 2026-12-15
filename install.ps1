# Guided Windows Installer Launcher for Airtel Zyxel NR7002 / AOD4101ZYR
param(
    [string]$Ip = "192.168.0.1",
    [string]$User = "admin",
    [string]$Action = ""
)

$ErrorActionPreference = "Stop"
Set-Location -Path $PSScriptRoot

& "$PSScriptRoot\scripts\windows\check_env.ps1" $Ip
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

if ($Action -eq "") {
    Write-Host ""
    Write-Host "Airtel Zyxel NR7002 / AOD4101ZYR OpenWrt Toolkit" -ForegroundColor Cyan
    Write-Host "  1) Doctor / Preflight check (read-only)"
    Write-Host "  2) Discover & verify ODU hardware/firmware (read-only)"
    Write-Host "  3) Enable LAN SSH on stock firmware (RemMagSSH.cgi)"
    Write-Host "  4) Create verified ODU backup to backups/"
    Write-Host "  5) Deploy OpenWrt scripts + LuCI + SMS Gateway (--apply)"
    Write-Host "  6) Deploy + include optional LAN VoIP PBX (--with-voip --apply)"
    Write-Host "  7) Verify live ODU state"
    Write-Host "  8) Collect redacted diagnostics"
    Write-Host "  Q) Quit"
    $choice = Read-Host "Select action"
} else {
    $choice = $Action
}

switch ($choice) {
    "1" { python odu.py --ip $Ip --user $User doctor }
    "2" { python odu.py --ip $Ip --user $User discover }
    "3" { python odu.py --ip $Ip --user $User unlock --apply }
    "4" { python odu.py --ip $Ip --user $User backup }
    "5" { python odu.py --ip $Ip --user $User deploy --apply }
    "6" { python odu.py --ip $Ip --user $User deploy --with-voip --apply }
    "7" { python odu.py --ip $Ip --user $User verify }
    "8" { python odu.py --ip $Ip --user $User diagnostics }
    "Q" { exit 0 }
    "q" { exit 0 }
    default { Write-Host "Unknown choice: $choice" -ForegroundColor Red; exit 1 }
}
exit $LASTEXITCODE
