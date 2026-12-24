# OptiScaler-NR Intel Arc A770 (v0.9.10)

> ## 该项目由安曦和布丁制作完成
>
> - 制作：@布丁/安曦
> - 全程指导：@安曦
> - 资料提供：@灰葉白鸠、@安曦、@CC
>
> **开源协议：GPL-3.0**（见根目录 [`LICENSE`](LICENSE) 与 [`NOTICE`](NOTICE)）

面向 **Intel Arc A770 (`PCI\VEN_8086&DEV_56A0`)** 深度定制的 OptiScaler-NR 自包含部署与研发项目。项目内置 **71 块 `Full` + Opt3 优化版 31 块 `Small` 双神经网络模型**、A770 原生 `8x8x16-sg32` Cooperative Matrix Vulkan 推理后端、游戏内深海青蓝调参面板、WPF 桌面管理器，以及基于 Windows Graphics Capture (WGC) 的免注入捕获与视频增强端。

本项目已对原始发行包与研发资料包进行统一审查、目录规范化、去重与构建修复：完整保留模型权重、SPIR-V 着色器与已编译二进制资源，移除图片类教程素材与失效绝对路径，并提供可复现的校验、构建与打包脚本。

---

## 1. 项目简介

| 项目         | 说明                                                                 |
| ---------- | ------------------------------------------------------------------ |
| 目标硬件       | Intel Arc A770 (`VEN_8086&DEV_56A0`)，Windows 10/11 x64             |
| 验证驱动 / 运行时 | Intel Graphics Driver `32.0.101.9175` / Vulkan `1.4.359`           |
| 计算能力       | `VK_KHR_cooperative_matrix` (`8x8x16-sg32` FP16/FP32)，SLM ≤ 32 KiB |
| 核心补帧库      | `libxess_fg.dll` `1.3.4.95`                                        |
| 支持场景       | 单机离线 DX11 / DX12 游戏注入；WGC 免注入窗口/视频捕获增强                             |
| 网络模型       | `Small` 31-block（Opt3）、`Full` 71-block（225 passes / 39 SPV）        |
| 许可与署名      | 本项目采用 **GPL-3.0**（`LICENSE`）；该项目由安曦和布丁制作完成；上游与第三方许可见 `docs/UPSTREAM-LICENSES.md`、`payload/Licenses/` |

### 两条运行路径

1. **游戏内注入管线**：游戏渲染线程（DX11 via FFX_on12 / DX12）→ OptiScaler Hook 层 → 宿主桥接与输入/合成着色器 → `nrvk_bridge.dll` Vulkan Cooperative Matrix 推理 → 合成与画质后处理（皮肤/环境分离、前后置双调色、隔帧 NR 提帧、手办质感套件）。
2. **免注入外部捕获管线**：`OptiScaler-NR-Capture.exe` → WGC 采集 → D3D11On12（BGRA→RGBA）→ D3D12 内部 blitTex UAV + CopyResource → `nrvk_bridge.dll` 真 AI 推理 → `capture_live.ini` 250ms 热更新与 4 套预设。

详细架构、全版本问题根因与性能数据见 [`docs/WHITEPAPER.md`](docs/WHITEPAPER.md) 与 [`docs/BENCHMARKS.md`](docs/BENCHMARKS.md)。

---

## 2. 目录结构说明

```text
OptiScaler-NR-A770-v0.9.10/
├── README.md                       # 本文件：项目简介、目录、依赖、运行/开发/构建总览
├── LICENSE                         # GPL-3.0 全文
├── NOTICE                          # 署名、上游致谢与第三方声明
├── CREDITS.md                      # 署名与第三方致谢
├── PACKAGE-MANIFEST.json           # 部署载荷清单（449 项，路径相对 payload/，SHA-256）
├── RELEASE-MANIFEST.json           # 全项目完整性清单（相对项目根，SHA-256）
├── A770-Small-Manager.cmd/.ps1     # 图形化桌面管理器入口与实现
├── Install-A770-Small.cmd/.ps1     # 游戏目录安装 / 卸载 / 日志导出
├── Uninstall-A770-Small.cmd        # 卸载快捷入口
├── Test-A770-Offline.cmd           # 7 帧离线自检入口
├── OptiScaler-NR-A770-启动器.exe   # 已编译原生 Win32 启动器
├── OptiScaler-NR-Capture.exe       # 已编译免注入 WGC 捕获端
├── OptiScaler-NR-捕获与视频模式.cmd
├── nr_input_adapter.hlsl           # 输入/合成着色器（与 payload/nr_hdr_proxy.hlsl 一致）
├── payload/                        # 已编译二进制与模型权重（完整保留，449 个文件）
│   ├── OptiScaler.dll / OptiScaler.ini
│   ├── nr_hdr_proxy.hlsl / nrvk_bridge.dll / d3dcompiler_47.dll
│   ├── D3D12_Optiscaler/           # D3D12Core.dll
│   ├── OptiScaler/                 # 19 个隔离的超分/补帧支持 DLL
│   ├── nr-intel/small/             # Small 权重 (*.bin)、SPV、manifest、nrvk_bridge.dll
│   ├── nr-intel/full/              # Full 权重 (*.bin)、SPV、manifest、nrvk_bridge.dll
│   ├── plugins/                    # AmdSpoofing.asi
│   └── Licenses/                   # 第三方开源与商业组件许可
├── preflight/                      # NrOfflineCheck.exe 与 7 帧自检输入素材
├── src/                            # 全部研发源码与补丁（215 个文件）
│   ├── probe/                      # 硬件探测原型、CMakeLists、基准着色器
│   ├── backend/                    # Small/Full A770 着色器、modified-cpp、diffs 与构建脚本
│   ├── host/                       # OptiScaler 宿主 47 个修改文件与 Unified Diff
│   ├── capture/                    # 免注入捕获端源码与 capture_live.ini
│   ├── launcher/                   # 原生启动器源码、资源与 manifest
│   └── manager/                    # 部署配置说明（脚本规范位于项目根目录）
├── tools/                          # 校验、着色器编译、构建与打包脚本
│   ├── build_shaders.py            # 编译并校验全部 GLSL 计算着色器
│   ├── build_release.py            # 重新生成两份 SHA-256 清单、可选打包 7z
│   ├── verify_project.py           # 全项目一致性与构建就绪校验
│   ├── build_dll.cmd / build_capture.cmd / build_launcher.cmd
│   └── sanitize_docs.py            # 文档纯文本化清理辅助脚本
└── docs/                           # 全部文字文档（不含任何图片）
    ├── DIRECTORY-STRUCTURE.md      # 目录结构逐项说明
    ├── DEPENDENCIES.md             # 依赖清单与安装方式
    ├── USER-GUIDE.md               # 运行与使用流程
    ├── DEVELOPMENT.md              # 二次开发与调试流程
    ├── BUILD-AND-PACKAGE.md        # 构建与打包步骤
    ├── WHITEPAPER.md               # 技术白皮书与根因表
    ├── RELEASE-NOTES.md            # v0.9.10 与各版本要点
    ├── CHANGELOG.md                # 全版本更新日志
    ├── TROUBLESHOOTING.md          # 常见问题与排错
    ├── BENCHMARKS.md               # 性能基准数据
    ├── benchmarks/                 # 原始测速 JSON/TXT 记录
    └── history/                    # 研发里程碑、会话实录与上游基线说明
```

完整逐目录说明见 [`docs/DIRECTORY-STRUCTURE.md`](docs/DIRECTORY-STRUCTURE.md)。

---

## 3. 依赖清单与安装方式

### 运行时依赖（终端用户）

- Windows 10/11 x64、Intel Arc A770 驱动 `32.0.101.9175`（或兼容版本，含 `vulkan-1.dll`）。
- 全部运行库已随 `payload/` 提供，无需单独安装 VC++ 运行库或 Vulkan SDK。
- 游戏目录必须为**纯英文路径**（`nrvk_bridge.dll` 读取 `nr-intel\small\manifest` 依赖纯英文路径）。

### 开发与构建依赖

| 依赖                                          | 用途                                             | 获取方式                                             |
| ------------------------------------------- | ---------------------------------------------- | ------------------------------------------------ |
| Python 3.10+                                | 校验、清单生成、打包脚本                                   | 系统安装或内置 Python                                   |
| Vulkan SDK 1.4.363+                         | `glslangValidator.exe` / `spirv-val.exe` / 头文件 | LunarG Vulkan SDK；也可用 `A770_SDK_ROOT` 指定         |
| Visual Studio 2022 Build Tools (C++ / MSVC) | 编译 `nrvk_bridge.dll`、捕获端、启动器                   | VS Installer；也可用 `A770_VCVARS` 指定 `vcvars64.bat` |
| Windows 10/11 SDK (含 WinRT)                 | 捕获端 WGC / D3D12 编译                             | VS Installer                                     |
| 7-Zip (`7z`)                                | 生成 `.7z` 发行包（可选）                               | 7-zip.org                                        |
| `numpy` / `Pillow`（可选）                      | 历史离线输出比对脚本 `check_output.py`                   | `pip install numpy pillow`                       |

当使用上游源码完整重编 DLL 时，需要额外设置 `A770_UPSTREAM_SRC` 指向包含 `bridge/include`、`vulkan`、`model/generated` 的上游 `SOURCE` 检出目录。

详见 [`docs/DEPENDENCIES.md`](docs/DEPENDENCIES.md)。

---

## 4. 运行与开发流程

### 快速运行（终端用户）

1. 将本目录完整解压到纯英文路径（例如 `D:\OptiScaler-NR-A770\`）。
2. 双击 `OptiScaler-NR-A770-启动器.exe`（或 `A770-Small-Manager.cmd`），进入「部署」页选择游戏主渲染 EXE。
3. 点击「一键安装 / 升级」，进入游戏后在设置中开启 DLSS/超分，按 `Home`（或 `Insert`）呼出面板。
4. 免注入模式：运行 `OptiScaler-NR-捕获与视频模式.cmd`（或启动器「捕获」页）选中播放器/游戏窗口，支持 `F7`–`F11` 全局热键。

命令行安装/卸载示例：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Install-A770-Small.ps1 -GameDir "D:\Games\MyGame\Game.exe" -ProxyDll winmm.dll -InputHeight 540
powershell -NoProfile -ExecutionPolicy Bypass -File .\Install-A770-Small.ps1 -GameDir "D:\Games\MyGame" -Uninstall
```

**适用范围**：仅限单机离线 DX11/DX12 游戏；不提供也不支持任何反作弊或文件完整性校验绕过。

### 开发流程

```bash
# 1) 校验项目完整性与构建就绪
python tools/verify_project.py --full

# 2) 编译并校验全部 A770 GLSL 计算着色器
python tools/build_shaders.py --check-only

# 3) 修改源码后重新生成清单（必要时打包）
python tools/build_release.py
python tools/build_release.py --archive dist/OptiScaler-NR-A770-v0.9.10.7z
```

说明：`src/backend/*/rebuild_small.py`、`rebuild_full.py`、`build_dist_small.py` 等为研发期脚本，依赖外部 `BUNDLE.json`、`content/` 与上游 `runtime/` 目录；日常着色器与包校验请使用 `tools/build_shaders.py`、`tools/verify_project.py` 与 `tools/build_release.py`。

详见 [`docs/USER-GUIDE.md`](docs/USER-GUIDE.md) 与 [`docs/DEVELOPMENT.md`](docs/DEVELOPMENT.md)。

---

## 5. 构建与打包步骤

| 目标        | 命令 / 脚本                                               | 产物                                                    |
| --------- | ----------------------------------------------------- | ----------------------------------------------------- |
| 着色器编译校验   | `python tools/build_shaders.py`                       | `build/spv/`（仅编译产物，不替换已验证 `payload/`）                 |
| 推理后端 DLL  | `tools/build_dll.cmd`（设置 `A770_UPSTREAM_SRC`）         | `payload/nr-intel/{small,full}/nrvk_bridge.dll`       |
| 捕获端 EXE   | `tools/build_capture.cmd`                             | `OptiScaler-NR-Capture.exe`                           |
| 启动器 EXE   | `tools/build_launcher.cmd`                            | `OptiScaler-NR-A770-启动器.exe`                          |
| 清单与 7z 打包 | `python tools/build_release.py --archive dist/xxx.7z` | `PACKAGE-MANIFEST.json`、`RELEASE-MANIFEST.json`、`.7z` |

宿主 `OptiScaler.dll` 由上游 OptiScaler 工程结合 `src/host/modified-files/` 与 `src/host/diffs/` 编译生成；二进制成品已随 `payload/OptiScaler.dll` 提供。

完整步骤、环境变量与校验方法见 [`docs/BUILD-AND-PACKAGE.md`](docs/BUILD-AND-PACKAGE.md)。

---

## 6. 文档索引

- [目录结构说明](docs/DIRECTORY-STRUCTURE.md)
- [依赖清单与安装方式](docs/DEPENDENCIES.md)
- [运行与使用流程](docs/USER-GUIDE.md)
- [开发流程与二次开发指南](docs/DEVELOPMENT.md)
- [构建与打包步骤](docs/BUILD-AND-PACKAGE.md)
- [研发总览与技术白皮书](docs/WHITEPAPER.md)
- [v0.9.10 发行说明](docs/RELEASE-NOTES.md) · [全版本更新日志](docs/CHANGELOG.md)
- [常见问题排错](docs/TROUBLESHOOTING.md) · [性能基准](docs/BENCHMARKS.md)
- [署名与致谢](CREDITS.md) · [上游仓库与协议对照表](docs/UPSTREAM-LICENSES.md)
- [GPL-3.0 许可证](LICENSE) · [署名与第三方声明](NOTICE)

---

## 7. 真机验证与署名

- **真机 A770 自检**：在 Intel Arc A770（`VEN_8086&DEV_56A0`，实测驱动 `32.0.101.9263`，Vulkan `1.4.363`）上运行 `Test-A770-Offline.cmd`，Small 与 Full 双模型均返回 `MULTIRES_COMPONENT_SEVEN_FRAME_PASS`（7/7 帧、`finite_all=true`、`bypass=0`、`gpu_timeout=0`）。
- **全量校验**：48 个 GLSL 着色器编译与 `spirv-val` 通过；Python / PowerShell / JSON 语法 0 错误；两份 SHA-256 清单全量一致；文档无任何图片。

**该项目由安曦和布丁制作完成**
- 制作：@布丁/安曦
- 全程指导：@安曦
- 资料提供：@灰葉白鸠、@安曦、@CC

上述署名同时展示于启动器界面（顶部栏与底部状态栏）、原生启动器弹窗与版本资源、安装器横幅及本 README。

## 8. 开源协议与上游致谢

本项目采用 **GPL-3.0**（根目录 `LICENSE`、`NOTICE`）。项目基于 OptiScaler 等上游开源成果构建，谨向所有上游作者与贡献者致谢，完整对照表见 [`docs/UPSTREAM-LICENSES.md`](docs/UPSTREAM-LICENSES.md) 与 [`CREDITS.md`](CREDITS.md)。

第三方专有组件（Intel XeSS/XeFG、NVIDIA DLSS/NGX、AMD FidelityFX、Microsoft DirectX）及开源组件（ONNX Runtime、RenoDX、Mochizuki、PPHumanSeg、YOLO11、YuNet、Lmxxf、Noto Sans SC 等）遵循各自原有许可，文本集中于 `payload/Licenses/`；本项目采用 GPL-3.0 不改变这些组件的授权状态。上游未提供独立再分发许可的二进制（`AmdSpoofing.asi`、XMX 合并超分）已在 `NOTICE` 与 `docs/UPSTREAM-LICENSES.md` 中明确标注。
