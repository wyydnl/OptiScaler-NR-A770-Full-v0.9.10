@echo off
rem Build OptiScaler-NR-A770-启动器.exe (native Win32 launcher, static CRT).
rem Requires Visual Studio 2022 Build Tools (C++).
setlocal
chcp 65001 >nul
set "ROOT=%~dp0.."

if defined A770_VCVARS (
    call "%A770_VCVARS%"
) else (
    call "C:\Program Files\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat"
)
if errorlevel 1 exit /b 1

set "SRC_DIR=%ROOT%\src\launcher"
set "OUT=%ROOT%\OptiScaler-NR-A770-启动器.exe"

if not exist "%ROOT%\build" mkdir "%ROOT%\build"
rc /nologo /utf-8 /fo"%ROOT%\build\ops_launcher.res" "%SRC_DIR%\ops_launcher.rc"
if errorlevel 1 exit /b 1

cl /nologo /std:c++17 /O2 /EHsc /MT /utf-8 /DUNICODE /D_UNICODE ^
  "%SRC_DIR%\ops_launcher.cpp" "%ROOT%\build\ops_launcher.res" ^
  /Fo"%ROOT%\build\\" /Fe"%OUT%" ^
  /link /SUBSYSTEM:WINDOWS shell32.lib user32.lib
exit /b %errorlevel%
