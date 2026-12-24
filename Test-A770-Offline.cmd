@echo off
setlocal
cd /d "%~dp0"
if not exist "%~dp0logs\tmp" mkdir "%~dp0logs\tmp"
set "TEMP=%~dp0logs\tmp"
set "TMP=%~dp0logs\tmp"
if exist "%~dp0offline_test_out" rmdir /s /q "%~dp0offline_test_out"
"%~dp0preflight\NrOfflineCheck.exe" "%~dp0payload\nr-intel\small\nrvk_bridge.dll" "%~dp0payload\nr-intel\small\manifest" "%~dp0preflight" "%~dp0offline_test_out" 320 320 640 640 0
echo Exit code: %errorlevel%
pause
