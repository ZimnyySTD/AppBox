@echo off
setlocal enabledelayedexpansion
title AppBox Launcher

:menu
cls
echo ============================================
echo              AppBox Launcher
echo     Portable Alpine Linux GUI Environment
echo ============================================
echo.
echo   1. First-Time Setup (Add QEMU to User PATH + Create Disk)
echo   2. Install Alpine Linux (Boot from ISO to Virtual Disk)
echo   3. Start AppBox (Boot Installed Alpine Linux)
echo   4. SSH into AppBox (Port 2222, user: appbox)
echo   5. Open Apps Folder (Drop .AppImage files here)
echo   6. Edit Config (RAM, CPU Cores, Display)
echo   7. Open Logs Folder (Troubleshooting)
echo   8. Exit
echo.
set /p choice=Select an option [1-8]: 

if "%choice%"=="1" (
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\appbox.ps1" -Action setup
    pause
    goto menu
)
if "%choice%"=="2" (
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\appbox.ps1" -Action install
    pause
    goto menu
)
if "%choice%"=="3" (
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\appbox.ps1" -Action start
    pause
    goto menu
)
if "%choice%"=="4" (
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\appbox.ps1" -Action ssh
    pause
    goto menu
)
if "%choice%"=="5" (
    if not exist "%~dp0apps" mkdir "%~dp0apps"
    start "" "%~dp0apps"
    goto menu
)
if "%choice%"=="6" (
    start "" notepad.exe "%~dp0config.ini"
    goto menu
)
if "%choice%"=="7" (
    if not exist "%~dp0logs" mkdir "%~dp0logs"
    start "" "%~dp0logs"
    goto menu
)
if "%choice%"=="8" (
    exit /b 0
)

goto menu
