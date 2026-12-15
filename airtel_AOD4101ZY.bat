@echo off
setlocal EnableExtensions
cd /d "%~dp0"

set "ODU_IP=192.168.0.1"
set "ODU_USER=admin"
set "AUTO_YES=0"
set "EXTRA_ARGS="

:parse_args
if "%~1"=="" goto args_done
if /I "%~1"=="--ip" (
    set "ODU_IP=%~2"
    shift & shift
    goto parse_args
)
if /I "%~1"=="--user" (
    set "ODU_USER=%~2"
    shift & shift
    goto parse_args
)
if /I "%~1"=="--yes" set "AUTO_YES=1"
if /I "%~1"=="--help" goto show_help
if /I "%~1"=="-h" goto show_help
set "EXTRA_ARGS=%EXTRA_ARGS% %1"
shift
goto parse_args

:show_help
echo.
echo Usage: airtel_AOD4101ZY.bat [--ip 192.168.0.1] [--user admin] [--sim auto^|1^|0] [--apn APN] [--dry-run] [--yes]
echo.
echo Automated end-to-end installer for Airtel Zyxel NR7002 / AOD4101ZYR (MitraStar F4101^):
echo   - Asks for your ODU admin password ONCE at the start (single-session SSH_ASKPASS)
echo   - Unlocks LAN SSH (TCP 22) via RemMagSSH.cgi if closed
echo   - Verifies exact NR7002 / AOD4101ZYR compatibility
echo   - Saves a verified local SHA-256 backup into .\backups\
echo   - Deploys OpenWrt customisation, 464XLAT/dual-stack, AN8855 ACL uncap, LuCI ^& SMS Gateway
echo   - Verifies live connectivity, LuCI, ACS safety, and SMS API
echo.
exit /b 0

:args_done
echo ============================================================================
echo  Airtel Zyxel NR7002 / AOD4101ZYR - Automatic OpenWrt Customisation ^& SMS
echo  NOTE: Provided strictly for educational and hardware research purposes.
echo  Target IP: %ODU_IP%   User: %ODU_USER%
echo ============================================================================
echo.

set "PY_CMD="
where python >nul 2>&1 && set "PY_CMD=python"
if not defined PY_CMD (
    where python3 >nul 2>&1 && set "PY_CMD=python3"
)
if not defined PY_CMD (
    echo [ERROR] Python 3.8+ not found in PATH.
    echo         Install from https://www.python.org/downloads/ or run: winget install Python.Python.3.12
    pause
    exit /b 1
)

where ssh >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Windows OpenSSH Client ^(ssh.exe^) not found.
    echo         Enable it in Settings ^> System ^> Optional Features ^> OpenSSH Client.
    pause
    exit /b 1
)

%PY_CMD% odu.py --ip "%ODU_IP%" --user "%ODU_USER%" auto%EXTRA_ARGS%
set "RC=%errorlevel%"

echo.
if "%RC%"=="0" (
    echo ============================================================================
    echo  SUCCESS: OpenWrt Customisation ^& SMS Gateway deployed on %ODU_IP%
    echo  OpenWrt LuCI : http://%ODU_IP%/   ^(or https://%ODU_IP%/^)
    echo  SMS Gateway  : http://%ODU_IP%/cgi-bin/luci/admin/modem/sms
    echo  Airtel WebUI : https://%ODU_IP%:8443/
    echo  Backups      : %CD%\backups\
    echo ============================================================================
) else (
    echo [FAILED] Exit code %RC%. See errors above. Check .\backups\ for any saved backup.
)
echo.
if "%AUTO_YES%"=="0" pause
exit /b %RC%
