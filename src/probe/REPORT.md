# Intel Arc A770 (Alchemist) Adaptation Prototype Report

## 1. Environment & Toolchain Verified

- **GPU**: `Intel(R) Arc(TM) A770 Graphics` (`vendor=0x8086`, `device=0x56a0`, Driver `32.0.101.9175` / Vulkan `driverVersion=1663959`, Vulkan API `1.4.359`)
- **Hardware Capabilities Observed**:
  - `maxComputeSharedMemorySize`: `49152` bytes (48 KiB)
  - `minSubgroupSize = 8`, `maxSubgroupSize = 32`
  - `VK_KHR_cooperative_matrix` supported shapes (`scope = Subgroup (3)`):
    - `M=8, N=8, K=16`: `A=f16, B=f16, C=f32, Result=f32`
    - `M=8, N=8, K=32`: `A=u8, B=u8, C=u32, Result=u32`
    - `M=8, N=8, K=32`: `A=i8, B=i8, C=i32, Result=i32`
- **Installed Toolchain Paths (Relocated to D: `a770-work/tools/`)**:
  - Vulkan SDK `1.4.363.0`: `a770-work\tools\VulkanSDK\1.4.363.0` (`glslangValidator.exe` `11:16.6.0`, `spirv-val.exe` `v2026.4`)
  - CMake `4.4.4`: `a770-work\tools\cmake\bin\cmake.exe`
  - MSVC Build Tools `2022` (`14.44.35207` / `cl.exe` `19.44.35230`): `a770-work\tools\VS2022BuildTools` (with NTFS junction from `C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools`)
  - Windows SDK `10.0.26100.0`: `a770-work\tools\WindowsKits10` (`Include`, `Lib`, `bin` with NTFS junctions from `C:\Program Files (x86)\Windows Kits\10`)
  - Shared temp/cache workspace: `a770-work\temp\` and `a770-work\cache\`

---

## 2. Experiment 1: `8x8x16` CoopMat, Shared-Memory Handoff & XMX Benchmark

Tested in `a770-prototype/src/a770_probe.cpp` (`gemm_a770_8x8x16.comp` vs `gemm_b580_8x16x16.comp`, and `256x256x256` GEMM `bench_a770_8x8x16.comp` vs `bench_alu_fp16.comp`).

### 2.1 Subgroup Size & Shared-Memory Handoff Accuracy
Stage 1 (`(8x32) * (32x16)` reading B580 `16x16` column-major weight tiles split into two `16x8` loads at offsets `+0` and `+128`, `stride=16`) -> `nr_act_h` in shared memory -> Stage 2 (`(8x16) * (16x16)`):

| Variant | Pipeline | `stage1_max_err` | `stage1_rmse` | `stage2_max_err` | `stage2_rmse` | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `A770 8x8x16 SG8` | `rc=0` | `2.98023e-08` | `1.0928e-08` | `1.49012e-08` | `5.17934e-09` | **PASS** |
| `A770 8x8x16 SG16` | `rc=0` | `2.98023e-08` | `1.0928e-08` | `1.49012e-08` | `5.17934e-09` | **PASS** |
| `A770 8x8x16 SG32` | `rc=0` | `2.98023e-08` | `1.0928e-08` | `1.49012e-08` | `5.17934e-09` | **PASS** |
| `B580 8x16x16 SG32` (load/store only, no lane map) | `rc=0` | `6.09607e-05` | `2.48641e-05` | — | — | Driver accepts `8x16x16` via lowering |

### 2.2 `256x256x256` GEMM Throughput (`50` warmup + `200` measured dispatches)

| Kernel | GPU Time (ms) | Throughput (TFLOPS) | Speedup vs ALU | `max_err` | `rmse` |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `ALU FP16->FP32` (`16x16` WG) | `0.0753247` | `0.445464` | `1.00x` | `0` | `0` |
| `XMX 8x8x16 SG8` | `0.0127607` | `2.62952` | `5.90x` | `3.8743e-07` | `6.2184e-08` |
| `XMX 8x8x16 SG16` | `0.0111107` | `3.02002` | `6.78x` | `3.8743e-07` | `6.2184e-08` |
| **`XMX 8x8x16 SG32`** | **`0.0101516`** | **`3.30535`** | **`7.42x`** | `3.8743e-07` | `6.2184e-08` |

**Key takeaway**: `SG32` is both the fastest subgroup size on A770 (`3.31 TFLOPS`, `7.42x` over pure FP16 ALU) and already matches the `requiredSubgroupSize = 32` contract in `port_network_runtime.txt`.

---

## 3. Experiment 2: Real Project Kernel (`f03-plain`) with Staged Small Weights

Tested against actual `ioport_2_ioport_pack.fp16.bin` (`37,632` bytes, `weight_half = 16768`, `K=32, N=64`) using `PASS 2 "r02_ioport_block2_0"` parameters.

### 3.1 Accuracy (`320x320x32 -> 160x160x64` vs CPU FP16/FP32 Reference)

| Shader | `pipeline_ok` | `gpu_ms` | `max_abs_err` | `rmse` | `exact_fp16` | `ulp<=1` | `nonfinite` |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| Original B580 `small-next-f03-plain.spv` (`SG32`) | `1 (rc=0)` | `0.111396` | **`1.13965`** | **`0.178739`** | **`25.0126%`** | `25.0388%` | `0` |
| **Ported `f03_a770.spv` (`8x8x16` + SLM, `SG32`)** | `1 (rc=0)` | `0.123990` | **`0`** | **`0`** | **`100%`** | **`100%`** | `0` |

### 3.2 Production 720p Geometry Timing (`672x384x32 -> 336x192x64`, `8064x2x1` grid, `20` warmup + `100` measured)

| Shader | `pipeline_ok` | `gpu_ms` |
| :--- | :--- | :--- |
| Original B580 `small-next-f03-plain.spv` (`SG32`) | `1 (rc=0)` | `1.63782` |
| **Ported `f03_a770.spv` (`8x8x16` + SLM, `SG32`)** | `1 (rc=0)` | **`1.37996`** |

---

## 4. Architectural Implications for Full A770 Port (Small & Full Models)

1. **Exact Root Cause Confirmed**:
   The A770 Vulkan driver (`32.0.101.9175`) does not reject `8x16x16` or `MAT_H` (`float16_t` accumulator) at pipeline creation—it lowers them silently, causing `f03` (and all kernels relying on B580's `register_handoff.glsl` / `aa[i]` / `x[i]` register lane indexing) to read/write **75% wrong lanes** (`25%` exact rate on `f03`, explaining the `9.48 dB` / `11.11 dB` PSNR garbage in `NrOfflineCheck`).
2. **Zero Weight Repacking Required**:
   Existing `16x16` column-major weight tiles (`pack_b580_weights.py`) work out of the box on A770 by splitting each `16x16` load into two `16x8` loads at `+0` and `+128` (`stride=16`).
3. **Porting Strategy for All 39 Small SPVs (and 39 Full SPVs)**:
   - Keep `requiredSubgroupSize = 32` (`SG32`) and all `port_network_runtime.txt` push constants / buffer layouts intact.
   - Replace `8x16x16` + `MAT_H` with native A770 `8x8x16` (`MAT_C` FP32 accumulator) and portable shared-memory tile handoffs instead of B580 lane-index register shuffles (`register_handoff.glsl` / `c64_ch_to_a` / `aa[i]=...`).
   - Monitor per-pass shared memory usage against A770's `49152` byte (`48 KiB`) limit (Small max currently `24,576` B; Full max currently `45,056` B — Full's `44 KiB` passes leave only `4 KiB` headroom, whereas Small's `24 KiB` leaves `24 KiB` headroom).
   - Rebuild `port_network_bridge_backend` / `nrvk_bridge.dll` with updated `port_network_bridge_backend_frozen.inc` / `nrvk_build_identity.inc` hashes for the A770 SPVs (note: freeing space on `C:` or repairing VS Build Tools registration is recommended before running full CMake MSBuild targets, or building via `NMake Makefiles` / `cl.exe`).
