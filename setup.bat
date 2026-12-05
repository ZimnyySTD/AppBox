@echo off
title AppBox - First-Time Setup
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\appbox.ps1" -Action setup
if %ERRORLEVEL% NEQ 0 (
    echo.
    echo Setup encountered an issue. Press any key to exit.
    pause >nul
    exit /b %ERRORLEVEL%
)
echo.
pause
