# Intel Arc A770 — DLSS 5 Neural Rendering (Small) 最终交付报告

**最终进度：`[████████████████████] 100%`（全部适配、优化、打包、硬件测试与清理完成）**
**交付日期**：`2026-12-01`
**目标硬件与环境**：Intel Arc A770 (`PCI\VEN_8086&DEV_56A0`)｜驱动 `32.0.101.9175`｜Vulkan `1.4.359`｜原生硬件 Cooperative Matrix `8x8x16 f16*f16->f32` (`SG32`, `slm=49152`)
**适用范围**：仅限**单机离线 DX12 游戏**（不包含、也不支持任何联网反作弊或文件校验绕过）

---

## 1. 交付产物清单

最终发布包目录：`d:\临时文件\1重构dlss5 i卡A770\Intel-NR-Unified-v0.7.3-gpu-preflight\a770-work\dist-small-a770`（总大小约 `863.32 MB`，包含 `351` 个已校验负载文件）：

- **交互式管理器（推荐入口）**：`A770-Small-Manager.cmd` / `A770-Small-Manager.ps1`
  - `[1] 安装`：选择单机游戏主渲染 EXE、OptiScaler 入口代理 DLL、NR 输入分辨率（默认 `540`）、挂载模式、以及是否运行离线预检，**最终必须 `y` 二次确认**才写入游戏目录，并自动备份同名文件到 `intel-nr-backup`、写入 `intel-nr-install.json`。
  - `[2] 卸载并还原`：读取 `intel-nr-install.json`，二次确认后逐项清理并按字节还原备份。
  - `[3] 本地 7 帧离线自检`：不改动任何游戏目录，直接在 A770 上跑 7 帧真机检测。
  - `[4] 导出诊断日志`：导出 `OptiScaler.log` / `OptiScaler.ini` / `status.json`。
- **支持切换的 7 种代理 DLL 入口**：
  `dxgi.dll`（默认首选）、`winmm.dll`、`d3d12.dll`、`dbghelp.dll`、`version.dll`、`wininet.dll`、`winhttp.dll`
- **命令行快捷脚本**：`Install-A770-Small.cmd` / `Install-A770-Small.ps1`、`Uninstall-A770-Small.cmd`、`Test-A770-Offline.cmd`
- **默认内嵌配置（`payload/OptiScaler.ini`）**：
  - 菜单呼出热键：`ShortcutKey=0x24`（**`Home` 键**）
  - 左上角默认性能浮窗：`ShowFps=true`、`FpsOverlayPos=0`（左上角）、`FpsOverlayType=2`（详细帧率/模式信息）
  - 默认 NR 参数：`IntelNetworkModel=1`（精简 Small）、`IntelInputHeight=540`
  - `nr-intel/full` 已硬链接映射为 A770 Small（`152` 个文件与 `small` 完全一致），防止游戏或面板切到 `Full` 时产生竖纹。
- **使用说明**：`README-A770.md`

---

## 2. 各阶段完成情况

1. **Phase 1 & 2 — A770 原生硬件 CoopMat 移植与功能验证**
   - 查询 A770 Vulkan Cooperative Matrix 真实支持矩阵：仅支持 `8x8x16 (f16*f16->f32)` 与 `8x8x32 (u8/s8->u32)`，不支持 `C=f16` 累加。
   - 完成全部 `38/38` 个 Small 计算着色器 SPV 到原生 `8x8x16` + `REQUIRE_FULL_SUBGROUPS_BIT` (`SG32`) 的重构与 `spirv-val` 校验。
   - 通过全部 4 套真机验证集（`p2_320_switch`、`p2_320_flat_gray`、`p2_720p_checker`、`p2_720p_flat_gray`），`nan=0`，零竖条纹。

2. **Phase 3 — 自包含发布包与防误操作安装管理器**
   - 打包 `351` 个负载文件与 `PACKAGE-MANIFEST.json` 校验体系，构建交互式安装/卸载/自检/日志导出管理器，所有写入/卸载均有二次 `y` 确认和完整还原机制。

3. **Phase 4A（两轮）— A770 算子深度优化**
   - **第一轮（Group A Top-4 瓶颈：`f01-plain`、`f02-plain`、`f19-small-f2-plain`、`f20-plain`）**：改为 `local_size_x=256`，通过零冲突 SLM 复用将共享内存压至 `29,184 B <= 32 KiB`（DSS 占用率翻倍），提升 L1 加载复用并融合 Stage 3/9 算子。
   - **第二轮（Group B 注意力/MLP：`f05-*` 与 Group C ViT：`vit_nb04_mpair.glsl`）**：
     - `f05-*` 改为 8 Subgroup 顺序遍历双头 (`hl=0..1`)，SLM 从 `37,888 B` 降至 `20,736 B`（未融合）/ `28,928 B`（融合，`<= 32 KiB`），并保留行主序 `V` 规避 Xe-HPG 16 路 SLM Bank Conflict，融合 `f05-c64-fused-plain` 的 Stage 6 `WO`。
     - `ViT` 算子升级为 `local_size_x=256`（`8` SG，每 SG `4` 累加器）并直接硬件 `coopMatLoad`（`4,096 B` SLM，零 K 循环屏障）。

---

## 3. 性能与画质最终验收结果

### 3.1 离线 GPU 基准对比（`golden` / `opt1` / `opt2_final`）
- **`960x540 -> 1364x768`（预热稳态帧 `f4..7` 均值）**：
  `64.385 ms -> 38.453 ms -> 37.892 ms`（**较基线提速 `1.70x`**，最佳单帧 `34.173 ms`）
- **`1280x720 -> 1280x720`（预热稳态帧 `f4..7` 均值）**：
  `114.372 ms -> 62.299 ms -> 59.831 ms`（**较基线提速 `1.91x`**，最佳单帧 `57.272 ms`）
- **Golden 回归精度**：
  - `540p`：`87.72 dB` / `88.50 dB`（`max_abs <= 0.000345`，`nan=0, inf=0`）
  - `720p`：`89.46 dB` / `89.09 dB`（`max_abs <= 0.000360`，`nan=0, inf=0`）

### 3.2 实机录屏验收（`2026-12-01 07-28-38.mp4`）
- **帧率进化**：
  - 最初未优化基线（`540p`）：`8.5 fps`（`submit 59 ms`）
  - 第一轮 Opt1 后（`540p`）：`17.9 fps`（`submit 27 ms`）
  - **最终 Opt2 + `XeFG 3x`**：基帧提升至 **`20.2 – 20.8 fps`**（`submit 13–19 ms`），补帧输出 **`60.6 – 62.5 fps`**（`16.15 – 16.53 ms`），连续运行 `22:28` / `2097` 帧实现 **`status 0`、`ring 0`、`timeout 0`**。
- **同机位视觉对比（`NR OFF` vs `NR ON`）**：
  水面倒影、暗部遮蔽与建筑光影质感提升显著，角色近景与远景均无竖条纹或噪点异常。

---

## 4. 最终一致性校验与空间清理（`2026-12-01` 收尾检查）

- **清单 SHA-256 校验**：核对 `PACKAGE-MANIFEST.json` 全部 `351` 个条目，**`missing: 0, mismatched: 0`**；`payload/nr-intel/full` 与 `small` 全量 `152` 个文件哈希完全一致。
- **脚本与配置校验**：`Install-A770-Small.ps1` 与 `A770-Small-Manager.ps1` PowerShell AST 语法检查均 `errors=0`；`OptiScaler.ini` 的 `[Menu]` 与 `[DlssNr]` 默认项校验通过。
- **7 帧离线硬件自检（`NrOfflineCheck.exe`）**：退出码 `0`，状态 **`MULTIRES_COMPONENT_SEVEN_FRAME_PASS`**，`frames_rendered=7`、`frames_retired=7`、`last_status=0`、`bypass=0`、`ring_full=0`、`gpu_timeout=0`，7 帧输出 `TOTAL nan=0, inf=0`；验收完成后已清空发布包内 `offline_test_out/` 与 `logs/` 临时输出。
- **磁盘清理记录**：共清理 `a770-work\cache` 临时截图/分析缓存与 `temp`/`tmp` 共 **`528.56 MB`**；保留了核心 `golden_p4`（`44.02 MB`）、历次性能分析 JSON 记录、`small-a770/` 工程源码与 `tools/` 构建工具链。

---

## 5. 快速上手与推荐参数

1. **安装到单机游戏**：双击 `a770-work\dist-small-a770\A770-Small-Manager.cmd`，选 `[1]` 指向目标单机离线 DX12 游戏 EXE，按提示确认后安装；卸载还原选 `[2]`。
2. **游戏内快捷操作**：
   - **`Home` 键**：开关 OptiScaler 设置面板（默认左上角显示详细帧率、超分与插帧信息）。
   - **`Delete` 键**：快速开关 DLSS NR 神经网络渲染。
3. **推荐自然通透参数参考**（A770 单层 `540p` 兼顾画质与帧率）：
   - `风格`：**`经典`**（最通透）或 **`自然`**
   - `启用残差外推`：**开**，`外推倍率`：`1.25 – 1.40`
   - `模型强度`：`1.10 – 1.25`｜`结构强度`：`1.40 – 1.50`｜`局部色调`：`1.30 – 1.40`
   - `自动遮罩`：**开**｜`独立肤质强度`：**开**｜`肤质结构`：`0.30 – 0.40`
   - `暗部效果强度`：`0.20 – 0.35`
   - 超分与补帧可对比 **`XeSS`** / **`FSR 4.0.2`** + **`XeFG 2x / 3x`**。