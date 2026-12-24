@echo off
rem Build OptiScaler-NR-Capture.exe (WGC + D3D11On12 + D3D12 + nrvk_bridge.dll).
rem Requires Visual Studio 2022 Build Tools (C++) and Windows 10/11 SDK with WinRT.
setlocal
chcp 65001 >nul
set "ROOT=%~dp0.."

if defined A770_VCVARS (
    call "%A770_VCVARS%"
) else (
    call "C:\Program Files\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat"
)
if errorlevel 1 exit /b 1

set "INTEL_DIR=%ROOT%\src\host\modified-files\dlssnr\backend\intel"
set "OUT=%ROOT%\OptiScaler-NR-Capture.exe"

if not exist "%ROOT%\build" mkdir "%ROOT%\build"
cl /nologo /std:c++20 /O2 /EHsc /utf-8 ^
  /I"%INTEL_DIR%" ^
  "%ROOT%\src\capture\nr_capture_app.cpp" ^
  "%INTEL_DIR%\nr_intel_runtime.cpp" ^
  /Fo"%ROOT%\build\\" ^
  /Fe"%OUT%" ^
  /link /SUBSYSTEM:WINDOWS d3d12.lib d3d11.lib dxgi.lib d3dcompiler.lib ^
  runtimeobject.lib user32.lib gdi32.lib dwmapi.lib shell32.lib
exit /b %errorlevel%
