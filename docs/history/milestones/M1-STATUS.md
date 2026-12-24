# Milestone 1 Status: Intel Arc A770 Adaptation (Small Model)

## 1. Root Cause on Intel Arc A770
- **Target Hardware**: Intel Arc A770 (`PCI\VEN_8086&DEV_56A0`, Driver `32.0.101.9175`, Vulkan `1.4.359`).
- **Incompatibility in Original B580 Shaders**:
  - 38 of 39 active SPVs in the Small profile used B580-specific `8x16x16` cooperative matrix shapes (`coopmat<..., 8, 16>`, `16, 16`) and/or `MAT_H` (`float16_t` accumulator) plus B580 sealed lane/component ownership assumptions (`(lane & 15u)`, `(lane >> 4u) + 2*ci`, cross-subgroup `subgroupShuffleXor` layouts).
  - Intel Arc A770 Vulkan driver (`SG32` enforced via `VkPipelineShaderStageRequiredSubgroupSizeCreateInfo`) only supports `8x8x16` (`float16_t A` `[8x16]`, `float16_t B` `[16x8]`, `float32 C` `[8x8]`) with `Scope=Subgroup` and `49152` B max shared local memory (SLM).
  - Running the unported B580 shaders on A770 produced severe vertical stripe corruption (测试输出图像, `PSNR = 9.48 dB`, `corr = 0.348936`, `HTV = 0.296450`).

## 2. Ported Shaders & Build Verification
- **All 38 active coopMat SPVs** in `a770-work/small-a770/runtime/manifest/port_network_runtime.txt` were ported under `a770-work/small-a770/a770_shaders/` to native A770 `8x8x16` FP16->FP32 cooperative matrices + portable SLM staging (`<= 37888 B`, all within `49152 B`), plus automatic regeneration of `history-f01.spv` via `history_variants.py`:
  - **Spatial (27 SPVs)**: `small-next-f01-plain` (35328 B, + `history-f01.spv`), `f02-plain` (35328 B), `f03-plain` (1536 B), `f04-c{64,128,256}-plain` (14336 B), `f05-c{64,64-fused,128,256}-plain` (37888 B), `f06-c{128,256}-plain` (4096 B), `f07-c{64,128,256}-plain` (6144 / 8192 / 12288 B), `c3x-pre{64,128,256}-plain` (8192 / 12288 / 12288 B), `c3x-body{64,128,256}-plain` (20480 / 20480 / 12288 B), `c3x-d2-c{64,128,256}-plain` (4096 B), `f17-plain` (512 B, `PROJECT_PAIR=2`), `f19-small-f2-plain` (35328 B), `f20-plain` (37376 B, verified `OpConstant` counts `1280=2, 720=1` for `reshape_tail_spirv`).
  - **SplitViT (11 SPVs)**: `small-sv-l0-p2` (12288 B), `small-sv-l1-n32` (4096 B), `small-sv-l2-standard` (24576 B), `small-sv-l3` (2048 B, `KIND=1`), `small-sv-l3-pool` (4096 B, `KIND=2`), `small-sv-l4-head` (4096 B, `KIND=3`), `small-sv-vit-expand` (4096 B), `small-sv-vit-contract-m64` (2048 B), `small-sv-vit-qkv` (12288 B), `small-sv-vit-attention` (14464 B), `small-sv-vit-projection-n32` (2048 B).
  - **Unchanged (1 SPV)**: `small-next-f21-plain.spv` (no cooperative matrix instructions).
- Every overridden SPV compiled with `glslangValidator.exe -V --target-env vulkan1.3` (`exit 0`) and passed `spirv-val.exe --target-env vulkan1.3` (`exit 0`).
- `a770-work/small-a770/rebuild_small.py` updated manifests, regenerated frozen SHA-256 identity (`port_network_bridge_backend_frozen.inc`, `nrvk_build_identity.inc`), and linked `a770-work/small-a770/runtime/nrvk_bridge.dll` (`626688` bytes).

## 3. End-to-End Hardware Run (`NrOfflineCheck.exe` on A770)
- **Command**:
  `NrOfflineCheck.exe nrvk_bridge.dll runtime\manifest preflight a770-work\cache\m1_small_320 320 320 640 640 0 baseline`
- **Result**: `exit=0`, `NORMAL_CLOSE`, `receipt.json` status **`MULTIRES_COMPONENT_SEVEN_FRAME_PASS`** (`frames_rendered=7`, `frames_retired=7`, `finite_all=true`, `alpha1=true`), `component_status.json` (`processed_count=7`, `last_status=0`, `first_wait_failure.present=false`, `geometry`: render `[320,320]`, output `[640,640]`).

## 4. Quantitative & Visual Verification (`check_output.py`, RGB `320x320`)
| Output | Min | Max | Mean | Std | HTV | NaN / Inf | PSNR vs Input | Pearson Corr | MAE |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `input` (`preflight/port_queue_backend_component_color.bin`) | 0.150000 | 0.650000 | 0.424503 | 0.162272 | 0.019330 | 0 / 0 | — | — | — |
| `before_broken` (`baseline_small_320/frame0_out_fp32.bin`) | 0.000000 | 1.000000 | 0.539828 | 0.332603 | 0.296450 | 0 / 0 | 9.48 dB | 0.348936 | 0.279724 |
| `after_m1_f0` (`m1_small_320/frame0_out_fp32.bin`) | 0.126694 | 0.638115 | 0.402722 | 0.126915 | 0.020579 | 0 / 0 | **26.41 dB** | **0.986360** | 0.039243 |
| `after_m1_f1` (`m1_small_320/frame1_out_fp32.bin`) | 0.130471 | 0.642270 | 0.402446 | 0.128640 | 0.020071 | 0 / 0 | **26.73 dB** | **0.987903** | 0.038524 |

Visual inspection of 测试输出图像 and 测试输出图像 confirms clean checkerboard and gradient reconstruction matching 测试输出图像, completely eliminating the striped corruption seen in 测试输出图像.