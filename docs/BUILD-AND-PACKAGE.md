# 构建与打包步骤

> 该项目由安曦和布丁制作完成。

本项目提供已编译的二进制与模型权重，绝大多数二次开发无需从零编译。以下按目标列出可复现的构建与打包流程。

## 0. 前置检查

```bash
python tools/verify_project.py --full
python tools/build_shaders.py --check-only
```

确认 Vulkan SDK 工具与 Python 环境就绪。若需 MSVC 构建，先安装 VS2022 Build Tools 与 Windows SDK（见 [`DEPENDENCIES.md`](DEPENDENCIES.md)），必要时设置 `A770_VCVARS`、`A770_SDK_ROOT`、`A770_UPSTREAM_SRC`。

## 1. 着色器编译与校验

```bash
# 编译到 build/spv/ 并执行 spirv-val
python tools/build_shaders.py

# 仅校验（输出到临时目录，不落盘）
python tools/build_shaders.py --check-only

# Small 契约检查（SLM、bank conflict、f20 常量）
cd src/backend/small-a770 && python check_shader_contract.py
```

当前 `src/` 下共 48 个 `.comp` 着色器，全部通过 `glslangValidator -V --target-env vulkan1.3` 与 `spirv-val --target-env vulkan1.3`。`build/spv/` 为验证产物，不替换 `payload/nr-intel/{small,full}/assets/spv/` 中已验证的 `.spv`。

## 2. 编译推理后端 `nrvk_bridge.dll`

```bat
set A770_UPSTREAM_SRC=D:\SOURCE
set A770_MODEL=small
tools\build_dll.cmd
```

- 需要 `A770_UPSTREAM_SRC` 下具有 `bridge/include`、`vulkan`、`model/generated` 的上游源码树。
- 输出默认写入 `payload\nr-intel\%A770_MODEL%\nrvk_bridge.dll`；可用 `A770_OUT` 覆盖。
- 导出符号包含 `NRVK_AttachToBridge`、`NRVK_Shutdown`、`NRVK_InteropSelfTestD3D12`、`NRVK_Diag*` 等。

## 3. 编译捕获端与原生启动器

```bat
tools\build_capture.cmd       :: -> OptiScaler-NR-Capture.exe
tools\build_launcher.cmd      :: -> OptiScaler-NR-A770-启动器.exe
```

捕获端以 C++20 + WinRT/WGC 编译，链接 `d3d12.lib d3d11.lib dxgi.lib d3dcompiler.lib runtimeobject.lib` 等；启动器以 C++17 + `/MT` 静态 CRT 编译并嵌入 `.rc` / `.manifest` 资源。

## 4. 编译宿主 `OptiScaler.dll`

宿主基于上游 OptiScaler 工程（Visual Studio `Release|x64`），将 `src/host/modified-files/` 中的 47 个文件覆盖到上游对应路径，或应用 `src/host/diffs/` 中的 Unified Diff（总补丁见 `src/host/diffs/upstream-tracked-all.diff`），编译产物复制为 `payload/OptiScaler.dll`。已完成编译的成品随包提供。

## 5. 生成清单与打包

```bash
# 重新生成 PACKAGE-MANIFEST.json（449 个 payload 文件，相对 payload/）与 RELEASE-MANIFEST.json
python tools/build_release.py

# 生成 7z 发行包（需 7z 在 PATH 中）
python tools/build_release.py --archive dist/OptiScaler-NR-A770-v0.9.10.7z

# 校验归档完整性
7z t dist/OptiScaler-NR-A770-v0.9.10.7z
```

`PACKAGE-MANIFEST.json` 是安装器与管理器共同依赖的部署契约：仅包含 `payload/` 下的文件，路径相对 `payload/` 且使用 `/` 分隔符，每项含 `size` 与 `sha256`。`RELEASE-MANIFEST.json` 覆盖项目根全部文件（不含两份清单自身），用于分发完整性校验。

## 6. 交付前验收清单

1. `python tools/verify_project.py --full` 全项通过（清单哈希、JSON/Python 语法、48 着色器、文档无图片、署名存在）。
2. `7z t` 归档校验通过（若已打包）。
3. 在 Intel Arc A770 实机运行 `Test-A770-Offline.cmd`，确认 `MULTIRES_COMPONENT_SEVEN_FRAME_PASS`。
4. 在纯英文路径的测试游戏目录执行安装 / 卸载，确认原文件逐字节还原、无残留。
5. 确认 `README.md`、`CREDITS.md` 与核心文档显著位置包含「该项目由安曦和布丁制作完成」，且项目与文档均不含任何图片。

研发期脚本（`src/backend/*/rebuild_small.py`、`rebuild_full.py`、`build_dist_small.py` 等）依赖外部 `BUNDLE.json`、`content/` 与上游 `runtime/` 目录，用于复现原始研发流程；日常构建请使用 `tools/` 下的可移植脚本。
