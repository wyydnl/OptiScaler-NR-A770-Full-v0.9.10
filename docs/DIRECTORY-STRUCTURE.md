# 目录结构说明

> 该项目由安曦和布丁制作完成。

本文件逐项说明规范化后的目录职责、保留的资源类型与文件约定。

## 顶层布局

| 路径                                | 类型  | 说明                                                                   |
| --------------------------------- | --- | -------------------------------------------------------------------- |
| `README.md`                       | 文档  | 项目总览、署名、依赖、运行/开发/构建入口                                                |
| `CREDITS.md`                      | 文档  | 署名与第三方致谢                                                             |
| `PACKAGE-MANIFEST.json`           | 清单  | 449 个部署载荷文件的 SHA-256；路径相对 `payload/`，统一 `/` 分隔符                      |
| `RELEASE-MANIFEST.json`           | 清单  | 全项目文件 SHA-256；路径相对项目根，用于发行完整性校验                                      |
| `A770-Small-Manager.cmd` / `.ps1` | 脚本  | WPF 图形化管理器（部署/管理/自检/捕获/日志），唯一规范版本                                    |
| `Install-A770-Small.cmd` / `.ps1` | 脚本  | 安装、卸载与诊断日志导出；按 `PACKAGE-MANIFEST.json` 校验并写入游戏目录                     |
| `Uninstall-A770-Small.cmd`        | 脚本  | 卸载快捷入口                                                               |
| `Test-A770-Offline.cmd`           | 脚本  | 7 帧 A770 离线自检入口                                                      |
| `OptiScaler-NR-A770-启动器.exe`      | 二进制 | 已编译原生 Win32 启动器，支持拖放与未解压防呆提示                                         |
| `OptiScaler-NR-Capture.exe`       | 二进制 | 已编译 WGC 免注入捕获与视频增强端                                                  |
| `OptiScaler-NR-捕获与视频模式.cmd`       | 脚本  | 捕获端快捷启动                                                              |
| `nr_input_adapter.hlsl`           | 着色器 | 输入/合成 HLSL，与 `payload/nr_hdr_proxy.hlsl` 内容一致                        |
| `payload/`                        | 资源  | 部署载荷（详见下文）                                                           |
| `preflight/`                      | 资源  | `NrOfflineCheck.exe` 及 3 个 `port_queue_backend_component_*.bin` 自检输入 |
| `src/`                            | 源码  | 全部研发源码、补丁与 Diff                                                      |
| `tools/`                          | 脚本  | 校验、着色器编译、构建与打包工具                                                     |
| `docs/`                           | 文档  | 全部纯文字文档与历史记录                                                         |

## `payload/`（449 个文件，全部保留）

| 路径                               | 内容                                                                                     |
| -------------------------------- | -------------------------------------------------------------------------------------- |
| `OptiScaler.dll`                 | 已编译宿主代理 DLL（安装时按 `-ProxyDll` 重命名）                                                      |
| `OptiScaler.ini`                 | A770 默认配置（Home 菜单、`Small 540p`、`FGOutput=xefg`、库隔离）                                    |
| `nr_hdr_proxy.hlsl`              | 已编译宿主现场加载的输入/合成着色器                                                                     |
| `nrvk_bridge.dll`                | 根级后端 DLL（兼容旧路径）                                                                        |
| `d3dcompiler_47.dll`             | HLSL 运行时编译器                                                                            |
| `D3D12_Optiscaler/D3D12Core.dll` | 游戏根级 D3D12Core 覆盖                                                                      |
| `OptiScaler/`                    | 19 个隔离的超分/帧生成支持 DLL 与 `fakenvapi.ini`（含 `OptiScaler/D3D12_OptiScaler/D3D12Core.dll`）   |
| `nr-intel/small/`                | Small 31-block：`assets/cold/*.bin` 权重、`assets/spv/*.spv`、`manifest/`、`nrvk_bridge.dll` |
| `nr-intel/full/`                 | Full 71-block：`assets/cold/*.bin` 权重、`assets/spv/*.spv`、`manifest/`、`nrvk_bridge.dll`  |
| `plugins/AmdSpoofing.asi`        | N 卡伪装插件，安装时按 `[Plugins] Path` 定向部署                                                     |
| `Licenses/`                      | 21 个第三方许可/来源说明与 `PATCH.json`                                                           |

> `nr-intel/full` 与 `nr-intel/small` 中有 60 余个 `.spv` 内容相同但文件名不同，分别被各自的 manifest 引用，属于**必要资源，不可去重删除**。`D3D12Core.dll` 在游戏根与 `OptiScaler/` 子目录各有一份，分别服务于 D3D12Core 覆盖与库隔离两条加载路径，同样保留。

## `src/`（215 个文件）

| 路径                     | 内容                                                                                                                                              |
| ---------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------- |
| `probe/`               | `CMakeLists.txt`、`REPORT.md`、`src/a770_probe.cpp`、`shaders/*.comp` 硬件探测与早期算子验证                                                                  |
| `backend/small-a770/`  | 38 个算子目录 `a770_shaders/`、`modified-cpp/`、`shader-spec.json`、`build-config.json`、`env_config.py`、`check_shader_contract.py`、`rebuild_small.py` 等 |
| `backend/full-a770/`   | 71-block 着色器、`modified-cpp/`、`shader-spec.json`、`rebuild_full.py`、`build-config.json`                                                           |
| `backend/diffs/`       | 相对上游 `SOURCE/FP16-Next/` 的 Unified Diff 与索引                                                                                                     |
| `host/modified-files/` | 47 个 OptiScaler 宿主修改文件（35 tracked + 12 Intel 叠加层）                                                                                               |
| `host/diffs/`          | `upstream-tracked-all.diff`、35 个单文件 diff 与 intel-overlay diff                                                                                   |
| `capture/`             | `nr_capture_app.cpp`、`capture_live.ini`                                                                                                         |
| `launcher/`            | `ops_launcher.cpp`、`.rc`、`.manifest`                                                                                                            |
| `manager/`             | 部署配置说明；管理器规范脚本位于项目根目录，避免重复                                                                                                                      |

## `tools/` 与 `docs/`

- `tools/build_shaders.py`：自动发现 Vulkan SDK，编译并校验 `src/` 下全部 `.comp`。
- `tools/build_release.py`：重新生成两份清单，可选生成 7z 归档。
- `tools/verify_project.py`：清单哈希、JSON/Python 语法、着色器、无图片与署名校验。
- `tools/build_dll.cmd` / `build_capture.cmd` / `build_launcher.cmd`：可移植 MSVC 构建脚本。
- `docs/`：使用、开发、构建、白皮书、发行说明、更新日志、排错、基准与 `history/`（里程碑、会话实录、上游基线）。所有文档均为纯文本，不含图片。

##
