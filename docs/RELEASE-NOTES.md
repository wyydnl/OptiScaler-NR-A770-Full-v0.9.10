# v0.9.10 发行说明与历史版本要点

> 该项目由安曦和布丁制作完成（感谢@灰葉白鸠 与 @安曦 与@CC 提供资料）。



本目录是面向 **Intel Arc A770 (`PCI\VEN_8086&DEV_56A0`)** 深度重制的 OptiScaler-NR 自包含部署包：内置 **真 71 块 `Full` + Opt3 优化版 31 块 `Small` 双模型**，并配备 **深海青蓝现代游戏内面板 + 皮肤/环境分离 + 前后置双调色 + 动态分辨率稳帧 + 紧凑图标导航桌面管理器（深浅主题）+ 免注入 WGC 捕获与看视频模式**。

## v0.9.10 捕获 AI 残差与全局热键修复 + 新版紧凑 UI + Cabbird/XeFG 兼容

1. **修复 `OptiScaler-NR-Capture.exe` AI 神经残差与全局热键**：
   - 修复 `EnsureCaptureTextures()` 中 `IntelInputConstants.extrapolation` 被零初始化导致神经网络残差未叠加的问题（补全 `extrapolation=1.0`、`preExposure=1.0`、`shadowRange=0.15`、`hdrKnee=1.2`、`governor=3`）。
   - 修复交换链直接创建 UAV 导致的 `DeviceRemoved` 与 D3D11On12 `BGRA -> RGBA` 通道，接入真实 `nrvk_bridge.dll` 推理。
   - 升级为全局 `GetAsyncKeyState` 上升沿热键轮询（焦点在播放器/浏览器内也能响应）：`F7` 循环切换 4 套预设、`F8` 开关 NR、`F9` 分屏对比、`F10` 置顶覆盖（并拦截系统菜单防卡死）、`F11` 无边框全屏、`ESC` 退出。
2. **全新紧凑图标导航桌面管理器 + 深浅主题切换**：
   - 启动器重构为 `86px` 左侧图标+文字导航栏（`部署 / 管理 / 自检 / 捕获 / 日志`），支持右上角一键切换深色/浅色高对比主题，修复下拉框关闭态与数字输入框文字清晰度。
3. **游戏内 HUD/面板状态同步 + 3 套预设同步 + 教程更新**：
   - 游戏内面板与 HUD 实时同步显示 `NR: AI:Full` / `NR: AI:Small` / `NR: OFF`，并将 **3D 动漫/手办质感 (AgX)**、**2D 日式动漫 (Filmic)**、**真实电影 (ACES)** 接入游戏内 `预设与分享码`。
   - 升级 `libxess_fg.dll` 至 `1.3.4.95`，并在 `DxgiSwapchainSizing.h` 新增 `IsForeignOverlayWindow()` 与 `IsForeignOverlayCaller()` 兼容 Cabbird 1.2.1 等外置悬浮窗 + XeFG 补帧。

## v0.9.9 免注入「捕获模式 + 看视频模式」亮点

1. **新增 `OptiScaler-NR-Capture.exe` 与快捷入口 `OptiScaler-NR-捕获与视频模式.cmd`**：基于 WGC + D3D11On12 + `nrvk_bridge.dll` 实现免注入外部捕获，支持 PotPlayer / mpv / 浏览器看视频（默认开启 AgX 手办质感套件与负肤质防黑脸）及老游戏/模拟器窗口捕获，支持 `F8`–`F12` 实时热键与原屏穿透覆盖。
2. **桌面管理器新增「捕获与视频模式 (免注入)」标签页**：一键扫描并选中视频/游戏窗口启动增强。

## v0.9.8 负参数皮肤防黑脸 + 内置 ReShade 手办质感亮点

1. **真实负数「皮肤结构 (-1.50~2.00)」与「皮肤防压暗提亮」**：解除 `nrvk_bridge.dll` (Small & Full) 对负参数的屏蔽，支持在「皮肤与画面」页直接调节负肤质与 `SkinLift`，有效消除人物脸部过暗问题。
2. **内置「手办质感套件」与外部 ReShade 无冲突一键联动**：原生内置基于游戏真实深度的 **Micro-AO (仿 MXAO) + 局部雕塑微反差 (仿 Clarity) + 陶瓷柔光高光 (仿 MagicBloom) + Filmic / ACES / AgX 曲线**，并提供 **「手办质感」一键预设** 与 `LoadReShade` 无冲突加载开关。

## v0.9.7 运行时开关 NR 防黑屏闪退亮点

1. **根治《鸣潮》等 DX12 游戏开关 Intel NR 闪退与黑屏 TDR**：`IntelBackend::ReleaseSession()` 与 `PollRelease()` 不再于 GPU 命令列表尚未退休前强行释放 `reuseTex` / `reuseProxyTex`、`CommandAllocator` 或卸载运行时；为 `IntelJob` 与 `InlineReuseJob` 补充独立资源引用，并在会话关闭及 `Full/Small` 模型切换时严格等待在途作业与 `sideFence`/`gateFence` 完成后延迟释放。

## v0.9.6 第三方悬浮窗/Mod管理器防崩共存亮点

1. **修复外置悬浮窗/Mod 管理器与 DX11+XeFG 共存崩溃**：新增 `IsSecondaryOverlayWindow()` 识别次级悬浮窗 D3D11 交换链并在 `D3D11_Hooks` / `DxgiFactory_Hooks` / `DxgiFactory_WrappedCalls` 中直接放行，避免误毁主交换链导致 `0xc0000374` Runtime Error 崩溃。

## v0.9.5 DX11 全游戏超分+补帧+NR 通用修复亮点

1. **DX11 游戏开箱即用「超分 + XeFG 补帧 + Intel NR」**：开启 NR 时 DX11 自动选用 `FFX_on12` (`ffx_12`) 桥接路径，默认 `OptiScaler.ini` 预设 `Dx11Upscaler=ffx_12`、`Enabled=true`、`FGInput=upscaler`、`FGOutput=xefg`、`External=false`、`Dxgi=true`，且安装器不再对非白名单游戏自动关闭 FrameGen。
2. **自动清理冲突入口 + 适配《蓝色星原》**：安装器新增 `AzurPromilia`（默认 `winmm.dll`），并在安装时自动备份清理同目录残留的重复 OptiScaler 入口 DLL。

## v0.9.4 零漏帧“闪电闪”根治亮点

1. **彻底消除偶发“闪电闪”**：为 `azurpromilia.exe` 开启 `earlyUnityPlayerWrap` 包裹早期 Unity 命令列表；并在遇到未包裹/不可拆分命令列表或队列繁忙时启用 **Inline Reuse 内联复用兜底**，同时不再把复用帧计入 `inFlight` 并发配额，避免偶尔漏出一帧原图被 XeFG 插成闪电闪。
2. **修复运动矢量兼容性**：支持 `R16G16_TYPELESS` 等无类型 MV 视图并放宽重投影 MV 判定。

## v0.9.3 隔帧闪烁与影子色块根治亮点

1. **根治「隔帧 NR 提帧」30Hz 闪烁与人物肤色来回闪**：分离 JitteredMV 重投影标志，让《蓝色星原》等游戏也能获得真实像素级运动矢量用于隔帧重投影；隔帧复用同步执行一致的 `FastPasses` 并强制同帧成对缓存，同步修复「异步流水线」Proxy 帧间错配。
2. **根治移动阴影边缘粉色/洋红色块**：在 `SampleNeuralSmart()` 中引入 12-tap 色彩引导局部匹配，并将亮度与色度迁移置信度分离，遮挡边界自动锁死原图色相、不再跨明暗边界传递色差。

## v0.9.2 防闪退与黑块修复亮点

1. **自动屏蔽第三方 Vulkan 隐式层防闪退**：初始化内部 Vulkan 计算实例前自动隔离游戏加加（`GPP_VKLayer64.dll`）、OBS、RTSS 等全局监控层，不再触发 `0xc0000005` 闪退。
2. **修复《蓝色星原》发黑发灰与黑色色块**：修复 OkLab `normalize(0)` NaN 纯黑像素块与 `FastPasses` 暗区对数黑块；停止强抬非皮肤暗部消除灰雾感；修正默认 `IntelShadowHold=0.45`、`IntelColourLimit=0.50`、`IntelAutoExposure=0` 及三大预设参数。

## v0.9.1 OptiScaler-NR A770 修复与更名亮点

1. **修复「隔帧 NR 提帧」残影与果冻效应**：绑定已转换渲染像素运动矢量 `motion_`，保存上一帧 `reuseProxyTex` 同步重投影并增加遮挡/大位移平滑回退，复用帧跳过邻域二次滤波并正确回传 `reused` 成功状态。
2. **根治关闭「隔帧 NR 提帧」后画面立刻变暗**：在 `防黑化纯净帧模式`（`IntelAntiDrift=true`）下禁用引发 FP16 暗漂移的时间历史循环累加，调整默认 `IntelAutoExposure=0`、`IntelFastPasses=1.00`，并提升非皮肤暗部保护底线。
3. **品牌回归 OptiScaler-NR**：彻底去除误导性的 OpenNR 命名，统一回归 `OptiScaler-NR`。

## v0.9 OptiScaler-NR A770 旗舰重制版亮点

1. **仿 RenoDX 深海青蓝现代游戏内面板**：圆角 Toggle 开关、分段选择条、单项 `[R]` 复位键，新增「电影大片 (图1暗调高反差·Full 480p)」预设。
2. **皮肤 vs 环境分离控制 + 皮肤遮罩预览**：独立调节 `皮肤细节`/`皮肤色彩` 与 `环境细节`/`环境色彩`，可开启 `显示皮肤识别遮罩` 实时校对人物保护区。
3. **前置预处理 + 后置终调双管线同时生效**：前置预处理在喂入神经网络前改变光影结构，后置终调完成最终胶片色彩。
4. **动态分辨率稳帧 (`IntelDynamicRes`)**：按目标 FPS 带滞回自动切换 `720p/540p/480p/360p`。
5. **NyaRu 级智能桌面管理器**：支持拖放游戏 EXE、自动解析网易/燕云 `setting.ini` + `Built.version` 防止装错目录、自动识别异环 `HTGame` 走 `winmm.dll`，并新增「已安装游戏管理」集中管理页。

## v0.8.1 Flagship 兼容与防黑化修复

1. **静止时皮肤变黑双保险修复**：
   - ``nr_hdr_proxy.hlsl`` 新增皮肤与暗调防压黑保护，并抑制快速多层对肤色的负向压暗；
   - 宿主新增 `IntelAntiDrift=true`（每 180 帧自动温和刷新一次时域历史）与面板「立即重置历史」按钮。
2. **《燕云十六声》《黑神话：悟空》与无 DLSS 选项兼容增强**：
   - `OptiScaler.ini` 改用 `Dxgi=auto`、`NvngxDlssPath=auto`，同步补充 `OptiScaler\D3D12_OptiScaler\D3D12Core.dll`；
   - `Builtin` 模式不再强制写入 `Registry=false` / `User32=false`；
   - `auto` 入口代理对 `yysls`/`wwm`/`b1-Win64-Shipping` 自动选用 `winmm.dll`，管理器支持「强力 N 卡伪装」与 `Home` / `Insert` 热键切换。
3. **管理器体验修复**：
   - 修复 GUI 捕获安装/卸载日志时的中文乱码（UTF-8），增强「检测状态」日志反馈。

## v0.8 Flagship 旗舰版核心升级

1. **全新 WPF 暗黑蓝桌面图形化管理器（`A770-Small-Manager.cmd`）**：
   - 告别纯黑框命令行，双击即可弹出桌面 GUI，集成了显卡/驱动自动识别、EXE 选择与安装状态检测、代理/分辨率/挂载模式下拉配置、双模型 7 帧离线自检、SHA-256 校验与更新日志查看。
2. **D3D12 Root CBV 管线重构 + 望月 64×64 去尖峰自动测光 (`IntelAutoExposure = 1`)**：
   - 解除 64 DWORD 根常量封顶，喂入神经网络前使用望月同款双阶段测光（自动剔除高光尖峰并锚定编码均值 `0.45`），让模型明暗层次直接对齐 A/N 卡。
3. **DLSS5 快速多层优化 (`IntelFastPasses`) — 仅 ~1 ms 模拟 2–3 层光影，告别真双层卡顿**：
   - 单次推理后通过原图引导双边滤波分离光影与微细节，独立调节 `细节增强倍率` 与 `抑制边缘光晕`，搭配 `HUD 边缘保护` (`IntelHudFix`)，不跑第二遍神经网络即可获得多层质感。
4. **隔帧 NR 提帧 (`IntelFrameReuse`, 约 `+40%~47%` 帧率)**：
   - 偶数帧借助游戏运动矢量复用并重新合成 NR 结果，在 A770 上大幅拔高 `Small 540p` 与 `Full 480p` 的实战流畅度。
5. **低分辨率联合双边恢复 (`IntelBilateralRecover`) + OkLab 色偏限制 (`IntelColourLimit`) + HDR 高光保护 (`IntelHdrProtect`)**：
   - 消除低分放大糊边与背景光渗色，锁定人物肤色与浅色发丝（如粉紫发）原色相不被蓝光/冷光背景染青，同时吃满 100% 立体光影。
6. **游戏内 `Home` 面板置顶「Arc A770 DLSS5 加速与画质增强」+ 两套旗舰一键预设**：
   - **`旗舰畅玩 (Small 540p·隔帧+2.0层·护色)`**（日常流畅首选）
   - **`旗舰画质 (Full 480p·隔帧+1.6层·护色)`**（高光影质感首选）

## v0.7 Studio Full 重大升级（方案 A 宿主解封 + 方案 B 真 71 块 Full 模型移植）

- **方案 A — 解除宿主着色器高光削波 (`TransferMode 1u`) + 默认暗部保留提升至 `0.80`**：
  - 启用 ``nr_hdr_proxy.hlsl`` 中的 `TransferMode 1u`（按 `DisplayCurve` 逆导数衰减补偿高亮像素），不再丢失高光区/亮肤色 `+1 stop` 的光影重塑效果。
  - 将 `IntelShadowHold`（`暗部效果强度`）默认值及所有预设从 `0.25–0.35` 提升至 `0.80`，避免夜景/室内暗部被衰减掉 40%–70% 的模型效果。
- **方案 B — 真 71-block `Full` 模型完整移植到 Intel Arc A770 (`8x8x16` + SLM)**：
  - `payload\nr-intel\full\` 现已搭载真正的 **71-block Full 优化模型（225 passes，39 个实跑 SPV 全量适配 A770 `8x8x16` + SLM <= 32 KiB）**，不再映射为 Small。
  - 在 `Home` 菜单 **`核心与模型 -> 网络模型`** 中可随时切换 **`完整 Full (71块)`** 或 **`精简 Small (31块)`**；新增 **`完整光影默认 (Full 71块·480p)`** 一键预设按钮。
- **本机 Intel Arc A770 实测性能参考**（离线 7 帧全链路，开启逐 pass 计时）：
  - **360p (640x360)**：`Full = 47.89 ms` | `Small = 27.19 ms`
  - **480p (854x480)**：`Full = 64.12 ms` | `Small = 37.26 ms`
  - **540p (960x540)**：`Full = 74.61 ms` | `Small = 43.56 ms`
  - 默认配置保持 `Small + 540p` 以确保开箱流畅帧率；追求与演示视频一致的强光影/材质重塑时，请在菜单切换 **`完整 Full (71块)`**（建议配 `360p–480p` + `XeFG` 帧生成）。

## v0.6.1 Studio Multipass 修正与提帧版（修复 HDR 白点变青发黑 + 双提帧方案）

- **修复 HDR/Divisor 下白点方向与覆盖 Bug**：``nr_hdr_proxy.hlsl`` 现将 `白点提亮 (WhitePoint = 1.99x)` 正确乘入 `divisor`（缩小模型代理白点以通透提亮人物并保护高光与粉发色彩），彻底解决《鸣潮》等 HDR 游戏夜景开双层后发色偏青、人脸发黑的问题。
- **两套针对 A770 优化的「塔烛风」预设**：
  - **`塔烛极速 (单层高帧·480p)`（推荐）**：单层 `1.60` 强度 + `肤质 0.03` + `色调强度 0.60` + `WhitePoint 1.99x` + `CAS 0.35`，帧率约为 540p 双层的 **2–3 倍**。
  - **`塔烛双层 (真2层·360p)`**：自动切到 `360p` 跑真 2 层串联（`1.25 -> 1.50`、`肤质 0.80 -> 0.03`、`WhitePoint 1.99x`、`CAS 0.40`），比 `540p` 单层还快。
- **新增「异步流水线提帧 (少等GPU)」可选开关**：在 **`核心与模型`** 页支持切到非阻塞流水线复用上一帧 NR 缓存以减少 GPU 等待，可进游戏按需开关对比帧率。

## v0.6 Studio Multipass 升级说明（双层叠加 NR + 第 2 层独立参数 + 提亮 (× 曝光) + 「塔烛双层 (图2风)」）

- **真双层叠加 NR（`叠层数量 = 2 层` + 第 2 层独立参数）**：参考视频中 Mochizuki 双层串联思路，在 **`核心与模型`** 页新增 `叠层数量 (1 层 / 2 层)` 与 `第 2 层独立参数` 折叠面板（可单独设置第 2 层的风格、模型强度、结构强度、局部色调、自动遮罩与独立肤质）。第 1 层输出直接串联送入第 2 层推理，最终再与原始输入做一次统一 Look / 高光保护 / 调色 / CAS 合成。
- **新增「提亮 (× 曝光)」(`IntelInputGain`)**：在 **`画面增强 (Look)`** 页与 ``nr_hdr_proxy.hlsl`` 中新增代理曝光增益（`0.25x–4.00x`），可放大送入神经网络的代理亮度（如 `1.99x`）而不直接过曝原图，让模型按明亮日光场景重建光影。
- **新增「塔烛双层 (图2风)」一键预设**：在 **`预设与分享码`** 页对照截图参数预设好双层参数（`第 1 层 强度 1.50 / 结构 1.50 / 肤质 1.00`，`第 2 层 强度 2.00 / 结构 1.00 / 肤质 0.03`，`细节 1.50 / 提亮 1.99x / 最大提亮 1.38 / 高光保护 0.80 / CAS 0.25`），原「日系暖阳」改名为 **`日系暖阳 (溪希风)`**。
- **升级提醒（重要）**：从 `v0.5 / v0.5.1` 升级到 `v0.6` 时，请务必同时更新游戏目录中的 **`OptiScaler.dll`（入口 DLL）** 和 **`nr_hdr_proxy.hlsl`**，否则 `提亮 (× 曝光)` 常量不匹配。

## v0.5.1 Studio + Opt3 升级说明（修复中文 `?` 缺字 + 新增「日系暖阳 (图2风)」预设）

- **自动系统 CJK 字库回退（彻底解决 `?` 缺字）**：在内置精简 `NotoSansSC-Menu.ttf`（仅 1,035 字）之后按需延迟合并 Windows 系统 **`微软雅黑 (msyh.ttc)`**（备选 `simhei.ttf` / `simsun.ttc`），覆盖源码全部 772 个文件中用到的汉字与中文标点（缺失字数 **0**），修复「专?调色 / 色? / 自然??度 / 电影?? / 剪?板??」等显示问题。
- **新增「日系暖阳 (图2风)」预设**：在 **`预设与分享码`** 页新增贴合《蓝色星原》金发阳光通透草地观感的一键预设（`7650K` 暖阳、`肤质结构 0.28`、森林暗影加深 `阴影 -0.35` + 中间调提亮 `+0.14` + `CAS 0.35`）。
- **已安装 v0.5-studio-opt3 的快速升级**：只需将本包 `payload\OptiScaler.dll`（或 `host-build\out\OptiScaler.dll`）覆盖到游戏目录中对应入口 DLL 名称即可，无需重拷 700+ MB 模型。

## v0.5 Studio + Opt3 升级说明（Opt3 提帧优化 + 后置 CAS 微锐化 + 工程防错门禁）

- **Opt3 算子与 SIMD 占有率优化**：针对 `history-f01`、`f19-small-f2`、`f20-plain` 的 Stage 0 特征准备、Stage 3/9 残差融合写回、Stage 5/7 256 线程全满协作归约重构，实测核心重算子提速 `10.6%–36.4%`、Golden PSNR 保持 `86–87.5 dB`（4/4 验证集零竖纹）。
- **新增「细节微锐化 (CAS)」(`IntelSharpness`)**：在 **`画面增强 (Look)`** 页新增自适应亮度边缘微锐化（`0.00–1.00`，含暗部保护防噪点放大），几近零耗时恢复 `540p` 下采样时的发丝/衣纹高频锐度；预设及 `A770NR1:` 分享码（`,sp=` 字段）同步支持。
- **工程重构（R1+O13+R4+R6）落地**：`shader-spec.json` 单一源 + 构建期 SLM/Bank-Conflict 硬门禁；安装器支持驱动版本检测与记录。

## v0.4.1 Studio 修正（修复极暗/夜景发白发灰问题）

- **修复未归一化线形黑电平增益发灰（核心）**：`ApplyProGrading` 现按帧归一化尺度（`Norm / Divisor`）进行分区曝光与对比度运算，并移除线性黑位加法抬升（改用无雾霾纯乘法黑位曲线），彻底消除 Pre-SR 暗场/夜景泛白起雾问题。
- **修正 `ColorStrength` 外推算法**：在 `ResolvePixel` 对数空间直接缩放色度偏移，防止过保和或去饱和发灰；默认预设改为基于 `经典`（`IntelStyle=0`）的高对比鲜明参数。

## v0.4 Studio 升级说明（融合 033 外观/Look/分享码思路 + 保留 v0.2 子目录隔离）

- **全新 4 标签页 Studio UI（黑灰 + 珊瑚橙配色）**：按 `Home` 呼出面板后，在「DLSS 神经渲染」下直接使用 **`核心与模型`** / **`画面增强 (Look)`** / **`专业调色`** / **`预设与分享码`** 四个分页，告别冗长滚屏。
- **033 同款 Look 提亮/压暗分离 + 防死黑上限**：在 **`画面增强 (Look)`** 页新增 **`提亮强度 (Brighten)`**、**`压暗强度 (Darken)`**、**`最大提亮/压暗上限 (档)`** 与 **`高光保护 (档)`**，专治 NR 压黑画面或高光发灰。
- **前置 / 后置双阶段调色 + 真实开尔文色温 (`3000K–10000K`)**：支持在「**`NR 之前 (前置喂入模型)`**」或「**`NR 之后 (后置调色)`**」应用 11 项调色参数。
- **`A770NR1:...` 参数分享码一键复制与导入**：在 **`预设与分享码`** 页除提供 **`默认中性` / `自然通透` / `二游亮彩 (防压黑)` / `电影胶片`** 4 套预设外，还支持一键生成带 CRC16 校验码的参数码复制到剪贴板，或从剪贴板一键粘贴导入群友分享的调色方案。
- **支持库隔离（继承自 v0.2）**：`libxess.dll`、`libxess_fg.dll`、`libxell.dll`、`amd_fidelityfx_*.dll`、`nvngx_dlss.dll`、`fakenvapi.dll`、`dxcompiler.dll` 等 19 个超分/帧生成支持文件统一隔离在 **`OptiScaler\` 子目录**，通过 `OptiScaler.ini` 的 `[Libraries]` 加载，彻底避免与自带 XeSS 插件的 Unity DX12 游戏发生版本冲突黑屏。
- **未知游戏帧生成默认安全关闭**：除预设白名单游戏外，新安装到未知单机游戏时 `[FrameGen]` 默认设为 `Enabled=false`、`FGInput=nofg`、`FGOutput=nofg`，避免启动阶段 SwapChain 钩子黑屏；进入游戏正常显示画面后，可在 `Home` 菜单中按需开启 `XeFG`。
- **请使用纯英文游戏目录**：Intel NR 后端 (`nrvk_bridge.dll`) 加载 `nr-intel\small\manifest` 依赖纯英文路径，若目录含中文或全角符号可能无法激活 NR。

## 推荐用法：交互式防误操作管理器

1. **退出目标单机离线 DX12 游戏**。
2. 双击 **`A770-Small-Manager.cmd`**（或直接双击 `Install-A770-Small.cmd` / `Uninstall-A770-Small.cmd` 无参数时也会进入管理器）：
   - **[1] 安装**：分步选择游戏主渲染 EXE、OptiScaler 入口代理 DLL、NR 输入分辨率（默认 `540`）、挂载模式（`Enhanced`/`Builtin`）与是否预检，**最终必须二次确认 (`y`) 才会写入游戏目录**。
   - **[2] 卸载并还原**：读取游戏目录 `intel-nr-install.json`，展示版本号、代理名与备份目录，**确认 (`y`) 后才按清单清理并逐字节还原被替换的文件**。
   - **[3] 本地 7 帧离线自检**：在不改动任何游戏目录的情况下验证 A770 驱动与包完整性。
   - **[4] 导出诊断日志**：将 `OptiScaler.log` / `OptiScaler.ini` / `status.json` 打包到本目录 `logs/` 下。

## 支持的 7 种 OptiScaler 入口代理 DLL

管理器与命令行（`-ProxyDll`）均支持切换以下入口文件名：
- `dxgi.dll`（默认 `auto` 首选）
- `winmm.dll`
- `d3d12.dll`
- `dbghelp.dll`
- `version.dll`
- `wininet.dll`
- `winhttp.dll`

命令行示例：
```powershell
powershell -ExecutionPolicy Bypass -File .\Install-A770-Small.ps1 -GameDir "X:\Game\...\Game.exe" -ProxyDll winmm.dll -InputHeight 540
powershell -ExecutionPolicy Bypass -File .\Install-A770-Small.ps1 -GameDir "X:\Game\...\Game.exe" -Uninstall
```

## 重要适用范围说明

- **仅限单机离线 DX12 游戏**。如《鸣潮》等联网游戏带有启动器文件完整性校验与内核/客户端反作弊，无论代理 DLL 命名为 `dxgi.dll` 还是其他名称，修改/写入游戏目录都会触发文件校验提示（"检测到游戏文件缺失/异常"）或被反作弊拦截，**本工具不提供也不支持任何反作弊/校验绕过**。
- **A770 游戏内菜单设置（按 `Home` 打开 OptiScaler，左上角默认显示详细帧率与模式信息）**：
  - NR 模型默认 **精简 Small**（`IntelNetworkModel=1`）；`nr-intel/full` 当前已安全硬链接为 A770 Small 别名，避免误切 Full 产生竖纹。
  - 推荐 `IntelInputHeight=540`（追求帧率可调 `360` / `480`），补帧路由 `FGOutput=xefg`。
