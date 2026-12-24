# 署名与致谢

> ## 该项目由安曦和布丁制作完成
>
> - 制作：@布丁/安曦
> - 全程指导：@安曦
> - 资料提供：@灰葉白鸠、@安曦、@CC

## 许可协议

本项目采用 **GNU General Public License Version 3 (GPL-3.0)** 授权，完整协议文本见根目录 `LICENSE`，署名与第三方声明见 `NOTICE`。

## 感谢上游项目

本项目基于以下上游开源项目构建，谨向各上游作者与贡献者致以诚挚感谢：

- **OptiScaler** — https://github.com/optiscaler/OptiScaler（GPL-3.0）
- **Mochizuki DLSSNR-AMD** — https://github.com/mochizuki0323/DLSSNR-AMD（MIT；组合运行时含 `MatheusFerreiraS/neural-amd-opti`，GPL-3.0）
- **RenoDX** — https://github.com/clshortfuse/renodx（MIT）
- **TheAutomatic/dlss-5-amd-project** — https://github.com/TheAutomatic/dlss-5-amd-project（同步屏障修复设计参考）
- **Overclockers/OptiScaler-Releases** — https://github.com/Overclockers/OptiScaler-Releases（AmdSpoofing.asi 基础，原发布无独立许可）

同时感谢群友提供的 `SOURCE/FP16-Next/`、`ArcA-DevKit`、`Intel-NR-Unified-v0.7.3` 等无公开仓库地址的早期基线资料。

上游仓库、协议与组件的完整对照表见 [`docs/UPSTREAM-LICENSES.md`](docs/UPSTREAM-LICENSES.md)；各组件原始许可与来源说明集中保存在 `payload/Licenses/`：

- OptiScaler 上游许可：`payload/Licenses/OptiScaler_LICENSE.txt`
- Intel XeSS / XeFG：`payload/Licenses/XeSS_LICENSE.txt`
- AMD FidelityFX：`payload/Licenses/FidelityFX_v1_LICENSE.md`、`FidelityFX_v2_LICENSE.md`
- DirectX / NVIDIA DLSS：`payload/Licenses/DirectX_LICENSE.txt`、`NVIDIA_DLSS_LICENSE.txt`
- ONNX Runtime / RenoDX / Mochizuki / YuNet / PPHumanSeg / YOLO11 / NotoSansSC / XMX 等：详见 `payload/Licenses/` 目录与 `PATCH.json`。

研发过程中的历史里程碑、会话实录与上游基线说明保存在 `docs/history/`，仅含文字记录，不含任何图片。
