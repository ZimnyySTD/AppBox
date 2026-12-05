@echo off
title AppBox - Starting Alpine Linux
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\appbox.ps1" -Action start
if %ERRORLEVEL% NEQ 0 (
    echo.
    echo AppBox exited with an error. Check logs\appbox.log and logs\qemu-stderr.log for details.
    echo Press any key to exit.
    pause >nul
    exit /b %ERRORLEVEL%
)
