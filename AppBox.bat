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
echo   4. Open Apps Folder (Drop .AppImage files here)
echo   5. Edit Config (RAM, CPU Cores, Display)
echo   6. Exit
echo.
set /p choice=Select an option [1-6]: 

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
    if not exist "%~dp0apps" mkdir "%~dp0apps"
    start "" "%~dp0apps"
    goto menu
)
if "%choice%"=="5" (
    start "" notepad.exe "%~dp0config.ini"
    goto menu
)
if "%choice%"=="6" (
    exit /b 0
)

goto menu
