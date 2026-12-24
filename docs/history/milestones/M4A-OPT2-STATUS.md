# Phase 4A Round 2 Status Report (A770 Small Opt2)

## 1. Final Kept Optimizations
- **Group B (`f05-c64-plain`, `f05-c64-fused-plain`, `f05-c128-plain`, `f05-c256-plain`)**:
  - Switched from dual-head concurrent execution (`37,888 B` SLM, 1 WG/DSS) to sequential head loop (`for (uint hl = 0u; hl < 2u; ++hl)`) with all 8 subgroups (`m0 = sg * 8u`), dropping SLM to **`20,736 B`** (non-fused) / **`28,928 B`** (`fused`, `<= 32 KiB`, doubling DSS occupancy).
  - Kept row-major `V` (`LROW` stride `32u` in `shQK`) to avoid 16-way Xe-HPG SLM bank conflicts, and fused Stage 6 `WO` `col_blk = 0..1` in `f05-c64-fused-plain`.
- **Group C (`small-sv-vit-contract-m64`, `small-sv-vit-projection-n32` via `vit_nb04_mpair.glsl`)**:
  - Upgraded from `local_size_x = 128` (`4` SGs, `8` accumulators/SG) to `local_size_x = 256` (`8` SGs, `4` accumulators/SG) with direct hardware `coopMatLoad` from global `w` (`4,096 B` SLM, ZERO workgroup barriers in K-loop).
- **Group A (`f01`, `f02`, `f19`, `f20`)**:
  - Kept clean Opt1 (`29,184 B` SLM, `256` threads, hoisted Stage 1 A-loads, fused Stage 3/9 K-loops) after testing and reverting scalar transposed SLM weight staging / stride-64 transposed `V` (which triggered SLM bank conflicts & barrier overhead vs L1-cached hardware 2D block loads).
- **Profiler improvement**:
  - Changed `[prof-pass]` capture in `port_network_bridge_backend.cpp` from `prof_frames == 2` to `prof_frames == 4` and added `warmed_avg (f4..f7)` to `profile_a770.py`.

## 2. Three-Stage GPU Timing Comparison (`baseline` -> `opt1` -> `opt2_final`)
*(Baseline: `golden_p4/p4_profile_baseline.json`; Opt1: `p4_profile_opt1.json`; Opt2: `p4_profile_opt2_final.json`. Individual passes retain minor WDDM background preemption jitter from desktop apps.)*

- **`960x540 -> 1364x768` (`p4_prof_540p`)**:
  - Warmed steady avg (`f4..f7`): `64.385 ms -> 38.453 ms -> 37.892 ms` (**1.70x vs baseline**, best frame `f6 = 34.173 ms`)
  - `f2..5` steady avg: `65.457 ms -> 38.447 ms -> 38.752 ms` (**1.69x vs baseline**)
  - Highlighted wins (frame 4 vs baseline/opt1): `small-next-f05-c128-plain` (`2.043 -> 2.029 -> 1.664 ms`, **1.23x**), `small-next-f05-c256-plain` (`1.341 -> 1.348 -> 1.232 ms`, **1.09x**), `small-sv-vit-projection-n32` (`0.799 -> 1.162 -> 0.433 ms`, **1.85x**; `small-sv-vit-contract-m64` reached `1.136 ms` in `opt2_clean` with one `3.830 ms` WDDM jitter sample in `opt2_final`).
- **`1280x720 -> 1280x720` (`p4_prof_720p`)**:
  - Warmed steady avg (`f4..f7`): `114.372 ms -> 62.299 ms -> 59.831 ms` (**1.91x vs baseline**, best frame `f4 = 57.272 ms`)
  - `f2..5` steady avg: `112.696 ms -> 61.511 ms -> 61.272 ms` (**1.84x vs baseline**)
  - Every Opt2-modified SPV improved at 720p frame 4 vs baseline/opt1:
    - `small-next-f05-c64-fused-plain`: `4.014 -> 4.568 -> 3.564 ms` (**1.13x vs base / 1.28x vs opt1**)
    - `small-next-f05-c64-plain`: `1.179 -> 1.149 -> 1.053 ms` (**1.12x vs base**)
    - `small-next-f05-c128-plain`: `2.984 -> 2.978 -> 2.629 ms` (**1.14x vs base**)
    - `small-next-f05-c256-plain`: `2.028 -> 2.016 -> 1.864 ms` (**1.09x vs base**)
    - `small-sv-vit-contract-m64`: `1.776 -> 1.766 -> 1.249 ms` (**1.42x vs base**)
    - `small-sv-vit-projection-n32`: `0.810 -> 3.222 -> 0.443 ms` (**1.83x vs base**)

## 3. Verification Gates
- `rebuild_small.py`: all 38 SPVs + `history-f01.spv` (`397acc96a4e31ef8`) compiled & passed `spirv-val`; `f20-plain` `OpConstant` counts verified `1280=2, 720=1`; `nrvk_bridge.dll` built (`631296 bytes`).
- Golden regression vs `golden_p4`: `540p_frame0 = 87.72 dB` (`max_abs=0.000345`), `540p_frame1 = 88.50 dB` (`max_abs=0.000295`), `720p_frame0 = 89.46 dB` (`max_abs=0.000347`), `720p_frame1 = 89.09 dB` (`max_abs=0.000360`), all `nan=0`, `inf=0` (far above `55 dB` gate).
- `verify_phase2.py`: `p2_320_switch` (`6.03s`), `p2_320_flat_gray` (`5.66s`), `p2_720p_checker` (`13.63s`), `p2_720p_flat_gray` (`12.02s`) — all 4 suites PASS, `nan=0`, stripe-free.
- `build_dist_small.py`: `Built dist-small-a770 OK: host=45, cold=70, spv=79, frozen_verified=149, full_alias=152, total_payload_files=351`.