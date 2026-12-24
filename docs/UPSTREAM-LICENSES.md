# 上游仓库与协议对照表

> 该项目由安曦和布丁制作完成。
>
> - 制作：@布丁/安曦
> - 全程指导：@安曦
> - 资料提供：@灰葉白鸠、@安曦、@CC

本项目采用 **GPL-3.0** 协议（见根目录 `LICENSE`），并基于多个上游开源与专有项目构建。在此向所有上游作者与贡献者致以诚挚感谢。本表用于二次开发时的来源溯源与合规参考，各组件详情见 `payload/Licenses/`。

## 一、核心开源上游仓库

| 上游仓库 | 用途 | 上游协议 | 项目内依据 |
|---|---|---|---|
| [optiscaler/OptiScaler](https://github.com/optiscaler/OptiScaler)（分支 `OptiScaler-DLSSNR-PreSR-Multipass`） | 宿主框架、Hook 层、游戏内面板主体 | **GPL-3.0** | `payload/Licenses/OptiScaler_LICENSE.txt`、`src/host/` |
| [mochizuki0323/DLSSNR-AMD](https://github.com/mochizuki0323/DLSSNR-AMD)（快照 `cc27501d`，Windows 0.0.7） | Vulkan NR 推理核心、着色器与模型权重 | **MIT**（core）；组合运行时含 `MatheusFerreiraS/neural-amd-opti`（**GPL-3.0**），故以 GPL-3.0 分发并保留 MIT 声明 | `payload/Licenses/Mochizuki_MIT.txt`、`Mochizuki_SOURCES.md` |
| [clshortfuse/renodx](https://github.com/clshortfuse/renodx) | 色彩合成算法（UpgradeToneMap、OkLab 色相校正、可逆中性轴色域压缩） | **MIT**（2025 Carlos Lopez Jr.） | `payload/Licenses/RenoDX_ATTRIBUTION.txt`、`RenoDX_MIT.txt` |
| [TheAutomatic/dlss-5-amd-project](https://github.com/TheAutomatic/dlss-5-amd-project)（PR #5 / commit `60f9202`） | decoder-tail 同步屏障等设计参考 | 项目内未单列协议 | `payload/Licenses/Mochizuki_SOURCES.md` |
| [Overclockers/OptiScaler-Releases](https://github.com/Overclockers/OptiScaler-Releases)（`amd_spoofing_enhance_0.0.1`） | `AmdSpoofing.asi` 基础 | **无独立许可**（原发布未提供，未主张重新授权） | `payload/Licenses/AmdSpoofing-SOURCES.txt`、`PATCH.json` |

## 二、专有 SDK / 二进制来源

| 来源 | 组件 | 协议 | 项目内依据 |
|---|---|---|---|
| NVIDIA | `nvngx_dlss.dll`（commit `9981c635`） | NVIDIA RTX SDKs License（专有） | `payload/Licenses/NVIDIA_DLSS_LICENSE.txt` |
| Intel | `libxess*.dll`、`XeFX*.dll` | Intel Simplified Software License（专有） | `payload/Licenses/XeSS_LICENSE.txt` |
| AMD | `amd_fidelityfx_*.dll` | v1 为 MIT 风格许可；v2 为仅二进制再分发、禁止逆向 | `FidelityFX_v1_LICENSE.md`、`FidelityFX_v2_LICENSE.md` |
| Microsoft | `d3dcompiler_47.dll`、`D3D12Core.dll` | Microsoft Software License Terms（专有） | `DirectX_LICENSE.txt` |
| OptiScaler Discord 用户提供 | XMX 合并超分 `amd_fidelityfx_upscaler_dx12.dll` | **无独立许可、作者匿名、不得假定授权** | `XMX-SOURCES.txt` |

## 三、随包其他开源组件

| 组件 | 协议 | 项目内依据 |
|---|---|---|
| ONNX Runtime | MIT（Microsoft Corporation） | `ONNXRuntime.txt`、`ONNXRuntime_MIT.txt` |
| Lmxxf | MIT（2026 Kien） | `Lmxxf_MIT.txt` |
| YuNet | MIT（2020 Shiqi Yu） | `YuNet_MIT.txt` |
| PPHumanSeg | Apache-2.0 | `PPHumanSeg_Apache-2.0.txt` |
| YOLO11 | AGPL-3.0 | `YOLO11_AGPL-3.0.txt` |
| Noto Sans SC | SIL Open Font License 1.1 | `NotoSansSC_OFL.txt` |
| Vulkan-Headers 1.4.357 / glslang 16.5.0 | 构建期 pin（协议未在项目内单列） | `Mochizuki_SOURCES.md` |

## 四、非公开渠道的早期基线

研发记录中提到以下群友提供、无公开仓库地址的资料，同样致谢：
- `SOURCE/FP16-Next/`：B580 / Small 算子基线，A770 移植起点
- `ArcA-DevKit`：M0 硬件护栏
- `Intel-NR-Unified-v0.7.3`：上游打包基线（见 `docs/history/upstream/`）

## 五、合规提示

本项目整体按 GPL-3.0 授权，但第三方专有与无独立许可组件仍遵循各自原有许可状态，不因本项目采用 GPL-3.0 而获得额外授权。公开发布或再分发时，请保留根目录 `LICENSE`、`NOTICE` 与 `payload/Licenses/` 全部许可文本，并注意 `AmdSpoofing.asi` 与 XMX 合并超分二进制的上游授权缺口（见 `PATCH.json`、`XMX-SOURCES.txt`）。
