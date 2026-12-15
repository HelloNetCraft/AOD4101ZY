@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0"

set "ODU_IP=192.168.0.1"
set "ODU_USER=admin"
set "SIM_MODE=auto"
set "VOIP_FLAG="
set "DRY_RUN=0"
set "AUTO_YES=0"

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
if /I "%~1"=="--sim" (
    set "SIM_MODE=%~2"
    shift & shift
    goto parse_args
)
if /I "%~1"=="--with-voip" (
    set "VOIP_FLAG=--with-voip"
    shift
    goto parse_args
)
if /I "%~1"=="--dry-run" (
    set "DRY_RUN=1"
    shift
    goto parse_args
)
if /I "%~1"=="--yes" (
    set "AUTO_YES=1"
    shift
    goto parse_args
)
if /I "%~1"=="--help" goto show_help
if /I "%~1"=="-h" goto show_help
echo [ERROR] Unknown option: %~1
goto show_help_err

:show_help
echo.
echo Usage: airtel_AOD4101ZY.bat [--ip 192.168.0.1] [--user admin] [--sim auto^|1^|0] [--with-voip] [--dry-run] [--yes]
echo.
echo Automated end-to-end installer for Airtel Zyxel NR7002 / AOD4101ZYR (MitraStar F4101^):
echo   1. Checks Windows Python 3.8+, OpenSSH client, and ODU LAN reachability
echo   2. Automatically unlocks LAN SSH (TCP 22) via RemMagSSH.cgi if closed
echo   3. Validates exact NR7002 / AOD4101ZYR hardware/firmware compatibility
echo   4. Takes a mandatory SHA-256 verified backup into .\backups\
echo   5. Deploys OpenWrt customisation, 464XLAT/dual-stack, AN8855 ACL uncap, LuCI ^& SMS Gateway
echo   6. Optionally configures SIM slot (--sim auto^|1^|0) and LAN VoIP (--with-voip)
echo   7. Verifies live connectivity, LuCI, ACS safety, and SMS API
echo.
exit /b 0

:show_help_err
echo Run "airtel_AOD4101ZY.bat --help" for usage.
exit /b 1

:args_done
echo ============================================================================
echo  Airtel Zyxel NR7002 / AOD4101ZYR - Automatic OpenWrt ^& SMS Setup
echo  Target IP: %ODU_IP%   User: %ODU_USER%   SIM Mode: %SIM_MODE%
echo ============================================================================
echo.

REM Resolve Python 3 command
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

echo [Step 1/6] Running host ^& ODU doctor preflight...
%PY_CMD% odu.py --ip "%ODU_IP%" --user "%ODU_USER%" doctor
if errorlevel 1 (
    echo [ERROR] Host preflight failed.
    pause
    exit /b 1
)

echo.
echo [Step 2/6] Checking SSH port 22 on %ODU_IP%...
%PY_CMD% -c "import socket, sys; s=socket.socket(); s.settimeout(2); sys.exit(0 if s.connect_ex((sys.argv[1], 22))==0 else 1)" "%ODU_IP%"
if errorlevel 1 (
    echo [INFO] SSH TCP 22 is closed. Running stock WebUI LAN SSH unlock ^(RemMagSSH.cgi^)...
    if "%DRY_RUN%"=="1" (
        %PY_CMD% odu.py --ip "%ODU_IP%" --user "%ODU_USER%" unlock
    ) else (
        %PY_CMD% odu.py --ip "%ODU_IP%" --user "%ODU_USER%" unlock --apply
        if errorlevel 1 (
            echo [INFO] HTTP unlock did not succeed; retrying over HTTPS...
            %PY_CMD% odu.py --ip "%ODU_IP%" --user "%ODU_USER%" unlock --https --apply
            if errorlevel 1 (
                echo [ERROR] Could not enable SSH on %ODU_IP%. Verify WebUI admin password and LAN connection.
                pause
                exit /b 1
            )
        )
    )
) else (
    echo [OK] SSH TCP 22 is already OPEN on %ODU_IP%.
)

if "%DRY_RUN%"=="1" (
    echo.
    echo [DRY-RUN] Previewing deployment manifest without modifying %ODU_IP%...
    %PY_CMD% odu.py --ip "%ODU_IP%" --user "%ODU_USER%" deploy %VOIP_FLAG%
    exit /b %errorlevel%
)

if "%AUTO_YES%"=="0" (
    echo.
    echo Ready to validate hardware compatibility, back up %ODU_IP%, and deploy OpenWrt customisation ^& SMS.
    set /p CONFIRM_GO="Continue? [Y/N]: "
    if /I not "!CONFIRM_GO!"=="Y" (
        echo Cancelled by user. No device changes were made.
        exit /b 0
    )
)

echo.
echo [Step 3/6] Verifying exact NR7002 / AOD4101ZYR hardware ^& firmware identity...
%PY_CMD% odu.py --ip "%ODU_IP%" --user "%ODU_USER%" discover
if errorlevel 1 (
    echo [ABORTED] Target device failed hardware/firmware compatibility verification.
    pause
    exit /b 1
)

echo.
echo [Step 4/6] Creating mandatory local SHA-256 verified backup...
%PY_CMD% odu.py --ip "%ODU_IP%" --user "%ODU_USER%" backup
if errorlevel 1 (
    echo [ABORTED] Backup failed. Stopping before making any modifications.
    pause
    exit /b 1
)

if /I not "%SIM_MODE%"=="auto" (
    echo.
    echo [INFO] Configuring persistent SIM mode ^(%SIM_MODE%^)...
    %PY_CMD% odu.py --ip "%ODU_IP%" --user "%ODU_USER%" configure --sim-mode "%SIM_MODE%" --apply
    if errorlevel 1 (
        echo [WARN] Failed writing /etc/universal_cpe.conf; continuing with deploy...
    )
)

echo.
echo [Step 5/6] Deploying OpenWrt scripts, LuCI pages, dual-stack ^& SMS Gateway...
%PY_CMD% odu.py --ip "%ODU_IP%" --user "%ODU_USER%" deploy %VOIP_FLAG% --apply
if errorlevel 1 (
    echo [ERROR] Deployment failed. Use .\backups\ archive with "odu.py rollback" if needed.
    pause
    exit /b 1
)

echo.
echo [Step 6/6] Running end-to-end live verification...
%PY_CMD% odu.py --ip "%ODU_IP%" --user "%ODU_USER%" verify
set "V_RC=%errorlevel%"

echo.
echo ============================================================================
if "%V_RC%"=="0" (
    echo  SUCCESS: Airtel Zyxel AOD4101ZYR setup ^& verification passed!
) else (
    echo  COMPLETED WITH WARNINGS ^(verify exit code %V_RC%^) - check output above.
)
echo  OpenWrt LuCI : http://%ODU_IP%/   ^(or https://%ODU_IP%/^)
echo  SMS Gateway  : http://%ODU_IP%/cgi-bin/luci/admin/modem/sms
echo  Airtel WebUI : https://%ODU_IP%:8443/
echo  Backups      : %CD%\backups\
echo ============================================================================
echo.
if "%AUTO_YES%"=="0" pause
exit /b %V_RC%
