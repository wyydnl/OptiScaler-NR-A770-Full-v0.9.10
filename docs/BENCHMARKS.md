# 性能基准数据

> 该项目由安曦和布丁制作完成。

测试环境：Intel Arc A770 (`VEN_8086&DEV_56A0`)，驱动 `32.0.101.9175`，Vulkan `1.4.359`，Cooperative Matrix `8x8x16-sg32`，SLM ≤ 32 KiB，离线 7 帧全链路计时。

## A770 实机推理耗时（Full vs Small）

| 分辨率 | Full (71-block) | Small (31-block) |
|---|---:|---:|
| 360p (640x360) | 47.89 ms | 27.19 ms |
| 480p (854x480) | 64.12 ms | 37.26 ms |
| 540p (960x540) | 74.61 ms | 43.56 ms |

默认配置为 `Small + 540p` 以保证开箱流畅；追求更强光影/材质重塑时可在游戏内菜单切换 `完整 Full (71块)`，建议搭配 `360p–480p` + `XeFG` 帧生成。

## Small 核心算子 Opt1 加速效果

针对 `history-f01`、`f02-plain`、`f19-small-f2-plain`、`f20-plain`（256 线程、SLM 29,184 B ≤ 32 KiB）：

| 场景 | 基线 | Opt1 | 加速比 |
|---|---:|---:|---:|
| 540p 总耗时（稳态均值） | 65.457 ms | 38.447 ms | 1.70x (-41.3%) |
| 720p 总耗时（稳态均值） | 112.696 ms | 61.511 ms | 1.83x (-45.4%) |
| 540p Top-4 合计 | 44.994 ms | 19.272 ms | 2.33x |
| 720p Top-4 合计 | 82.815 ms | 31.385 ms | 2.64x |

Golden 回归检查与优化前按位一致（`PSNR=999.00 dB`，`max_abs=0.000000`，零竖纹）。

## 原始基准记录

`docs/benchmarks/` 保存了研发期全部原始测速与烟雾测试记录（`checkpoint.txt`、`component_status.json`、`receipt.json` 及 `p2_*`、`p4_profile_*`、`route_b_*` 等 JSON），用于复现与对比：
- `dist_final_small` / `dist_final_full`：最终分发包 7 帧验收
- `flagship_v08_small` / `flagship_v08_full`：v0.8 旗舰版基线
- `full_prof_360p` / `480p` / `540p`、`small_prof_360p` / `480p` / `540p`、`p4_prof_720p`：分分辨率逐 pass 计时
- `ops_v091_smoke`：v0.9.1 烟雾测试
