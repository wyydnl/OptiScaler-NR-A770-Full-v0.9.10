# Milestone 2 Status: DevKit M0 Backend Guardrails + Production/History/720p/Flat-Gray Verification (Small Model)

## 1. DevKit M0 C++ Backend Guardrails Merged
Modified `a770-work/small-a770/src/source/source/vulkan/port_network_bridge_backend.cpp`:
- **`VK_PIPELINE_SHADER_STAGE_CREATE_REQUIRE_FULL_SUBGROUPS_BIT`**: Added whenever `subgroup >= 32u` in `pipeline()`, enforcing SG32 wave width on Intel Arc A770 compute pipelines.
- **CoopMat Shape Capability Probe**: Enumerated `vkGetPhysicalDeviceCooperativeMatrixPropertiesKHR` in `nrvk_backend_init_geometry()` checking `FP16 * FP16 -> FP32` (`VK_SCOPE_SUBGROUP_KHR`) for `8x8x16` and `8x16x16`, logging caps to stderr (`[nrvk] coopmat caps: dev=0x56a0 8x8x16=1 8x16x16=0 slm=49152`), and enforcing `has_8x8x16`.
- Rebuilt via `a770-work/small-a770/rebuild_small.py` -> `nrvk_bridge.dll` (`627712` bytes).

## 2. Hardware Verification Results (`NrOfflineCheck.exe` on Intel Arc A770, `switch_modes=true`)
All 4 suites executed with `switch_modes=true` (covering `history-f01.spv`, `history-f21.spv`, multires `360p`, bit-exact reset frames `0==2==5`, zero-residual identity frame `6==input`, and `nan=0`/`inf=0`):

| Suite | Geometry | Wall Time | Receipt | Frame 0 PSNR / Corr | Frame 1 (History) PSNR / Corr | Frame 3 (360p) PSNR / Corr | Interior `col_detrended_std` (f0 / f1 / f3) | Interior `dom_period` (f0) |
|---|---|---:|---|---|---|---|---|---|
| `p2_320_switch` | 320x320 -> 640x640 | 25.67 s | PASS (7/7) | 26.41 dB / 0.986360 | 26.73 dB / 0.987903 | 26.40 dB / 0.986330 | 0.001636 / 0.000883 / 0.001623 | 288.0 px |
| `p2_320_flat_gray` | 320x320 flat 0.25 | 5.11 s | PASS (7/7) | 30.99 dB / — | 31.71 dB / — | 30.95 dB / — | **0.000679 / 0.000560 / 0.000686** | 288.0 px |
| `p2_720p_checker` | 1280x720 -> 1280x720 | 11.77 s | PASS (7/7) | 26.92 dB / 0.963580 | 28.09 dB / 0.971660 | 29.34 dB / 0.986409 | 0.003254 / 0.003597 / 0.001656 | 1248.0 px |
| `p2_720p_flat_gray` | 1280x720 flat 0.25 | 10.47 s | PASS (7/7) | 33.49 dB / — | 33.76 dB / — | 32.18 dB / — | **0.001819 / 0.001797 / 0.002003** | 1248.0 px |

## 3. Visual Inspection Summary
- 测试输出图像 and 测试输出图像: sharp 1280x720 checkerboard gradients with zero stripe or tile corruption.
- 测试输出图像 and 测试输出图像 (8x contrast amplified): smooth low-frequency macro shading gradient across the full 1280px span (`dom_period = 1248 px`), **zero** `2/4/8/16/32 px` vertical stripe artifacts.