# Milestone 3 Status: Deployable A770 Small Game Package (`dist-small-a770`)

## 1. Package Assembly (`a770-work/dist-small-a770/`)
Built via `a770-work/small-a770/build_dist_small.py` (`version = a770-small-v0.1`):
- **Payload (`351` files listed in `PACKAGE-MANIFEST.json`)**:
  - **Host & Upscalers (`45` files from `BUNDLE.json`/`content/`, SHA-256 verified)**: `OptiScaler.dll`, `D3D12_Optiscaler/D3D12Core.dll`, `libxess*.dll`, `igxess.dll`, `libxell.dll`, `XeFX*.dll`, `amd_fidelityfx_*.dll`, `fsr-original.dll`, `dlssg_to_fsr3_amd_is_better.dll`, `nvngx_dlss.dll`, `fakenvapi.dll`, `fakenvapi.ini`, `d3dcompiler_47.dll`, `dxcompiler.dll`, `dxil.dll`, `nr_hdr_proxy.hlsl`, `plugins/AmdSpoofing.asi`, `Licenses/*`.
  - **A770 Tuned `OptiScaler.ini`**: `NrBackend=intel`, `IntelNetworkModel=1` (Small), `IntelInputHeight=540` (playable default; configurable 0/360/480/540/720), `FGOutput=xefg`, `Dx12Upscaler=ffx`, `SpoofedVendorId=0x10de` (`RTX 4090`).
  - **A770 Small Runtime (`payload/nr-intel/small/` + `payload/nrvk_bridge.dll`)**:
    - `nrvk_bridge.dll` (`627712` bytes, with M0 SG32 Full Subgroups & `8x8x16` CoopMat probe)
    - `manifest/port_network_manifest.json`, `manifest/port_network_runtime.txt`
    - `assets/cold/` (`70` cold weight binaries), `assets/spv/` (`79` SPVs: 38 `-a770.spv` + `small-next-f21-plain.spv` + `history-f01/f21` + 6 bridge SPVs + frozen entries)
    - All `149` entries in `port_network_bridge_backend_frozen.inc` verified 100% SHA-256 match.
  - **Safe Alias (`payload/nr-intel/full/`)**: Hardlinked to `nr-intel/small/` (`152` files, 0 extra disk bytes on D:) so OptiScaler status checks pass and accidentally selecting Full in menu safely runs A770 Small without stripes until Phase 4.
- **Installer & Tools**: `Install-A770-Small.ps1`, `Install-A770-Small.cmd`, `Uninstall-A770-Small.cmd`, `Test-A770-Offline.cmd`, `README-A770.md`, and `preflight/NrOfflineCheck.exe` + component test inputs.

## 2. Automated Verification Results
- PowerShell AST syntax check on `Install-A770-Small.ps1`: **PASS** (`0` parse errors).
- Package integrity check: **351 / 351** SHA-256 match.
- Install with live A770 7-frame preflight (`-ProxyDll dxgi.dll -InputHeight 540`) onto `DummyGame.exe`: **PASS**.
- Direct `NrOfflineCheck.exe` run against installed `DummyGame\nr-intel\small` and `DummyGame\nr-intel\full` (`320x320 -> 640x640`, `switch_modes=true`): **both PASS** (`MULTIRES_COMPONENT_SEVEN_FRAME_PASS`).
- Uninstall + backup restore check: **PASS** (original sentinel `dxgi.dll` restored byte-for-byte, zero leftover installed files).
- Proxy switch test (`-ProxyDll winmm.dll -SkipPreflight` install + uninstall): **PASS** (`dxgi.dll` sentinel preserved untouched).