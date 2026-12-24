@echo off
rem Build nrvk_bridge.dll for Intel Arc A770 (Small or Full).
rem Requires Visual Studio 2022 Build Tools (C++), Vulkan SDK headers, and the
rem upstream bridge/vulkan source tree (set A770_UPSTREAM_SRC).
setlocal
chcp 65001 >nul
set "ROOT=%~dp0.."

if defined A770_VCVARS (
    call "%A770_VCVARS%"
) else (
    call "C:\Program Files\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat"
)
if errorlevel 1 exit /b 1

if not defined A770_UPSTREAM_SRC set "A770_UPSTREAM_SRC=%ROOT%\src\backend\small-a770\upstream"
if not defined A770_VULKAN_SDK set "A770_VULKAN_SDK=D:\VulkanSDK\1.4.363.0"
if not defined A770_MODEL set "A770_MODEL=small"
if not defined A770_OUT set "A770_OUT=%ROOT%\payload\nr-intel\%A770_MODEL%\nrvk_bridge.dll"

set "BRIDGE_INC=%A770_UPSTREAM_SRC%\bridge\include"
set "VULKAN_SRC=%A770_UPSTREAM_SRC%\vulkan"
set "GENERATED=%A770_UPSTREAM_SRC%\model\generated"

if not exist "%A770_UPSTREAM_SRC%" (
    echo [ERROR] A770_UPSTREAM_SRC not found: "%A770_UPSTREAM_SRC%"
    echo Set A770_UPSTREAM_SRC to the upstream SOURCE checkout containing bridge/include, vulkan and model/generated.
    exit /b 2
)
if not exist "%A770_VULKAN_SDK%\Include" (
    echo [ERROR] Vulkan SDK Include not found: "%A770_VULKAN_SDK%\Include"
    echo Set A770_VULKAN_SDK to a full Vulkan SDK installation.
    exit /b 2
)

if not exist "%ROOT%\build" mkdir "%ROOT%\build"
cl /nologo /std:c++17 /O2 /EHsc /utf-8 /D_DISABLE_CONSTEXPR_MUTEX_CONSTRUCTOR /LD ^
  /I"%A770_VULKAN_SDK%\Include" ^
  /I"%BRIDGE_INC%" ^
  /I"%GENERATED%" ^
  /I"%VULKAN_SRC%" ^
  "%VULKAN_SRC%\port_network_bridge_backend.cpp" ^
  "%VULKAN_SRC%\nrb_vulkan_processor.cpp" ^
  /Fo"%ROOT%\build\\" ^
  /Fe"%A770_OUT%" ^
  /link bcrypt.lib d3d12.lib dxgi.lib ^
  /EXPORT:NRVK_AttachToBridge /EXPORT:NRVK_Shutdown ^
  /EXPORT:NRVK_InteropSelfTestD3D12 /EXPORT:NRVK_DiagSetState ^
  /EXPORT:NRVK_DiagGetLastCpuSubstage /EXPORT:NRVK_DiagHarvestRetired ^
  /EXPORT:NRVK_DiagGetRecords /EXPORT:NRVK_DiagGetDeviceInfo
exit /b %errorlevel%
