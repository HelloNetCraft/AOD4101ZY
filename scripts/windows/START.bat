@echo off
setlocal
cd /d "%~dp0..\.."
where powershell >nul 2>&1
if errorlevel 1 (
    echo PowerShell not found. Run: python odu.py doctor
    pause
    exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1"
if errorlevel 1 pause
