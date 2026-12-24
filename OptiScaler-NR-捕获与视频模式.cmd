@echo off
chcp 65001 >nul
cd /d "%~dp0"
start "" "%~dp0OptiScaler-NR-Capture.exe" --preset 3d_anime --monitor
