# 依赖清单与安装方式

> 该项目由安曦和布丁制作完成。

## 1. 运行时依赖（终端用户）

| 类别 | 要求 | 说明 |
|---|---|---|
| 操作系统 | Windows 10/11 x64 | 需要 64 位 PowerShell 5.1+ |
| 显卡 | Intel Arc A770 (`VEN_8086&DEV_56A0`) | 其他显卡不在支持范围 |
| 驱动 | Intel Graphics Driver `32.0.101.9175`（验证基线） | 需包含 `C:\Windows\System32\vulkan-1.dll` 与 `VK_KHR_cooperative_matrix` 支持 |
| Vulkan | 1.4.359（验证基线） | 由显卡驱动提供，无需另装 SDK |
| 游戏路径 | 纯英文目录 | `nrvk_bridge.dll` 读取 manifest 依赖纯英文路径 |
| 支持库 | 随 `payload/` 提供 | 无需单独安装 VC++ 运行库、Vulkan SDK 或 DirectX End-User Runtime |

`payload/OptiScaler/` 中的隔离支持库（随包提供，无需安装）：`libxess.dll`、`libxess_dx11.dll`、`libxess_fg.dll` (1.3.4.95)、`libxell.dll`、`igxess.dll`、`XeFX.dll`、`XeFX_Loader.dll`、`amd_fidelityfx_*.dll`、`nvngx_dlss.dll`、`fakenvapi.dll`、`dxcompiler.dll`、`dxil.dll`、`dlssg_to_fsr3_amd_is_better.dll`、`fsr-original.dll`、`D3D12_OptiScaler/D3D12Core.dll`。

第三方许可文本位于 `payload/Licenses/`，详见 [`CREDITS.md`](../CREDITS.md)。

## 2. 构建依赖（开发者）

| 依赖 | 最低版本 | 用途 | 安装方式 |
|---|---|---|---|
| Python | 3.10+ | 校验、清单生成、打包 | 系统安装；项目脚本仅使用标准库 |
| Vulkan SDK | 1.4.363+ | `glslangValidator.exe`、`spirv-val.exe`、Vulkan 头文件 | LunarG 官网安装，或解压至 `D:\VulkanSDK\1.4.363.0` |
| Visual Studio 2022 Build Tools | C++ 工作负载 | `cl.exe`、`vcvars64.bat`、`rc.exe` | VS Installer 勾选「使用 C++ 的桌面开发」 |
| Windows 10/11 SDK | 10.0.26100.0+ | WinRT / WGC / D3D12 头文件与库 | VS Installer 勾选 |
| 7-Zip | 22+ | 生成与校验 `.7z` 发行包（可选） | 7-zip.org |
| numpy、Pillow | 可选 | `check_output.py` 历史离线输出统计 | `pip install numpy pillow` |
| 上游源码 | 按需 | 完整重编 `nrvk_bridge.dll` / `OptiScaler.dll` | 设置 `A770_UPSTREAM_SRC` 指向含 `bridge/include`、`vulkan`、`model/generated` 的检出目录 |

### 工具链自动发现与环境变量

`src/backend/small-a770/env_config.py` 与 `tools/build_shaders.py` 按以下顺序自动定位工具链，通常无需手工配置：

- Vulkan SDK：`A770_SDK_ROOT` → `VULKAN_SDK` → `D:\VulkanSDK\1.4.363.0` → `C:\VulkanSDK\1.4.363.0` → `<root>/tools/VulkanSDK/1.4.363.0`
- MSVC：`A770_VCVARS` → `VCVARS64` → VS2022 BuildTools / Community / Professional / Enterprise 的 `vcvars64.bat`

可按需设置：

```bash
export A770_SDK_ROOT="D:/VulkanSDK/1.4.363.0"
export A770_VCVARS="C:/Program Files/Microsoft Visual Studio/2022/BuildTools/VC/Auxiliary/Build/vcvars64.bat"
export A770_UPSTREAM_SRC="D:/SOURCE"
export A770_CONTENT_ROOT="D:/content"
```

## 3. 安装方式

### 终端用户（部署到游戏）

1. 完整解压本目录到纯英文路径。
2. 双击 `OptiScaler-NR-A770-启动器.exe` 或 `A770-Small-Manager.cmd`，在「部署」页选择游戏主渲染 EXE 并点击「一键安装 / 升级」。
3. 或使用 PowerShell 命令行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Install-A770-Small.ps1 `
  -GameDir "D:\Games\MyGame\Game.exe" -ProxyDll auto -InputHeight 540 -AttachMode Enhanced
```

安装器会先校验 `PACKAGE-MANIFEST.json` 全部 449 个载荷文件的 SHA-256，执行 7 帧离线自检（可用 `-SkipPreflight` 跳过），备份游戏目录原有文件，并生成 `intel-nr-install.json` 安装记录供卸载还原。

卸载：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Install-A770-Small.ps1 -GameDir "D:\Games\MyGame" -Uninstall
```

### 开发者（准备构建环境）

```bash
python tools/verify_project.py --full
python tools/build_shaders.py --check-only
```

如 `verify_project.py` 提示缺少 Vulkan SDK 工具，请安装 Vulkan SDK 或设置 `A770_SDK_ROOT`。MSVC 相关构建仅在需要重新编译二进制时必需；使用随包二进制进行二次开发（HLSL、配置、PowerShell 管理器、Python 工具）无需 MSVC。
