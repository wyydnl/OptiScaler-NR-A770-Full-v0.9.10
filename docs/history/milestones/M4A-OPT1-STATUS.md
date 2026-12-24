# Phase 4A Step 2 Status Report (A770 Small Opt1)

## 1. Optimization Summary
Applied 4 structural optimizations to the Top-4 C32 bottlenecks (`f01-plain`, `f02-plain`, `f19-small-f2-plain`, `f20-plain`):
1. Upgraded `f01-plain`, `f02-plain`, and `f19-small-f2-plain` from `local_size_x = 128` (4 subgroups, serial `r = 0..1` loops) to `local_size_x = 256` (8 subgroups, `m0 = sg * 8u`). (`f20-plain` already used `256`).
2. Eliminated `shared float16_t shP[4096]` (`8,192 B`) via zero-conflict SLM overlay (`29,184 B <= 32 KiB`, doubling DSS occupancy):
   - Stage 6–8 `P[64][64]`: rows `0..31` in `shX[0..2047]`, rows `32..63` in `shArena[6144..8191]`.
   - Stage 8 `CTX[64][32]`: written to `shArena[0..2047]` (overwriting dead `Q`).
3. Hoisted Stage 1 `A770_A` matrix loads (`xa0, xa1`) outside the 8-iteration `col_blk` loop (`8x` fewer `shX` coopMatLoads).
4. Fused `side = 0..1` K-loops in Stage 3 (`Contract Y`) and Stage 9 (`Output O`) (`2x` fewer `shArena` coopMatLoads).

## 2. Measured GPU Speedup (`profile_a770.py`: `p4_profile_baseline.json` vs `p4_profile_opt1.json`)
- **960x540 -> 1364x768 (`p4_prof_540p`, frames 2..5 steady avg)**:
  - Total GPU time: `65.457 ms -> 38.447 ms` (**1.70x faster**, `-41.3%`)
  - `gather`: `0.108 ms -> 0.109 ms` | `network`: `65.273 ms -> 38.265 ms` (**1.71x**) | `scatter`: `0.076 ms -> 0.073 ms`
  - Top-4 sum (frame 2): `44.994 ms -> 19.272 ms` (**2.33x faster**)
    - `history-f01.spv`: `18.572 ms -> 9.088 ms` (**2.04x**, shmem `35328 -> 29184 B`)
    - `small-next-f02-plain-a770.spv`: `14.335 ms -> 4.920 ms` (**2.91x**, shmem `35328 -> 29184 B`)
    - `small-next-f19-small-f2-plain-a770.spv`: `7.075 ms -> 1.790 ms` (**3.95x**, shmem `35328 -> 29184 B`)
    - `small-next-f20-plain-a770.spv`: `5.012 ms -> 3.473 ms` (**1.44x**, shmem `37376 -> 29184 B`)
- **1280x720 -> 1280x720 (`p4_prof_720p`, frames 2..5 steady avg)**:
  - Total GPU time: `112.696 ms -> 61.511 ms` (**1.83x faster**, `-45.4%`)
  - `gather`: `0.199 ms -> 0.198 ms` | `network`: `112.373 ms -> 61.185 ms` (**1.84x**) | `scatter`: `0.124 ms -> 0.128 ms`
  - Top-4 sum (frame 2): `82.815 ms -> 31.385 ms` (**2.64x faster**)
    - `history-f01.spv`: `38.353 ms -> 12.627 ms` (**3.04x**)
    - `small-next-f02-plain-a770.spv`: `25.557 ms -> 8.743 ms` (**2.92x**)
    - `small-next-f19-small-f2-plain-a770.spv`: `8.954 ms -> 3.705 ms` (**2.42x**)
    - `small-next-f20-plain-a770.spv`: `9.951 ms -> 6.310 ms` (**1.58x**)

## 3. Verification Gates
- `rebuild_small.py`: all 38 SPVs + `history-f01.spv` (`397acc96a4e31ef8`) compiled & passed `spirv-val`, `f20-plain` OpConstants verified `1280=2, 720=1`, `nrvk_bridge.dll` built (`631296 bytes`).
- Golden regression vs `golden_p4`: `540p_frame0`, `540p_frame1`, `720p_frame0`, `720p_frame1` all **PSNR 999.00 dB (`max_abs=0.000000`, `mean_abs=0.00000000`, `nan=0`, `inf=0`)**.
- `verify_phase2.py`: `p2_320_switch` (`6.20s`), `p2_320_flat_gray` (`5.44s`), `p2_720p_checker` (`12.41s`), `p2_720p_flat_gray` (`10.84s`) all PASS, `nan=0`, stripe-free.
- `build_dist_small.py`: rebuilt `a770-work\dist-small-a770` (`host=45, cold=70, spv=79, frozen_verified=149, full_alias=152, total_payload_files=351`).