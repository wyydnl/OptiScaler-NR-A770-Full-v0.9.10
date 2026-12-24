# OptiScaler 宿主修改文件索引 (`v0.9.10`)

- **Tracked 修改文件**：35 个（全量补丁：`diffs/upstream-tracked-all.diff`）
- **Untracked Intel 叠加层文件**：12 个（合计 `47` 个文件保存在 `modified-files/`）

## 1. 上游 OptiScaler 仓库修改文件（Tracked）

| # | 文件路径 (`OptiScaler/...`) | 新增 | 删除 | 模块归类 | 单文件补丁 |
|---:|---|---:|---:|---|---|
| 1 | `Config.cpp` | +160 | -4 | Config / Build / Entry | `diffs/tracked/Config.cpp.diff` |
| 2 | `Config.h` | +87 | -6 | Config / Build / Entry | `diffs/tracked/Config.h.diff` |
| 3 | `ConfigKeys.h` | +160 | -0 | Config / Build / Entry | `diffs/tracked/ConfigKeys.h.diff` |
| 4 | `OptiScaler.vcxproj` | +4 | -2 | Config / Build / Entry | `diffs/tracked/OptiScaler.vcxproj.diff` |
| 5 | `dllmain.cpp` | +4 | -1 | Config / Build / Entry | `diffs/tracked/dllmain.cpp.diff` |
| 6 | `dlssnr/DlssNrFeature_Dx12.h` | +2 | -2 | DlssNr UI / Feature | `diffs/tracked/dlssnr/DlssNrFeature_Dx12.h.diff` |
| 7 | `dlssnr/DlssNr_Menu.cpp` | +1232 | -86 | DlssNr UI / Feature | `diffs/tracked/dlssnr/DlssNr_Menu.cpp.diff` |
| 8 | `dlssnr/DlssNr_PipelineUi.h` | +2 | -2 | DlssNr UI / Feature | `diffs/tracked/dlssnr/DlssNr_PipelineUi.h.diff` |
| 9 | `dlssnr/amd/AmdBridge.cpp` | +186 | -47 | AMD-Intel Bridge | `diffs/tracked/dlssnr/amd/AmdBridge.cpp.diff` |
| 10 | `dlssnr/amd/AmdBridge.h` | +5 | -1 | AMD-Intel Bridge | `diffs/tracked/dlssnr/amd/AmdBridge.h.diff` |
| 11 | `dlssnr/amd/AmdPreSr.h` | +76 | -0 | AMD-Intel Bridge | `diffs/tracked/dlssnr/amd/AmdPreSr.h.diff` |
| 12 | `dlssnr/backend/InstallStatus.h` | +1 | -0 | Backend Selector / Status | `diffs/tracked/dlssnr/backend/InstallStatus.h.diff` |
| 13 | `dlssnr/backend/Kind.h` | +10 | -24 | Backend Selector / Status | `diffs/tracked/dlssnr/backend/Kind.h.diff` |
| 14 | `dlssnr/backend/Selector.cpp` | +9 | -35 | Backend Selector / Status | `diffs/tracked/dlssnr/backend/Selector.cpp.diff` |
| 15 | `dlssnr/backend/Selector.h` | +1 | -0 | Backend Selector / Status | `diffs/tracked/dlssnr/backend/Selector.h.diff` |
| 16 | `dlssnr/submission/CommandListProxy.h` | +1 | -1 | Submission / CommandListProxy | `diffs/tracked/dlssnr/submission/CommandListProxy.h.diff` |
| 17 | `dlssnr/submission/LogicalList.h` | +79 | -5 | Submission / CommandListProxy | `diffs/tracked/dlssnr/submission/LogicalList.h.diff` |
| 18 | `dlssnr/submission/SubmissionTls.h` | +8 | -0 | Submission / CommandListProxy | `diffs/tracked/dlssnr/submission/SubmissionTls.h.diff` |
| 19 | `hooks/D3D11_Hooks.cpp` | +24 | -17 | Hooks (Cabbird 兼容 / DXGI) | `diffs/tracked/hooks/D3D11_Hooks.cpp.diff` |
| 20 | `hooks/DxgiFactory_Hooks.cpp` | +16 | -4 | Hooks (Cabbird 兼容 / DXGI) | `diffs/tracked/hooks/DxgiFactory_Hooks.cpp.diff` |
| 21 | `hooks/DxgiFactory_WrappedCalls.cpp` | +8 | -2 | Hooks (Cabbird 兼容 / DXGI) | `diffs/tracked/hooks/DxgiFactory_WrappedCalls.cpp.diff` |
| 22 | `hooks/DxgiSwapchainSizing.h` | +64 | -0 | Hooks (Cabbird 兼容 / DXGI) | `diffs/tracked/hooks/DxgiSwapchainSizing.h.diff` |
| 23 | `hooks/LibraryLoad_Hooks.cpp` | +7 | -2 | Hooks (Cabbird 兼容 / DXGI) | `diffs/tracked/hooks/LibraryLoad_Hooks.cpp.diff` |
| 24 | `inputs/FG/Streamline_Inputs.cpp` | +4 | -3 | DX11 / DX12 / FG Inputs | `diffs/tracked/inputs/FG/Streamline_Inputs.cpp.diff` |
| 25 | `inputs/NVNGX_DLSS_Dx11.cpp` | +2 | -0 | DX11 / DX12 / FG Inputs | `diffs/tracked/inputs/NVNGX_DLSS_Dx11.cpp.diff` |
| 26 | `inputs/NVNGX_DLSS_Dx12.cpp` | +11 | -5 | DX11 / DX12 / FG Inputs | `diffs/tracked/inputs/NVNGX_DLSS_Dx12.cpp.diff` |
| 27 | `menu/MenuFont.h` | +51 | -0 | MenuFont / Input / UI | `diffs/tracked/menu/MenuFont.h.diff` |
| 28 | `menu/input/input_system_hid.cpp` | +11 | -3 | MenuFont / Input / UI | `diffs/tracked/menu/input/input_system_hid.cpp.diff` |
| 29 | `menu/menu_common.cpp` | +26 | -11 | MenuFont / Input / UI | `diffs/tracked/menu/menu_common.cpp.diff` |
| 30 | `misc/GameConfigs.cpp` | +1 | -1 | GameConfigs | `diffs/tracked/misc/GameConfigs.cpp.diff` |
| 31 | `misc/GameConfigs.h` | +1 | -0 | GameConfigs | `diffs/tracked/misc/GameConfigs.h.diff` |
| 32 | `shaders/dlssnr/DlssNr_Dx12.cpp` | +6 | -6 | Shaders / Upscalers / Wrapped | `diffs/tracked/shaders/dlssnr/DlssNr_Dx12.cpp.diff` |
| 33 | `upscalers/IFeature_Dx11wDx12.cpp` | +2 | -2 | Shaders / Upscalers / Wrapped | `diffs/tracked/upscalers/IFeature_Dx11wDx12.cpp.diff` |
| 34 | `upscalers/IFeature_VkwDx12.cpp` | +2 | -2 | Shaders / Upscalers / Wrapped | `diffs/tracked/upscalers/IFeature_VkwDx12.cpp.diff` |
| 35 | `wrapped/wrapped_swapchain.cpp` | +14 | -0 | Shaders / Upscalers / Wrapped | `diffs/tracked/wrapped/wrapped_swapchain.cpp.diff` |

## 2. Intel 后端叠加层文件（Untracked，对比 `SOURCE/optiscaler-overlay`）

| # | 文件路径 (`OptiScaler/...`) | 新增 | 删除 | 差异补丁与关键说明 |
|---:|---|---:|---:|---|
| 1 | `dlssnr/backend/IntelBackend.cpp` | +476 | -64 | `diffs/intel-overlay/IntelBackend.cpp.diff`；Intel 推理后端宿主调度、ReShade64 无冲突联动与多槽位状态管理 |
| 2 | `dlssnr/backend/IntelBackend.h` | +0 | -0 | 无差异 |
| 3 | `dlssnr/backend/intel/nr_bridge.h` | +0 | -0 | 无差异；v0.9.8 新增 `skin_structure_enabled` ABI 字段 |
| 4 | `dlssnr/backend/intel/nr_hdr_proxy.cpp` | +0 | -0 | 无差异 |
| 5 | `dlssnr/backend/intel/nr_hdr_proxy.h` | +0 | -0 | 无差异 |
| 6 | `dlssnr/backend/intel/nr_hdr_resource_pool.h` | +0 | -0 | 无差异 |
| 7 | `dlssnr/backend/intel/nr_input_adapter.hlsl` | +687 | -38 | `diffs/intel-overlay/nr_input_adapter.hlsl.diff`；v0.9.8 负肤质下限 `SkinLift` + 内置手办质感套件 `ApplyFigurineStudioLook` |
| 8 | `dlssnr/backend/intel/nr_input_compiler.h` | +0 | -0 | 无差异 |
| 9 | `dlssnr/backend/intel/nr_input_contract.h` | +0 | -0 | 无差异 |
| 10 | `dlssnr/backend/intel/nr_intel_composite.h` | +82 | -12 | `diffs/intel-overlay/nr_intel_composite.h.diff`；v0.9.7 独立 `reuseTexRef`/`reuseProxyTexRef` 安全延迟释放 + 12-tap 色彩引导合成 |
| 11 | `dlssnr/backend/intel/nr_intel_runtime.cpp` | +0 | -0 | 无差异；v0.9.7 `ReleaseSession`/`PollRelease` 等待在途作业与 Fence 空闲再卸载 Vulkan |
| 12 | `dlssnr/backend/intel/nr_intel_runtime.h` | +0 | -0 | 无差异 |
