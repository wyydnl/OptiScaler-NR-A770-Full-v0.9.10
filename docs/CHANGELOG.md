# 版本更新日志

> 该项目由安曦和布丁制作完成（感谢@灰葉白鸠 与 @安曦 与@CC 提供资料）。

适配显卡：Intel Arc A770 (VEN_8086&DEV_56A0) / Windows DX12 与 DX11 离线单机游戏
实测环境：驱动 32.0.101.9175 | Vulkan 1.4.359 | Cooperative Matrix 8x8x16-sg32

一、完整更新内容

[v0.9.10 OptiScaler-NR A770 捕获白屏修复 + 4套预设/调色板/分享码 + Cabbird 1.2.1 兼容版]（当前最新版）
1. 根治 OptiScaler-NR-Capture.exe 看视频白屏与 DeviceRemoved 闪退：
   - 修复交换链直接创建 UAV 导致的 DeviceRemoved，改为内部 blitTex UAV + CopyResource 到交换链；
   - 补充 D3D11On12 B8G8R8A8_UNORM -> R8G8B8A8_UNORM 计算转换通道并固定 NON_PIXEL_SHADER_RESOURCE 状态；
   - 修复 IntelInputAdapter::Initialize 深度视图格式与 BLACK_BRUSH 窗口背景，新增 logs\capture.log 诊断日志。
2. 4 套预设 + 完整调色板 + A770NR1 分享码 + 250ms 热更新：
   - 捕获端与桌面管理器新增「3D 动漫/手办质感 (AgX)」「2D 日式动漫 (Filmic)」「真实电影 (ACES)」「游戏窗口捕获」
     4 套预设（支持 F7 实时循环切换）、曝光/对比/饱和/鲜艳/色温/阴影/高光/锐化/手办套件等完整调色板、
     A770NR1:... 分享码生成/导入，以及 capture_live.ini「实时应用到运行中的窗口」热更新；
   - 同步在游戏内面板「预设与分享码」新增 3D 动漫/手办质感、2D 日式动漫、真实电影 3 套视觉预设。
3. 第三方外挂/Mod 管理器兼容（已实测《蓝色星原》+ Cabbird 1.2.1 + XeFG 补帧稳定运行）：
   - 在 DxgiSwapchainSizing.h 新增 IsForeignOverlayWindow() / IsForeignOverlayCaller()，精准放行外部透明叠加层
     创建的交换链，避免误套 XeFG 补帧导致的卡死与堆损坏闪退。
4. 补帧组件升级：内置 XeFG 补帧库 libxess_fg.dll 从 1.3.1.78 升级至 1.3.4.95。
5. 管理器与安装脚本稳健性修复（合入群友实测反馈）：
   - 修复 A770-Small-Manager.ps1 首次运行「双模型离线自检」时因 offline_test_out 父目录不存在导致 NrOfflineCheck.exe 异常中止 (0xC0000409) 的问题；
   - 修复 Install-A770-Small.ps1 在 Set-StrictMode 下更新已安装游戏列表遇到空/缺省 gameDir 属性时报错的问题。
6. 捕获模式真 AI 推理接通 + F10 防卡死 + Stitch 驾驶舱界面升级：
   - 捕获程序 OptiScaler-NR-Capture.exe 正式接入 nrvk_bridge.dll (NRVK_AttachToBridge / Process / Retire) 与短路径兼容，
     实测 Full/Small 模型在 WGC 视频捕获下真机推理通过 (rc=0, vk_ready=1, d3d_ready=1)；
   - 修复捕获窗口按 F10 误触 Windows 菜单栏模态循环导致界面卡死的问题；
   - 使用 Google Stitch (OptiScaler-NR Arc Cockpit Dark 设计系统) 重构桌面启动器界面，优化深色主题层级、
     状态徽章与暗色下拉框对比度。

[v0.9.9 OptiScaler-NR A770 外部捕获与看视频模式全能版]
1. 新增 Intel Arc A770 原生免注入「捕获模式 + 看视频模式」(OptiScaler-NR-Capture.exe)：
   - 基于 Windows Graphics Capture (WGC) + D3D11On12 + D3D12 + A770 nrvk_bridge.dll
     打造，无需向目标进程注入任何 DLL，即可对强反作弊网游、DX9/OpenGL 老游戏、模拟器、
     PotPlayer / mpv / Chrome / Edge / B站视频流进行实时 DLSS5 NR 神经渲染增强；
   - 默认集成 v0.9.8 负参数皮肤结构 (-0.40) + SkinLift 防黑脸 + 内置手办质感套件 (AgX/MicroAO/Bloom)
     + 隔帧 NR 提帧；支持热键 F8 对比原图、F9 开关手办套件、F10 切 Full/Small、F11 全屏、F12 原屏穿透。
2. 桌面管理器升级 (A770-Small-Manager.ps1) + 快捷启动器 (OptiScaler-NR-捕获与视频模式.cmd)：
   - 新增「捕获与视频模式 (免注入)」独立标签页，支持自动扫描并标注 [视频/网页] 窗口、
     切换看视频/游戏捕获/整屏捕获预设、调节模型/分辨率/负肤质并一键启动。

[v0.9.8 OptiScaler-NR A770 负参数皮肤防黑脸 + 内置ReShade手办质感版]
1. 解封真实负数「皮肤结构 (-1.50~2.00)」与「皮肤防压暗提亮 (SkinLift)」：
   - 修复 nrvk_bridge.dll (Small & Full) 原协议将负数强行当作“跟随全局结构”的问题，
     当开启「独立皮肤结构」后，可自由拉动 -1.50~2.00（负参数反推模型减缓脸部压暗）；
   - 在 nr_input_adapter.hlsl 中配合负肤质与 SkinLift 抬高皮肤防压暗下限（最高 0.96x）
     并加入通透瓷肌中调补偿；同步把开关直接置顶至「皮肤与画面」页并支持第 2 层独立调节。
2. 内置「手办质感套件 (仿 ReShade 风格 · 约 0.3ms)」与「外部 ReShade 无冲突联动」：
   - 面板原生内置 4 项“手办/陶瓷立体质感”核心管线：深度微环境光遮蔽（仿 MXAO，直接读取
     游戏真实深度缓冲）、局部雕塑微反差（仿 Clarity）、陶瓷柔光高光（仿 MagicBloom）
     与可切换色调曲线（Filmic / ACES / AgX 手办）；
   - 面板「皮肤与画面」页新增 ReShade64.dll 探测与「启动时自动无冲突加载 ReShade64.dll」
     一键开关（LoadReShade + RESHADE_DISABLE_GRAPHICS_HOOK 保护）；
   - 预设页新增一键「手办质感 (内置ReShade·负肤质防黑脸)」预设，A770NR1 分享码同步扩展兼容。

[v0.9.7 OptiScaler-NR A770 运行时开关NR防黑屏闪退修复版]
1. 根治《鸣潮》等 DX12 游戏运行时关闭 Intel NR 瞬间 GPU 崩溃/显示器黑屏闪退 (D3D12Resources.cpp GPUCrash)：
   - 修复 IntelBackend::ReleaseSession() 在在途 GPU 合成命令列表尚未执行完毕时立即 Reset()
     reuseTex / reuseProxyTex 与清空 inlineJobs 导致 GPU 访存页错误/TDR 的问题；
   - 修复 IntelBackend::PollRelease() 未等待 dropped->Done() 即调用 ReleaseComposite()
     销毁仍在执行的 CommandAllocator / CommandList 与输出资源导致的资源竞争崩溃；
   - 为 IntelJob 与 InlineReuseJob 增加独立的 reuseTexRef / reuseProxyTexRef 引用计数，
     并让 ReleaseSession() / PollRelease() 与 Full/Small 模型切换统一等待所有在途作业与
     sideFence / gateFence 退休后再安全卸载 Vulkan 运行时与释放缓存纹理。

[v0.9.6 OptiScaler-NR A770 第三方悬浮窗/Mod管理器防崩共存版]
1. 修复外置悬浮窗/Mod 管理器（如 Cabbird 等）与 DX11+XeFG 共存时崩溃弹窗 (Runtime Error / 0xc0000374)：
   - 在 DxgiSwapchainSizing.h 新增 IsSecondaryOverlayWindow()，识别游戏主交换链激活期间由
     WS_EX_LAYERED / WS_EX_TOOLWINDOW / WS_EX_TRANSPARENT / WS_EX_NOACTIVATE 或有 Owner
     的次级悬浮窗创建的 D3D11 交换链；
   - 在 D3D11_Hooks.cpp、DxgiFactory_Hooks.cpp 与 DxgiFactory_WrappedCalls.cpp 中对次级悬浮窗
     交换链直接放行，不再误拆正在运行的 XeFG 主交换链导致堆损坏崩溃。

[v0.9.5 OptiScaler-NR A770 DX11 全游戏超分+补帧+NR 通用修复版]
1. 全局打通 DX11 游戏「超分 + XeFG 补帧 + Intel NR」管线：
   - NVNGX_DLSS_Dx11.cpp：在开启 NR 时，DX11 游戏默认自动选用 FFX_on12 (FSR 3.X w/Dx12)
     桥接路径，不再落回纯 DX11 FSR 2.2 导致 NR 完全无法触发；
   - 默认 payload\OptiScaler.ini 同步补全 Dx11Upscaler=ffx_12、Enabled=true、FGInput=upscaler、
     FGOutput=xefg、External=false 与 Dxgi=true，所有 DX11/DX12 游戏开箱即用 XeFG 与 NR。
2. 安装器智能适配与冲突入口自动清理 (Install-A770-Small.ps1)：
   - 移除对非白名单游戏自动禁用 FrameGen 的限制；
   - 新增 AzurPromilia 专属识别，默认走 winmm.dll；
   - 安装时自动检测并备份清理同目录内残留的旧 OptiScaler 代理 DLL，杜绝双份注入抢 Hook。

[v0.9.4 OptiScaler-NR A770 零漏帧“闪电闪”根治版]
1. 彻底消灭《蓝色星原》偶发“闪电闪”（backend_bypass 漏帧回退原图）：
   - 在 GameConfigs.h 中为 azurpromilia.exe 开启 earlyUnityPlayerWrap，从首帧起包裹
     UnityPlayer.dll 创建的早期 DIRECT 命令列表，避免轮换到未包裹列表时跳过 NR；
   - 新增「Inline Reuse 内联复用兜底」路径：即使游戏切到未包裹/不可拆分的命令列表或
     并发队列繁忙，只要已有缓存的 (reuseTex, reuseProxyTex)，也会直接在当前命令列表上
     内联执行 NR 复用合成，不再突然吐出 1 帧未处理高亮原图导致 XeFG 3x 插出闪电闪；
   - 修正 inFlight 并发计数不再把不提交网络的 reuse 帧算入，并将单 Pass 上限放宽到 5 槽。
2. 修复重投影运动矢量兼容性（支持 _TYPELESS MV 与无视 createFlagsKnown 阻塞）：
   - nr_intel_composite.h 新增 motion_srv_format() 支持 R16G16_TYPELESS 等无类型 MV 视图；
   - 放宽 hasReprojMotion 判断条件并在异常时输出一次性诊断日志。

[v0.9.3 OptiScaler-NR A770 隔帧闪烁与影子色块根治版]
1. 根治「隔帧 NR 提帧」30Hz 明暗闪烁与人物肤色来回闪：
   - 分离 JitteredMV 标志：即使游戏启用了抗锯齿抖动运动矢量（如《蓝色星原》等 Unity/UE 游戏），
     宿主也会为隔帧重投影与着色器输出精确像素级运动矢量（同时保持内部时域历史零污染），
     不再因 MV 被强制置零导致角色一移动就退化成「奇数帧 100% NR ↔ 偶数帧 0% NR」的 30Hz 闪烁；
   - 隔帧复用帧同步运行一致的 FastPasses 邻域对比增强，消除奇偶帧亮度/反差跳变（“打雷闪”）；
   - 开启「隔帧 NR 提帧」时强制同帧成对缓存 (nrOutput, proxy)，同步修复「异步流水线」帧间 Proxy 错配。
2. 根治移动阴影边缘粉色/洋红色块：
   - 改写 SampleNeuralSmart() 复用算法：不再把上帧 Proxy/Neural 与当前像素线性混色后再求 log2(N/P)；
   - 改为先在运动矢量预测位置 ±3~8px 范围内做 12-tap 色彩引导局部匹配以追回移动角色，
     再将亮度与色度置信度完全分离（边缘遮挡区自动清零色度迁移并平滑收敛亮度），彻底消灭影子边缘粉红光晕。

[v0.9.2 OptiScaler-NR A770 防闪退与黑块修复版]
1. 彻底修复后台开启游戏加加 (GamePP) / OBS / RTSS 时开 NR 闪退：
   - 宿主在初始化内部 Vulkan 计算实例前自动屏蔽第三方全局隐式 Vulkan 层
     （VK_LOADER_LAYERS_DISABLE=~implicit~ 与 DISABLE_GAMEPP_LAYER=1 等），
     防止 GPP_VKLayer64.dll 等外部层在 vkCreateInstance 时触发 0xc0000005 崩溃。
2. 彻底修复《蓝色星原》等游戏开启 NR 后发黑、发灰与黑色色块问题：
   - 修复 OkLab 色偏保护中 normalize(lerp(...)) 在互补色下除零产生 NaN 纯黑像素块；
   - 修复 FastPasses 对数差分低阈值导致的暗区黑块，收紧负向缩放并限制最大压暗；
   - 非皮肤暗部不再被强行抬成灰雾，并把默认参数修正为 IntelShadowHold=0.45、
     IntelColourLimit=0.50、IntelAutoExposure=0、IntelFastPasses=1.00，
     同步更新「旗舰畅玩 / 旗舰画质 / 电影大片」三套一键预设。

[v0.9.1 OptiScaler-NR A770 修复与更名版]（修复隔帧残影果冻 + 修复关闭提帧变暗 + 回归 OptiScaler-NR）
1. 修复「隔帧 NR 提帧」残影与果冻效应：
   - 修复 composite 阶段绑定未缩放游戏原始运动矢量的 Bug，改为读取已转换像素级运动矢量；
   - 同步缓存并重投影上一帧 Proxy，配合遮挡/大位移置信度回退与复用帧 FastPasses 隔离，
     消除镜头移动时的双层残影与果冻扭曲；修复复用帧误报 LMXXF_NR_FAILED。
2. 根治关闭「隔帧 NR 提帧」后画面变暗：
   - 「防黑化纯净帧模式 (IntelAntiDrift=true)」彻底关闭导致 FP16 暗漂移的时间历史循环累加；
   - 默认参数优化为 IntelAutoExposure=0、IntelFastPasses=1.00，并抬高非皮肤暗调保护底线。
3. 命名统一回归 OptiScaler-NR：去除误导性的 OpenNR 命名，全部统一为 OptiScaler-NR Intel Arc A770 v0.9.1。
   - 新增零黑框原生 Win32 GUI 启动器 OptiScaler-NR-A770-启动器.exe（带专属图标、未解压防呆提示、支持拖放游戏 EXE）；

[v0.9 OptiScaler-NR A770 旗舰重制版]（青蓝现代面板 + 皮肤/环境分离 + 双调色 + 智能管理）
1. 游戏内面板视觉重制（仿 RenoDX 深海青蓝风格）：
   - 全新圆角滑动开关、青蓝高亮分段按钮（模型/分辨率/风格/层数）、每项滑块右侧
     新增一键单独复位键 [R]，顶部实时状态栏一目了然。
2. 皮肤 vs 环境分离调节 + 皮肤遮罩实时预览：
   - 新增「皮肤细节」「皮肤色彩」「环境细节」「环境色彩」4 项独立控制，
     配合「显示皮肤识别遮罩」粉紫预览开关，既可把建筑光影拉满又不糊脸不黑脸。
3. 前置预处理 + 后置终调双管线同时生效：
   - 新增「前置预处理」(IntelPreEnabled: 曝光/对比/饱和/暗部偏移) 在进网前改变
     模型打光判断，与「后置终调」同时开启，轻松复刻「电影大片 (图1暗调高反差)」质感。
4. 动态分辨率稳帧 (IntelDynamicRes)：
   - 可设定目标 FPS，在 720p/540p/480p/360p 间带滞回自动平滑升降档，兼顾截图清晰与战斗流畅。
5. NyaRu 级智能桌面管理器：
   - 支持直接把游戏 EXE 拖入窗口或拖到 A770-Small-Manager.cmd 图标一键定位；
   - 自动识别网易/燕云十六声 setting.ini 与 Built.version，精准锁定 Win64rh/Win64r 活体目录；
   - 新增「已安装游戏管理」页签，集中查看所有已部署游戏，一键切换 Home/Insert 热键、导日志或卸载。

[v0.8.1 Flagship 兼容与防黑化修复版]
1. 静止时皮肤变黑双保险修复：
   - 着色器新增皮肤与暗调防压黑保护（Skin & Static-Drift Anti-Blackening Guard）
     并降低快速多层对皮肤的负向压暗增益；
   - 宿主新增「静止防皮肤变黑 (IntelAntiDrift=true，默认开启)」，连续单层静止每 180 帧
     自动温和刷新一次时域历史，面板同步提供「立即重置历史」按钮。
2. 燕云十六声 / 黑神话悟空 / 无 DLSS 选项兼容增强：
   - OptiScaler.ini 改用 Dxgi=auto 与 NvngxDlssPath=auto，不再覆盖宿主内置游戏规则；
   - 修复 Builtin 模式误写 Registry=false 导致黑神话等游戏没有 DLSS 选项的问题；
   - auto 入口代理对燕云 (yysls/wwm) 与黑神话 (b1-Win64-Shipping) 自动优选 winmm.dll，
     选中黑神话时管理器自动切至 Builtin 模式以避开 Denuvo/注册表双重 Hook 闪退；
   - 管理器新增「强力 N 卡伪装 (无 DLSS 选项时勾选)」与「菜单呼出热键 (Home / Insert)」。
3. 管理器乱码与状态检测修复：
   - 修复 GUI 捕获安装/卸载日志时的 UTF-8/GBK 编码乱码问题；
   - 点击「检测状态」现可向日志区输出目录、代理、模型与备份详情。

[v0.8 Flagship 旗舰版]（画质对齐望月 + 隔帧/快速多层提帧 + WPF 桌面端）
1. 全新 WPF 暗黑蓝桌面图形化管理器 (A770-Small-Manager.cmd)：
   - 升级为现代桌面 GUI，集成显卡/驱动识别、游戏 EXE 选择与安装状态检测、
     7 种代理 DLL / 分辨率 / 挂载模式一键配置、双模型离线自检与 SHA-256 校验。
2. D3D12 Root CBV 重构 + 望月 64x64 去尖峰自动测光 (IntelAutoExposure=1)：
   - 解除 64 DWORD 根常量限制，自动剔除高光尖峰并锚定编码均值 0.45，
     让模型进网对比度与动态范围直接对齐 A/N 卡。
3. DLSS5 快速多层优化 (IntelFastPasses 1.0~3.0 + 细节增强 + 抑制边缘光晕 + HUD保护)：
   - 单次推理后用原图引导双边分离模拟 2~3 层 DLSS5 光影层次（仅约 0.8ms），
     彻底解决真双层跑两次卡顿的问题。
4. 隔帧 NR 提帧 (IntelFrameReuse，约 +40%~47% 帧率)：
   - 偶数帧借助运动矢量复用并重合成上一帧 NR 结果，大幅提升 Small 540p 与
     Full 480p 的实战帧率。
5. 低分辨率联合双边恢复 (IntelBilateralRecover) + OkLab 护发护肤 (IntelColourLimit)：
   - 消除低分放大糊边与边缘渗色，锁定人物肤色与浅色发丝（粉紫发等）原色相，
     避免被冷色背光染青发灰，同时保留 100% 立体光影；另增 HDR 高光保护。
6. 游戏内 Home 面板置顶「Arc A770 DLSS5 加速与画质增强」并新增两套旗舰预设：
   - 「旗舰畅玩 (Small 540p·隔帧+2.0层·护色)」
   - 「旗舰画质 (Full 480p·隔帧+1.6层·护色)」

[v0.7 Studio Full]
1. 方案 A — 宿主着色器与默认暗部强度解封：
   - 开启 nr_hdr_proxy.hlsl 中被封印的 TransferMode 1u，恢复高光区与亮肤色的
     DisplayCurve 逆导数补偿，解决“开了以后变化不大/高光提亮被吃掉一半”的问题。
   - 将 IntelShadowHold（暗部效果强度）默认值及全部预设从 0.25–0.35 提高到 0.80，
     避免夜景和暗场中模型光影效果被过度衰减。
2. 方案 B — 真 71-block Full 大模型完整移植到 Intel Arc A770 (8x8x16 + SLM)：
   - payload\nr-intel\full\ 现已内置真正的 71 块 Full 模型（225 passes，39 个 SPV
     全部基于 A770 8x8x16 移植、SLM <= 32 KiB、并通过 spirv-val 与本地 A770 7 帧实测）。
   - Home 菜单「核心与模型 -> 网络模型」支持一键热切换「完整 Full (71块)」与
     「精简 Small (31块)」，并在预设页新增「完整光影默认 (Full 71块·480p)」。
3. 本地 A770 实测耗时参考（7 帧全链路，开启逐 pass 计时）：
   - 360p (640x360)：Full = 47.89 ms | Small = 27.19 ms
   - 480p (854x480)：Full = 64.12 ms | Small = 37.26 ms
   - 540p (960x540)：Full = 74.61 ms | Small = 43.56 ms
   - 默认仍为 Small + 540p（开箱高帧）；想要强光影质感可在菜单切「完整 Full (71块)」。

[v0.6.1 Studio Multipass]
1. 修复 HDR / Divisor 模式下「白点提亮 (WhitePoint)」失效与方向问题：
   - 修正 nr_hdr_proxy.hlsl 中 WhitePoint 增益在 HDR 路径被覆盖且方向相反的 Bug，
     现按有效代理白点 (divisor * WhitePoint) 正确喂入神经网络并在合成端还原，
     彻底解决高对比夜景中发色偏青、人物暗部人脸发黑问题。
2. 新增两套针对 A770 调优的「塔烛风」一键预设：
   - 「塔烛极速 (单层高帧·480p)」（A770 主力推荐）：
     单层 480p + 强度 1.60 + 结构 1.45 + 肤质 0.03 + 色调强度 0.60 + 白点 1.99x
     + 压暗/最大压暗 0.60 + CAS 微锐化 0.35，兼顾通透光影与高帧率。
   - 「塔烛双层 (真2层·360p)」：
     自动切换 360p 串联 2 层推理（第1层 1.25/肤质0.80 -> 第2层 1.50/肤质0.03）
     + 白点 1.99x + 色调 0.55 + CAS 0.40，比 540p 单层更快。
3. 新增「异步流水线提帧 (少等GPU)」可选开关（核心与模型页）：
   - 默认关闭（同步零拖影）；开启后可与游戏渲染并行复用 NR 缓冲，提升流畅度。

[v0.6 Studio Multipass]
- 实现 A770 后端真双层叠加 NR（IntelPasses = 1/2，6 槽位 FIFO 异步回收）与
  「第 2 层独立参数」可折叠面板（可独立覆写第 2 层风格、强度、结构、色调、遮罩与肤质）。
- 新增「白点提亮 (WhitePoint)」代理曝光调节（0.25x–4.00x）。
- A770NR1 分享码兼容 ps（层数）、ig（白点）、p2*（第 2 层）字段并保持向后兼容。

[v0.5.1 Studio + Opt3]
- 修复 Studio 中文面板 27 个缺失字符显示「?」的问题：
  在内置 NotoSansSC-Menu.ttf 之后自动按需合并 Windows 微软雅黑 (msyh.ttc) 字库
  （源码全量 772 个文件 0 缺字）。
- 新增「日系暖阳 (溪希风)」一键预设（7650K 暖阳、肤质 0.28、森林暗影加深 + CAS 0.35）。

[v0.5 Studio + Opt3]
- Opt3 算子与 SIMD 占有率重构（history-f01 / f19-small-f2 / f20-plain 核心算子提速
  10.6%–36.4%，Golden PSNR 86–87.5 dB，无竖纹）。
- 新增后置自适配亮度微锐化「细节微锐化 (CAS)」(IntelSharpness 0.00–1.00)。
- 安装器增加驱动版本预检与记录。

[v0.4.1 Studio]
- 修复夜间/暗场未归一化线形黑电平增益导致画面泛白起雾的问题（按帧 Norm 尺度归一化
  + 纯乘法黑位曲线 + 对数空间独立色度缩放）。

[v0.4 Studio]
- 全新 4 标签页黑灰/珊瑚橙 Studio UI（核心与模型 / 画面增强 (Look) / 专业调色 /
  预设与分享码），新增提亮/压暗分离控制、前后置双阶段 11 项调色、真实开尔文色温
  (3000K–10000K) 与 A770NR1:... CRC16 参数分享码一键导入导出。
- 继承 OptiScaler\ 子目录 19 项支持库隔离机制与未知游戏默认安全关闭 FrameGen。

二、快速使用与升级说明
1. 解压本压缩包到纯英文路径（目录中含中文或全角符号可能导致 nrvk_bridge 加载失败）。
2. 双击运行「A770-Small-Manager.cmd」：
   - 从旧版升级：建议先选 [2] 卸载还原，再选 [1] 安装最新 v0.6.1；
     （若仅手工覆盖升级，务必同时覆盖入口 DLL 与 payload\nr_hdr_proxy.hlsl 两个文件！）
   - 安装时请选择游戏实际渲染主 EXE（不要选启动器），仅用于离线单机 DX12 游戏。
3. 进入游戏按 Home 键打开 OptiScaler ->「DLSS 神经渲染」->「预设与分享码」即可一键切换预设。

三、内置最新塔烛风分享码（可直接复制并在面板“从剪贴板粘贴并导入”）
- 塔烛极速 (单层高帧·480p，建议搭配菜单选 480p)：
A770NR1:st=0,in=1.60,sr=1.45,tn=1.00,am=1,sk=0.03,se=1,ds=1.00,ex=0,ef=2.00,sh=0.25,dl=1.45,cl=0.60,hg=0.65,lb=1.15,ld=0.60,mb=1.38,md=0.60,ge=1,gs=0,ev=0.00,sw=0.00,mt=0.00,hl=0.00,bk=0.00,wh=0.00,ct=0.00,sa=1.00,vb=0.00,tk=6500,tt=0.00,sp=0.35,ps=1,ig=1.99#B9E6

- 塔烛双层 (真2层·360p，建议搭配菜单选 360p)：
A770NR1:st=0,in=1.25,sr=1.35,tn=1.00,am=1,sk=0.80,se=1,ds=1.00,ex=0,ef=2.00,sh=0.25,dl=1.35,cl=0.55,hg=0.65,lb=1.12,ld=0.58,mb=1.38,md=0.58,ge=1,gs=0,ev=0.00,sw=0.00,mt=0.00,hl=0.00,bk=0.00,wh=0.00,ct=0.00,sa=1.00,vb=0.00,tk=6500,tt=0.00,sp=0.40,ps=2,ig=1.99,p2o=1,p2st=0,p2in=1.50,p2sr=1.00,p2tn=1.00,p2am=1,p2se=1,p2sk=0.03#7E01
