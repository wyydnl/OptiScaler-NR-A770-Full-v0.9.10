@echo off
cd /d "%~dp0"
if "%~1"=="" (
    powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File "%~dp0A770-Small-Manager.ps1"
) else (
    powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File "%~dp0A770-Small-Manager.ps1" -InitialTarget "%~1"
)
if errorlevel 1 pause
