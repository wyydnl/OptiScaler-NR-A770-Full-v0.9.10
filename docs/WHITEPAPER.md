# OptiScaler-NR Intel Arc A770 研发总览与技术白皮书 (v0.9.10)

> 该项目由安曦和布丁制作完成（感谢@灰葉白鸠 与 @安曦 与@CC 提供资料）。

> 适用范围：Intel Arc A770 (`PCI\VEN_8086&DEV_56A0`) / Windows DX11 & DX12 离线单机游戏 + 免注入外部捕获增强（当前最新打包版本：**v0.9.10**）

---

## 1. 资料范围说明

- 本开发资料包为**全周期轻量源码研究包**（不含 `.spv`、模型权重 `.bin`、`.dll`、`.exe` 等重型二进制资产；成品二进制请见对应发行版 `.7z`）。
- `02-开发日志与里程碑文档/会话记录/` 完整收录 `2026-11-30 ~ 2026-12-04`（起步至 `v0.9.7`）共 **102 轮**研发会话实录；`v0.9.8 ~ v0.9.10` 的演进记录以本白皮书、完整 `更新内容.txt` 与对应源码 / Unified Diff 为准。

---

## 2. 硬件与驱动基线

- **目标显卡**：Intel Arc A770 (`VEN_8086&DEV_56A0`)
- **实测驱动与运行时**：Intel Graphics Driver `32.0.101.9175` / Vulkan `1.4.359`
- **矩阵计算指令**：`VK_KHR_cooperative_matrix` (`8x8x16-sg32` FP16/FP32)
- **共享内存约束**：Subgroup size 32，SLM（Shared Local Memory）严格控制在 `<= 32 KiB`
- **核心补帧库**：`libxess_fg.dll`（v0.9.10 升级至 `1.3.4.95`）

---

## 3. 系统总体架构

```text
【路径 A：游戏内注入管线】游戏渲染线程 (DX11 via FFX_on12 / DX12)
  │
  ├─► OptiScaler Hook 层 (D3D11_Hooks / DxgiFactory_Hooks / NVNGX_DLSS_Dx11 / GameConfigs)
  │     • 识别主游戏交换链，放行 Cabbird 1.2.1 等第三方透明叠加层 (IsForeignOverlayWindow / IsForeignOverlayCaller)
  │     • DX11 开启 NR 时自动启用 FFX_on12 (ffx_12) 桥接至 DX12 + XeFG
  │     • 针对 UnityPlayer.dll 早期命令列表开启包裹 (earlyUnityPlayerWrap)
  │
  ├─► 宿主桥接与输入/合成着色器 (AmdBridge.cpp -> IntelBackend.cpp + nr_input_adapter.hlsl)
  │     • 帧前：颜色契约归一化 (sRGB/Gamma2.2/Linear/PQ/Divisor + WhitePoint)、64x64 去尖峰自动测光
  │     • 帧间：Submission::RecordingMutex + CommandListProxy 拆分提交；若不可拆分或队列繁忙则走 InlineReuseJob 兜底
  │     • 隔离第三方隐式 Vulkan 层 (VK_LOADER_LAYERS_DISABLE=~implicit~)，并支持无冲突加载 ReShade64.dll
  │
  ├─► Vulkan Cooperative Matrix 推理后端 (nrvk_bridge.dll)
  │     • Small 网络：31-block（Opt3 重构，约 27–44 ms @ 360p–540p）
  │     • Full 网络：71-block（225 passes / 39 SPV，约 47.9–74.6 ms @ 360p–540p）
  │     • 6 槽位输出环 + D3D12↔Vulkan 外部信号量/Fence 同步 + side 独立复制队列
  │
  └─► 合成与画质后处理 (nr_input_adapter.hlsl / nr_intel_composite.h)
        • TransferMode 1u DisplayCurve 逆导数补偿、ShadowHold 暗部保护、SkinLift 防压暗下限
        • 负参数皮肤结构 (-2.0 ~ 2.0) + 内置 ReShade 手办质感套件 (ApplyFigurineStudioLook: MicroAO/Clarity/MagicBloom/Filmic-ACES-AgX)
        • 隔帧 NR 提帧 (FrameReuse)：12-tap 色彩引导运动重投影 + Luma/Chroma 置信度分离 + OkLab 护发护肤色偏限制

【路径 B：免注入外部捕获管线】OptiScaler-NR-Capture.exe (v0.9.9–v0.9.10)
  │
  └─► Windows Graphics Capture (WGC) → D3D11On12 (BGRA→RGBA 计算转换与状态锁定)
        → D3D12 内部 blitTex UAV + CopyResource (规避交换链直接建 UAV 导致的 DeviceRemoved)
        → nrvk_bridge.dll 真 AI 推理 (NRVK_AttachToBridge / Process / Retire)
        → capture_live.ini 250ms 热更新 + 4 套预设 / A770NR1 分享码 (无视反作弊与老游戏/视频流限制)
```

---

## 4. 全周期研发里程碑与关键问题根因总结

### 阶段 A：A770 Vulkan Cooperative Matrix 算子移植与 Opt1–Opt3 优化 (`M1`–`M4A-Opt3`)
1. **Small 31-block 移植与验证 (`M1`–`M3`)**：将原 FP16-Next 算子适配到 A770 `8x8x16-sg32` 与 `<= 32 KiB` SLM 约束，修正 `shader-spec.json` 与 `port_network_bridge_backend.cpp` 调度/共享内存布局，通过 `spirv-val` 与离线 Golden 对比。
2. **Opt1–Opt3 SIMD 占有率重构 (`M4A-Opt1`–`Opt3`)**：重点优化 `history-f01`、`f19-small-f2`、`f20-plain` 等热点算子，核心算子耗时下降 **10.6%–36.4%**，Golden PSNR 保持 **86–87.5 dB** 且无竖纹。
3. **Full 71-block 大模型全量移植 (`v0.7`)**：完成 225 passes / 39 个 `.spv` 全链路移植并在 A770 实机 7 帧全链路计时验证：
   - `360p (640x360)`：Full = `47.89 ms` | Small = `27.19 ms`
   - `480p (854x480)`：Full = `64.12 ms` | Small = `37.26 ms`
   - `540p (960x540)`：Full = `74.61 ms` | Small = `43.56 ms`

### 阶段 B：宿主管线、捕获端与桌面端演进 (`v0.4`–`v0.9.10`)
| 版本 | 核心问题现象 / 里程碑主题 | 根因定位 | 最终修复与实现方案 |
|---|---|---|---|
| **v0.4–v0.6.1** | 暗场起雾、缺字「?」、HDR 模式下 WhitePoint 失效 | 暗部线性增益未按帧 Norm 归一化；缺少中文字体合并；HDR 分支覆盖 WhitePoint | 乘法黑位曲线 + 对数色度缩放；合并 `msyh.ttc`；按 `divisor * WhitePoint` 喂网并在合成端还原；新增 2-pass 串联与 `A770NR1` 分享码 |
| **v0.7–v0.8.1** | 高光提亮被吃掉一半；静止时人物皮肤变黑；黑神话无 DLSS 选项 | `TransferMode 1u` 被屏蔽；FP16 静态时域累加暗漂移；`Builtin` 模式误写 `Registry=false` | 解封 `TransferMode 1u` 与 `IntelShadowHold`；新增 `IntelAntiDrift` 周期刷新；自动优选 `winmm.dll` 与 `Builtin` 防双 Hook 闪退 |
| **v0.9–v0.9.1** | 新面板/皮肤环境分离需求；隔帧残影果冻；关闭提帧后画面变暗 | 合成阶段误绑未缩放游戏原始 MV 且未缓存对应 Proxy；抗暗漂移未彻底关闭累加 | 重构 RenoDX 风格深海青蓝面板 + 前后置双调色 + 动态分辨率；绑定转换后像素级 MV 并同帧缓存 `reuseProxyTex`；纯帧模式关闭时间累加；推出 Win32 原生启动器 |
| **v0.9.2** | 开游戏加加 (GamePP) 必现 `0xc0000005` 闪退；《蓝色星原》发黑发灰与纯黑块 | `GPP_VKLayer64.dll+0x3131` 在 `vkCreateInstance` 崩溃；OkLab `normalize(0)` NaN 除零及 `FastPasses` 对数低阈值黑块 | 初始化 Vulkan 前设置 `VK_LOADER_LAYERS_DISABLE=~implicit~` 等隔离环境变量；修复 OkLab 零向量保护与 `FastPasses` 负向缩放收敛；修正默认 `ShadowHold=0.45` |
| **v0.9.3** | 隔帧 NR 30Hz 闪烁、人物肤色来回闪、影子边缘粉色块 | `JitteredMV` 把重投影 MV 一并清零导致奇偶帧 100%/0% 跳变；复用帧跳过 `FastPasses`；线性混色后求 `log2(N/P)` 产生色度伪影 | 分离 `hasReprojMotion` 与 `useGameMotion`；复用帧同步执行一致 `FastPasses`；重写 `SampleNeuralSmart()` 为 12-tap 色彩引导匹配 + 亮度/色度置信度分离 |
| **v0.9.4** | 偶尔出现“闪电闪” | `UnityPlayer.dll` 早期未包裹命令列表或队列繁忙导致 `backend_bypass` 漏出 1 帧高亮原图；`_TYPELESS` MV 被拒 | `GameConfigs.h` 为 `azurpromilia.exe` 开启 `earlyUnityPlayerWrap`；新增 `InlineReuseJob` 内联复用兜底；复用帧不计入 `inFlight` 槽位；支持 `_TYPELESS` MV SRV |
| **v0.9.5** | DX11 游戏（dbghelp/winmm）无法触发超分+补帧+NR | `NVNGX_DLSS_Dx11.cpp` 在未配置时落回纯 DX11 FSR 2.2，且默认配置未开启 `FFX_on12` 与 `XeFG` | 开启 NR 时 DX11 自动选用 `Upscaler::FFX_on12`；预设 `Dx11Upscaler=ffx_12` + `FGOutput=xefg`；安装器自动清理同目录冲突旧代理 DLL |
| **v0.9.6** | Cabbird 等外置悬浮窗/Mod 管理器与 DX11+XeFG 共存崩溃 (`0xc0000374`) | 悬浮窗的 `1080x720` 分层窗口创建 D3D11 交换链时，OptiScaler 误拆正在运行的 `XeFG_Dx12` 主交换链 | 在 `DxgiSwapchainSizing.h` 新增 `IsSecondaryOverlayWindow()` 识别次级悬浮窗并在 `D3D11_Hooks` / `DxgiFactory_Hooks` / `DxgiFactory_WrappedCalls` 直接放行 |
| **v0.9.7** | 《鸣潮》运行时关闭 NR 瞬间显示器黑一下并触发 `D3D12Resources.cpp` `GPUCrash` | `ReleaseSession()` 在 GPU 仍执行合成命令列表时立即 `Reset()` `reuseTex`/`reuseProxyTex` 与 `inlineJobs`，且 `PollRelease()` 未检查 `dropped->Done()` 即调用 `ReleaseComposite()` | 为 `IntelJob` 与 `InlineReuseJob` 增加独立 `reuseTexRef`/`reuseProxyTexRef`；`ReleaseSession()` / `PollRelease()` 与模型切换统一等待在途作业与 `sideFence`/`gateFence` 空闲后再释放资源与卸载 Vulkan |
| **v0.9.8** | **负参数皮肤结构与防黑脸 + 内置 ReShade 手办质感套件** | 正参数范围受限且缺乏防压暗下限；外挂 ReShade 易与内置 Hook 冲突 | 后端 `small-a770` & `full-a770` 的 `nrb_vulkan_processor.cpp`（`resolve_model_controls`）与 `nr_bridge.h`（`skin_structure_enabled`）解封 `-2.0 ~ 2.0` 负数皮肤结构透传；`nr_input_adapter.hlsl` 加入 `SkinLift` 防压暗下限与 `ApplyFigurineStudioLook`（深度 MicroAO、局部 Clarity、MagicBloom、Filmic/ACES/AgX 色调曲线）；面板支持探测并无冲突加载 `ReShade64.dll`（`LoadReShade` + `RESHADE_DISABLE_GRAPHICS_HOOK`） |
| **v0.9.9** | **原生免注入捕获与看视频模式** | 强反作弊网游、部分老游戏与视频播放器无法通过代理 DLL 注入 | 新增 `a770-work/host-build/capture/nr_capture_app.cpp`（基于 Windows Graphics Capture + D3D11On12 + D3D12 + `nrvk_bridge.dll`），支持免注入捕获增强；`A770-Small-Manager.ps1` 新增「捕获与视频模式 (免注入)」独立页签与快捷入口 `OptiScaler-NR-捕获与视频模式.cmd` |
| **v0.9.10** | **捕获白屏/DeviceRemoved 根治 + 真 AI 推理接通 + 4 套预设/热更新 + Cabbird 1.2.1 兼容 + Stitch 暗黑 UI** | 捕获端直接对交换链建 UAV 触发 `DeviceRemoved`、缺少 BGRA→RGBA 转换、F10 模态卡死；Cabbird 1.2.1 新版透明叠加层被误拦截；首次离线自检缺父目录崩溃 (`0xC0000409`) | 捕获端改为内部 `blitTex` UAV + `CopyResource`，补充 D3D11On12 `BGRA→RGBA` 通道与状态锁定，修复 F10 菜单模态卡死，正式接通 `NRVK_AttachToBridge/Process/Retire`，新增 4 套预设 / `A770NR1` 分享码 / `capture_live.ini` 250ms 热更新；宿主 `DxgiSwapchainSizing.h` 新增 `IsForeignOverlayWindow()` 与 `IsForeignOverlayCaller()` 精准放行 Cabbird 1.2.1；`libxess_fg.dll` 升级至 `1.3.4.95`；修复 `A770-Small-Manager.ps1` 离线自检目录崩溃与 `Install-A770-Small.ps1` `Set-StrictMode` 报错；桌面端重构为 Stitch Arc Cockpit Dark 主题 |

---

## 5. 本开发资料包目录结构说明 (`00 ~ 06`)

```text
dev-research-bundle-v0.9.10/
├── 00-研发总览与技术白皮书-v0.9.10.md          # 本文件（全局架构、全版本根因与修复对照表）
├── FILE-MANIFEST.txt                           # 包内全部文件清单（字节数 + SHA-256）
├── 01-硬件探测与早期原型/                      # a770-prototype 硬件探测源码、REPORT.md 与早期矩阵验证着色器
├── 02-开发日志与里程碑文档/
│   ├── 会话记录/                               # 2026-11-30 ~ 2026-12-04 完整 102 轮研发会话实录与索引
│   ├── 里程碑报告/                             # FINAL-DELIVERY-REPORT.md、A770 开发指南、M1~M4A-OPT2 状态报告
│   ├── 全版本更新日志与说明/                   # 更新内容.txt (至 v0.9.10)、使用说明、README-A770 与上游 v0.7.3 基线说明
│   └── benchmarks/                             # 360p/480p/540p/720p Full & Small 测速与烟雾测试 JSON/TXT
├── 03-A770-Vulkan算子与推理后端/
│   ├── small-a770/                             # Small 31-block 38 个算子目录源码、构建校验脚本与 modified-cpp/
│   ├── full-a770/                              # Full 71-block 着色器源码、rebuild_full.py 与 modified-cpp/
│   └── diffs/                                  # 相对 SOURCE/FP16-Next/ 的全量 Unified Diff 与 BACKEND-DIFF-INDEX.md
├── 04-OptiScaler宿主完整补丁与源码/
│   ├── diffs/                                  # upstream-tracked-all.diff + 35 个 tracked 单文件 diff + intel-overlay diff
│   ├── modified-files/                         # 全部 47 个宿主源码文件（35 tracked + 12 untracked Intel 叠加层）
│   └── MODIFIED-FILES-INDEX.md                 # 宿主修改文件全量统计与模块归类表
├── 05-免注入捕获端与原生启动器源码/
│   ├── capture/                                # nr_capture_app.cpp (v0.9.10 1654 行)、build_capture.cmd、capture_live.ini
│   └── launcher/                               # ops_launcher.cpp/.rc/.manifest、make_icon.py
└── 06-桌面管理器与部署配置源码/
    ├── A770-Small-Manager.ps1 / Install-A770-Small.ps1 / *.cmd
    └── payload-configs/                        # OptiScaler.ini 与 nr_input_adapter.hlsl
```
