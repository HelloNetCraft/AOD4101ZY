# Host Environment Check for Airtel Zyxel NR7002 / AOD4101ZYR Toolkit (Windows)
$ErrorActionPreference = "Stop"

Write-Host "=== Windows Host Environment Check ===" -ForegroundColor Cyan

$py = Get-Command python -ErrorAction SilentlyContinue
if (-not $py) { $py = Get-Command python3 -ErrorAction SilentlyContinue }
if ($py) {
    $ver = & $py.Source --version 2>&1
    Write-Host "[OK] Python: $ver ($($py.Source))" -ForegroundColor Green
} else {
    Write-Host "[MISS] Python 3.8+ not found. Install via https://www.python.org/downloads/ or 'winget install Python.Python.3.12'" -ForegroundColor Red
    exit 1
}

$ssh = Get-Command ssh -ErrorAction SilentlyContinue
if ($ssh) {
    $sshVer = & $ssh.Source -V 2>&1
    Write-Host "[OK] OpenSSH Client: $sshVer ($($ssh.Source))" -ForegroundColor Green
} else {
    Write-Host "[MISS] OpenSSH Client not found. Enable via Settings -> System -> Optional Features -> OpenSSH Client" -ForegroundColor Red
    exit 1
}

$ip = if ($args.Count -ge 1) { $args[0] } else { "192.168.0.1" }
$reachable = Test-NetConnection -ComputerName $ip -WarningAction SilentlyContinue
Write-Host "[INFO] Target $ip PingSucceeded=$($reachable.PingSucceeded)" -ForegroundColor Yellow
exit 0
