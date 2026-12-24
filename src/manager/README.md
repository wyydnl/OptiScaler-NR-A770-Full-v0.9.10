# 桌面管理器与部署配置源码说明

> 该项目由安曦和布丁制作完成。

为避免重复与版本分叉，本项目的管理器与安装器规范脚本统一存放在**项目根目录**，本目录不再保留副本：

- `A770-Small-Manager.ps1` / `A770-Small-Manager.cmd`：WPF 图形化管理器
- `Install-A770-Small.ps1` / `Install-A770-Small.cmd`：安装、卸载与诊断日志导出
- `Uninstall-A770-Small.cmd`、`Test-A770-Offline.cmd`

部署配置文件的规范位置：

- `payload/OptiScaler.ini`：A770 默认配置
- `nr_input_adapter.hlsl`（与 `payload/nr_hdr_proxy.hlsl` 内容一致）：输入/合成着色器

原始研发资料包中的 `payload-configs/` 与上述文件完全一致，较旧的 `.ps1` 变体引用了本发行包不存在的 `dlss-nr-xmx` 载荷，已作为重复/废弃内容移除。如需修改管理器或安装逻辑，请直接编辑根目录脚本，并运行 `python tools/verify_project.py --full` 校验。
