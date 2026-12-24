# 常见问题与排错

> 该项目由安曦和布丁制作完成。

## 使用类 FAQ

**Q1：进游戏设置里找不到 DLSS 选项？**
在启动器「部署」页勾选「强力 N 卡伪装 (无 DLSS 选项时勾选)」后重新安装；并确认入口代理指向正确的游戏目录。

**Q2：按 `Home` 没反应，面板弹不出来？**
确认选中的是真正的游戏主渲染 EXE（UE 游戏通常位于 `Binaries\Win64\`）；可在「部署」页把菜单热键改为 `Insert`，或检查是否与其他帧率叠加层冲突。

**Q3：NR 未激活或游戏目录含中文？**
Intel NR 后端读取 `nr-intel\small\manifest` 依赖纯英文路径，请将游戏移动到纯英文目录。

**Q4：捕获模式感觉画面变化不大 / 热键无响应？**
v0.9.10 已修复 WGC 捕获 AI 残差权重（`extrapolation=1.0`）并改用全局 `GetAsyncKeyState` 上升沿轮询，`F7`–`F11` 在播放器/浏览器焦点下也生效。请确认 `OptiScaler-NR-Capture.exe` 为最新版本。

**Q5：如何还原游戏原版？**
在启动器「管理」页卸载选中游戏，或运行 `Install-A770-Small.ps1 -GameDir <游戏目录> -Uninstall`；脚本按 `intel-nr-install.json` 与备份目录逐字节还原。

**Q6：出现第三方悬浮窗/Mod 管理器与 XeFG 共存崩溃？**
v0.9.6 起 `IsSecondaryOverlayWindow()` 放行次级悬浮窗，v0.9.10 起 `IsForeignOverlayWindow()` / `IsForeignOverlayCaller()` 放行 Cabbird 1.2.1；若仍异常，请核对驱动版本与 `libxess_fg.dll` 是否为 `1.3.4.95`。

## 开发与校验类问题

**Q7：`Install-A770-Small.ps1` 报“安装包文件损坏或哈希不一致”？**
确认 `PACKAGE-MANIFEST.json` 与 `payload/` 配套。本项目的清单已修正为**相对 `payload/` 的路径且统一 `/` 分隔符**；若修改过 `payload/` 内文件，需运行 `python tools/build_release.py` 重新生成清单。

**Q8：`python tools/build_shaders.py` 报找不到 `glslangValidator.exe`？**
安装 Vulkan SDK，或设置 `A770_SDK_ROOT` / `VULKAN_SDK` 指向包含 `Bin\glslangValidator.exe` 与 `Bin\spirv-val.exe` 的目录。

**Q9：`tools/build_dll.cmd` 提示找不到 `A770_UPSTREAM_SRC`？**
该脚本需要外部上游 `SOURCE` 检出目录（包含 `bridge/include`、`vulkan`、`model/generated`）。使用随包已编译的 `payload/nr-intel/{small,full}/nrvk_bridge.dll` 无需执行此步。

**Q10：`verify_project.py` 报文档含图片或失效链接？**
本项目文档已全部纯文本化，不含任何图片与 `file:///` 链接。新增文档时请保持一致，可使用 `tools/sanitize_docs.py` 辅助清理。

## 历史问题根因索引

v0.4–v0.9.10 全部关键问题现象、根因定位与修复方案对照表见 [`WHITEPAPER.md`](WHITEPAPER.md) 第 4 节；按版本的功能变更见 [`CHANGELOG.md`](CHANGELOG.md) 与 [`RELEASE-NOTES.md`](RELEASE-NOTES.md)。
