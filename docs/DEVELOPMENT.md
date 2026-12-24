# 运行与开发流程

> 该项目由安曦和布丁制作完成。

## 1. 运行流程

### 游戏内注入模式

1. 退出目标单机离线游戏；完整解压项目到纯英文路径。
2. 运行 `OptiScaler-NR-A770-启动器.exe`（或 `A770-Small-Manager.cmd`）：
   - 「部署」：选择游戏主渲染 EXE，选入口代理（默认 `auto`）、NR 输入高度（默认 `540`）、挂载模式（`Enhanced`/`Builtin`），点击「一键安装 / 升级」。
   - 「管理」：集中管理已安装游戏、切换热键、卸载还原。
   - 「自检」：Small / Full 7 帧离线自检与 `PACKAGE-MANIFEST.json` SHA-256 校验。
   - 「捕获」：启动免注入捕获与视频增强。
   - 「日志」：导出诊断日志。
3. 进入游戏，在画面设置中开启 DLSS/超分；按 `Home`（或 `Insert`）呼出游戏内面板。
4. 面板提供 4 个标签页：「模型与加速」「皮肤与画面」「前后置双调色」「预设与分享码」。调好后点击面板底部 `Save Settings` 保存。
5. 卸载：在「管理」页选择对应游戏点击卸载，或运行 `Install-A770-Small.ps1 -Uninstall`；脚本按 `intel-nr-install.json` 逐字节还原备份。

支持 7 种入口代理：`dxgi.dll`（默认）、`winmm.dll`、`d3d12.dll`、`dbghelp.dll`、`version.dll`、`wininet.dll`、`winhttp.dll`。

### 免注入捕获与视频模式

1. 运行 `OptiScaler-NR-捕获与视频模式.cmd` 或在启动器「捕获」页打开。
2. 选择预设（3D 动漫/手办质感、2D 日式动漫、真实电影、游戏捕获），刷新并选中播放器/浏览器/游戏窗口。
3. 点击「启动捕获 / 视频增强」；运行期可通过 `capture_live.ini` 250ms 热更新调参。
4. 全局热键（焦点在播放器/浏览器内也生效）：`F7` 切换 4 套预设、`F8` 开关 NR、`F9` 分屏对比、`F10` 置顶覆盖、`F11` 无边框全屏、`ESC` 退出。

详细参数说明见 [`USER-GUIDE.md`](USER-GUIDE.md)。

## 2. 二次开发流程

### 典型改动路径

| 目标 | 修改位置 | 验证方式 |
|---|---|---|
| 调整游戏内色彩/合成/皮肤保护 | `nr_input_adapter.hlsl`（同步 `payload/nr_hdr_proxy.hlsl`） | 游戏实测；`payload/Licenses/PATCH.json` 记录补丁点 |
| 调整 A770 Vulkan 算子 | `src/backend/{small,full}-a770/a770_shaders/` 与 `shader-spec.json` | `python tools/build_shaders.py --check-only` + `check_shader_contract.py` |
| 修改宿主管线/Hook/面板 | `src/host/modified-files/`（相对改动见 `src/host/diffs/`） | 结合上游 OptiScaler 工程编译 `OptiScaler.dll` |
| 修改捕获端 | `src/capture/nr_capture_app.cpp`、`capture_live.ini` | `tools/build_capture.cmd` |
| 修改原生启动器 | `src/launcher/ops_launcher.cpp`、`.rc`、`.manifest` | `tools/build_launcher.cmd` |
| 修改桌面管理器/安装器 | 根目录 `A770-Small-Manager.ps1`、`Install-A770-Small.ps1` | PowerShell AST 解析 0 错误 + 管理器「自检」页 |
| 修改配置默认值 | `payload/OptiScaler.ini` | 安装后核对游戏目录 ini |

### 日常校验命令

```bash
# 项目完整性 + 着色器 + 文档无图片 + 署名
python tools/verify_project.py --full

# 仅着色器编译与 spirv-val 校验
python tools/build_shaders.py --check-only

# Small 着色器契约（SLM <= 32 KiB、bank conflict、f20 常量）
cd src/backend/small-a770 && python check_shader_contract.py

# 构建环境解析预览
cd src/backend/small-a770 && python rebuild_small.py --dry-run
```

### 修改载荷后的必做步骤

任何对 `payload/` 内文件的增删改，都必须重新生成清单，否则安装器与管理器校验会报哈希不一致：

```bash
python tools/build_release.py
python tools/verify_project.py --full
```

### 版本与署名约定

- 版本号在各脚本、清单与文档保持 `v0.9.10` / `optiscaler-nr-a770-v0.9.10` 一致。
- README、CREDITS 及核心文档显著位置保留「该项目由安曦和布丁制作完成」署名。
- 文档与说明一律纯文本，不使用任何图片。

研发背景、历史问题根因与架构详见 [`WHITEPAPER.md`](WHITEPAPER.md) 与 `docs/history/`。
