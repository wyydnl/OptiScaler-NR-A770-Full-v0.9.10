# Intel Arc A770 DLSS 5 (Neural Rendering) Small 模型移植、性能优化与打包开发全指南

本文面向熟悉 Vulkan / GLSL Cooperative Matrix 与 OptiScaler 的开发者（特别是之前研究 A770 半成品移植的群友），完整记录 **`Intel-NR-Unified v0.7.3` Small 模型**从“严重竖条纹损坏”到 **A770 原生高速稳定运行（实机 `540p` 基帧 `20+ fps` / `XeFG 3x` `60+ fps`）** 以及 **`v0.2-isolated` 子目录隔离打包** 的核心思路、代码改动、优化细节与踩坑经验。

---

## 1. 硬件根因与架构差异（为什么原版在 A770 会花屏/出竖条纹）

原版 `Intel-NR-Unified` 面向 Battlemage（Intel Arc B580 / Xe2）编写。直接在 Alchemist（Intel Arc A770 / Xe-HPG，`PCI\VEN_8086&DEV_56A0`，驱动 `32.0.101.9175`，Vulkan `1.4.359`）上运行会触发以下硬伤：

1. **Cooperative Matrix 形状与累加精度不兼容**
   - 在 A770 上通过 `vkGetPhysicalDeviceCooperativeMatrixPropertiesKHR` 实测枚举，驱动仅支持 **3 种** `VK_SCOPE_SUBGROUP_KHR` 矩阵模式：
     - `8x8x16`：`float16_t` (`A[8x16]`) × `float16_t` (`B[16x8]`) -> `float32` (`C[8x8]`)
     - `8x8x32`：`uint8_t` × `uint8_t` -> `uint32`
     - `8x8x32`：`int8_t` × `int8_t` -> `uint32`
   - **A770 不支持 B580 的 `8x16x16`，也不支持 `C = float16_t` (`MAT_H`) 累加器。**
2. **Subgroup 宽度与私有 lane 布局假定失效**
   - 原版 Small 活跃 `39` 个着色器中，有 **`38` 个**硬编码了 B580 专用的 `8x16x16` / `16x16` / `MAT_H` (`float16_t`) 或依赖 B580 的私有寄存器归属公式（如 `(lane & 15u)`、`(lane >> 4u) + 2*ci` 以及跨 Subgroup `subgroupShuffleXor`）。
   - A770 驱动必须以 `SG32`（Subgroup Size = 32）运行，强跑未移植的 B580 SPV 会导致每条列周期错误累加，画面严重竖条纹损坏（实测 `PSNR = 9.48 dB`、`Pearson Corr = 0.348936`、`HTV = 0.296450`）。
3. **SLM（共享本地内存）上限与 DSS 占用率甜点**
   - A770 硬件单 Workgroup 最大 SLM 为 `49,152 B`（48 KiB）。
   - **关键性能甜点：`<= 32 KiB (32,768 B)`**。Xe-HPG 的共享内存/SLM 与工作组驻留强相关；超过 `32 KiB` 会把每个 DSS 的并发 Workgroup 数压到 `1`，降到 `<= 32 KiB` 即可翻倍提升 DSS 占用率。

---

## 2. C++ 后端关键改造（`port_network_bridge_backend.cpp`）

源码路径：`src/source/source/vulkan/port_network_bridge_backend.cpp`

1. **强制 Full Subgroups (`SG32`)**：
   - 在 `pipeline()` 创建计算管线时（L220）：
     ```cpp
     if (subgroup >= 32u)
         ci.stage.flags |= VK_PIPELINE_SHADER_STAGE_CREATE_REQUIRE_FULL_SUBGROUPS_BIT;
     ```
     确保 A770 不会把 `subgroupSize=32` 的内核悄悄降级到 SG16。
2. **启动期硬件 CoopMat 能力探测与日志**：
   - 在初始化时调用 `vkGetPhysicalDeviceCooperativeMatrixPropertiesKHR`（L353–L370），检查是否存在 `FLOAT16 * FLOAT16 -> FLOAT32` 的 `8x8x16` (`VK_SCOPE_SUBGROUP_KHR`)，输出诊断日志：
     ```text
     [nrvk] coopmat caps: dev=0x56a0 8x8x16=1 8x16x16=0 slm=49152
     ```
     若当前环境缺失 `8x8x16` 能力直接明确报错，避免默默跑出花屏。
3. **Pass 级 Profiling 窗口修正**：
   - 当设置环境变量 `NRVK_PROFILE_PASSES=1` 时，将逐 Pass 耗时抓取（`[prof-pass]`）从第 `2` 帧改为 **第 `4` 帧**（`b->prof_frames == 4`，L563），避开前两帧 Vulkan 管线与内存预热的冷启动抖动。

---

## 3. 38 个 Small SPV 移植总览

全部源码位于 `a770_shaders/`，编译入口在 `rebuild_small.py`（`OVERRIDES` 表共 38 项）：

- **Spatial 空间网络（27 个 SPV）**：
  - `small-next-f01-plain`（及自动生成的 `history-f01.spv`）、`f02-plain`、`f03-plain`
  - `f04-c{64,128,256}-plain`
  - `f05-c{64,64-fused,128,256}-plain`
  - `f06-c{128,256}-plain`、`f07-c{64,128,256}-plain`
  - `c3x-pre{64,128,256}-plain`、`c3x-body{64,128,256}-plain`、`c3x-d2-c{64,128,256}-plain`
  - `f17-plain`（`PROJECT_PAIR=2`）
  - `f19-small-f2-plain`、`f20-plain`
- **SplitViT 模块（11 个 SPV）**：
  - `small-sv-l0-p2`、`small-sv-l1-n32`、`small-sv-l2-standard`、`small-sv-l3`（`KIND=1`）、`small-sv-l3-pool`（`KIND=2`）、`small-sv-l4-head`（`KIND=3`）
  - `small-sv-vit-expand`、`small-sv-vit-contract-m64`、`small-sv-vit-qkv`、`small-sv-vit-attention`、`small-sv-vit-projection-n32`
- **无需修改（1 个 SPV）**：
  - `small-next-f21-plain.spv`（不含 `coopmat` 指令）。

### 两个极易踩坑的契约约束
1. **`history-f01.spv` 必须同步重生成**：每次重编 `small-next-f01-plain-a770.spv` 后，必须用 `src/source/tools/history_variants.py` 重新生成 `history-f01.spv` 并通过 `spirv-val`，否则生产级时域历史模式会与 `f01` 不一致。
2. **`f20-plain` 常量契约**：`f20-plain` 的 `OpConstant` 中必须精确保留 `1280` 出现 `2` 次、`720` 出现 `1` 次，以供运行时 `reshape_tail_spirv` 按分辨率动态改写尾部分发尺寸。

---

## 4. Phase 4A 两轮性能深度优化思路与实测踩坑实录

能打移植只是及格（最初 `540p` 约 `64.4 ms` / 游戏仅 `8.5 fps`），以下两轮优化将其压到 **`37.9 ms`（实机 `20+ fps`）**：

### 4.1 第一轮（Opt1）：攻克 Top-4 C32 瓶颈（`f01`、`f02`、`f19`、`f20`）
1. **工作组扩充为 8 Subgroup**：`f01`、`f02`、`f19` 从 `local_size_x = 128`（4 SG 串行 `r = 0..1`）升级为 `local_size_x = 256`（8 SG，`m0 = sg * 8u`）。
2. **零冲突 SLM 复用将共享内存压进 `<= 32 KiB`**：移除 `shared float16_t shP[4096]`（省掉 `8,192 B`），`P[64][64]` 复用到空闲的 `shX[0..2047]` 与 `shArena[6144..8191]`；`CTX[64][32]` 覆写已死亡的 `Q`（`shArena[0..2047]`）。SLM 从 `35,328 / 37,376 B` 降到 **`29,184 B`**，DSS 占用率直接翻倍。
3. **矩阵负载外提与循环融合**：Stage 1 将 `A770_A` 加载外提到 8 次 `col_blk` 循环之外（减少 8 倍重复 `coopMatLoad`）；Stage 3/9 融合 `side = 0..1` 的 K 循环。
- **Opt1 效果**：完全位精确（Golden 回归 `999.00 dB, max_abs=0.000000`），`540p` 降到 `38.447 ms`（**`1.70x`**），`720p` 降到 `61.511 ms`（**`1.83x`**），鸣潮实机 `540p` 从 `8.5 fps` 升至 `17.9 fps`。

### 4.2 第二轮（Opt2）：注意力/MLP (`f05-*`) 与 SplitViT (`vit_nb04_mpair.glsl`)
1. **Group B (`f05-c64-plain`、`f05-c64-fused-plain`、`f05-c128-plain`、`f05-c256-plain`)**：
   - 将双头并发（`37,888 B` SLM，1 WG/DSS）改为 **8 SG 顺序遍历双头**（`for (uint hl = 0u; hl < 2u; ++hl)`），SLM 骤降至 **`20,736 B`**（非融合）/ **`28,928 B`**（融合，`<= 32 KiB`），并融合 `f05-c64-fused-plain` 的 Stage 6 `WO` 列块。
2. **Group C (`small-sv-vit-contract-m64`、`small-sv-vit-projection-n32`，通过 `vit_nb04_mpair.glsl`)**：
   - 从 `local_size_x = 128`（4 SG，每 SG 8 个累加器）升级为 `local_size_x = 256`（8 SG，每 SG 4 个累加器），**直接使用硬件 2D 块 `coopMatLoad` 从全局权重 `w` 加载**（SLM 仅 `4,096 B`，K 循环内零 `barrier()`）。

### 4.3 重要反面踩坑与回退教训（给后来者避雷！）
在 Opt2 实验期间，我们测试了几种常见直觉优化，结果**在 A770 上反而严重负优化**并已全部回退：
1. **千万不要把 `V` 按 `stride = 64`（`128 B`）转置存 SLM**：这会触发 Xe-HPG 32-Bank SLM 的 **16 路 Bank Conflict**，直接导致 `f20-plain` 从 `3.47 ms` 暴跌至 `6.88–9.15 ms`！务必保持行主序 `V`（`shQK` `LROW` 步长 `32u`）。
2. **千万不要在 ViT 权重上手动用标量 `float16_t shB[2048]` 中转 + K 循环 `barrier()`**：实测比让硬件直接用 `coopMatLoad` 走 L1 缓存慢 **2–3 倍**（`vit-contract-m64` 从 `1.25 ms` 劣化到 `3.69–4.67 ms`）。
3. **千万不要在 `f01/f02/f19` 中做 `shX`/`shY` 标量转置暂存**：额外 `barrier()` 与 4 路 Bank Conflict 会抵消收益。

### 4.4 三阶段实测数据汇总

| 测试维度 | Baseline（移植完成） | Opt1（第一轮） | Opt2 终版（第二轮） | 提升幅度 / 备注 |
|---|---:|---:|---:|---|
| 离线 `540p` 预热稳态 (`f4..7`) | `64.385 ms` | `38.453 ms` | **`37.892 ms`** | **`1.70x`**（最佳单帧 `34.173 ms`） |
| 离线 `720p` 预热稳态 (`f4..7`) | `114.372 ms` | `62.299 ms` | **`59.831 ms`** | **`1.91x`**（最佳单帧 `57.272 ms`） |
| `f05-c64-fused` (`720p f4`) | `4.014 ms` | `4.568 ms` | **`3.564 ms`** | `1.28x vs opt1` |
| `vit-contract-m64` (`720p f4`) | `1.776 ms` | `1.766 ms` | **`1.249 ms`** | **`1.42x vs base`** |
| `vit-projection-n32` (`720p f4`) | `0.810 ms` | `3.222 ms` | **`0.443 ms`** | **`1.83x vs base`** |
| Golden 精度对比 (`540p`/`720p`) | 基准 | `999.00 dB` | **`87.72–89.46 dB`** | `max_abs <= 0.000360`, `nan=0`（远超 `55 dB` 门槛） |
| Phase 2 四套验证集（含平灰 FFT） | PASS | PASS | **PASS (`4/4`)** | `nan=0`，全无 `2/4/8/16/32 px` 竖纹 |
| 实机游戏内 `540p` (`NR submit`) | `8.5 fps` (`59 ms`) | `17.9 fps` (`27 ms`) | **`20.2–20.8 fps`** (`13–19 ms`) | 开启 `XeFG 3x` 后稳 **`60.6–62.5 fps`**，`status=0, timeout=0` |

---

## 5. 从零构建与自动化验证复现流程

### 5.1 工具链依赖
- **Vulkan SDK**（`glslangValidator.exe`、`spirv-val.exe`、`Vulkan` 头文件，实测版本 `1.4.363.0`）
- **MSVC 2022 Build Tools**（`vcvars64.bat` + `cl.exe`）
- **Python 3.10+**（标准库 + `numpy` / `pillow` 用于图像与 FFT 检测）
- **临时环境变量**：若 C 盘紧张，建议将 `TEMP` / `TMP` 指向 D 盘临时目录。

### 5.2 核心脚本说明（位于 `scripts/`）
1. **`rebuild_small.py`**（一键重编 Small 运行时与 `nrvk_bridge.dll`）：
   - 用 `glslangValidator -V --target-env vulkan1.3` 编译 `a770_shaders/` 全部 38 个着色器并用 `spirv-val` 校验；
   - 按 SHA-256 命名 `*-a770.spv` 并写入 `runtime/assets/spv/`；
   - 调用 `history_variants.py` 重生成 `history-f01.spv`；
   - 更新 `port_network_runtime.txt`（路径、Subgroup 与 SLM 字节数）和 `port_network_manifest.json`；
   - 重写 `port_network_bridge_backend_frozen.inc`（`149` 项文件精确 SHA-256 自校验表）和 `nrvk_build_identity.inc`；
   - 调用 `cl /std:c++17 /O2 /LD` 编译生成 `runtime/nrvk_bridge.dll`。
2. **`verify_phase2.py`**（四套件硬件端到端 + FFT 去条纹检测）：
   - 使用 `NrOfflineCheck.exe` 真机运行 `p2_320_switch`、`p2_320_flat_gray`、`p2_720p_checker`、`p2_720p_flat_gray`，自动做像素方差、周期 FFT 竖纹检测与位精确复现检查。
3. **`profile_a770.py`**（`540p`/`720p` GPU Pass 级耗时基准 + Golden PSNR 对比）。
4. **`build_dist_small.py`**（装配 `dist-small-a770` 自包含部署包）：
   - 校验并装配宿主 DLL（`OptiScaler.dll` 等 `45` 个文件）、A770 `OptiScaler.ini`、Small 运行时（`70` cold + `79` spv）；
   - 将 `nr-intel/full` 安全硬链接为 `nr-intel/small` 别名（`152` 个文件），防止界面切换 `Full` 产生竖条纹；
   - 生成全量 `PACKAGE-MANIFEST.json`（`351` 个文件）。

---

## 6. `v0.2-isolated` 打包隔离与兼容设计

在 Unity 2022 DX12 游戏实测中，我们排查出一个极具代表性的坑：
- **现象**：能正常按 `Home` 呼出 OptiScaler 菜单，但 3D 游戏画面全黑。
- **根因**：游戏自带 `*_Data\Plugins\x86_64\XeSSRenderingPlugin.dll` 与 `77.8 MB` 原版 `libxess.dll`，而原版根目录平铺放了 `15.3 MB` 的 `libxess.dll`，Windows 优先从根目录加载 DLL 导致 `XeSSRenderingPlugin` 崩溃（每帧报 `DllNotFoundException`）；同时未知游戏默认挂起 `XeFG` SwapChain 钩子也会引发部分引擎黑屏。
- **`v0.2-isolated` 修复方案**：
  1. **支持库子目录隔离**：将 `libxess*.dll`、`libxell.dll`、`igxess.dll`、`XeFX*.dll`、`amd_fidelityfx_*.dll`、`nvngx_dlss.dll`、`fakenvapi.*`、`dxcompiler.dll`、`dxil.dll`、`dlssg_to_fsr3_amd_is_better.dll`、`fsr-original.dll` 共 **19 个支持文件** 全部放进 `OptiScaler\` 子目录，游戏根目录只留入口代理 DLL、`OptiScaler.ini`、`nr_hdr_proxy.hlsl`、`nrvk_bridge.dll`、`d3dcompiler_47.dll`。
  2. **配置 `[Libraries]` 定向加载**：在 `OptiScaler.ini` 中设置 `OptiDllPath=OptiScaler` 及对应 `XeSSPath` / `FfxDx12Path` / `NvngxDlssPath` / `NvapiPath` 指向 `OptiScaler\...`。
  3. **未知游戏默认 `FGInput=nofg` / `FGOutput=nofg`**：确保先稳稳出画面，再由用户在 `Home` 面板按需启用 `XeFG`。
  4. **默认热键与 HUD + 路径提示**：`Menu` 默认 `ShortcutKey=0x24`（`Home` 呼出）、左上角详细帧率浮窗（`ShowFps=true`, `FpsOverlayPos=0`, `FpsOverlayType=2`）；安装脚本检测到非英文目录时会给出黄色提醒（`nrvk_bridge.dll` 需纯英文路径加载 `manifest`）。
  5. **严格适用范围**：仅限单机离线 DX12 游戏，不包含也不支持任何反作弊或文件校验绕过。

---

## 7. 后续如需移植 `Full` 模型的复用路径

当前 `dist-small-a770` 中的 `nr-intel/full` 暂为 A770 Small 安全硬链接别名。若后续要攻克真正的 `Full` 模型（`102`-block / 更多层），可直接复用本工程的全部基础设施：
1. 将 `Full` 模型的每个 B580 `coopmat` 着色器套用与 `a770_shaders/` 相同的 **`8x8x16 f16->f32` + SG32 映射**，优先保证核心大通道算子 **SLM `<= 32 KiB`**、行主序 `V`（避免 SLM Bank Conflict）、不做无谓的标量权重暂存。
2. 沿用 `verify_phase2.py` 的平灰 FFT 竖纹检测和 `profile_a770.py` 的第 4 帧稳态基准，逐层验证精度与帧时间。