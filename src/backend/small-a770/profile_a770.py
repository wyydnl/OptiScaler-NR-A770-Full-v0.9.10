"""Profile A770 Small model per-pass GPU timings at 960x540 and 1280x720 (R4 + R6)."""
from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import time
from collections import defaultdict
from pathlib import Path

import numpy as np

from env_config import resolve_env

SMALL_ROOT = Path(__file__).resolve().parent
WORK_ROOT = SMALL_ROOT.parent
CACHE_DIR = WORK_ROOT / "cache"

_ENV = resolve_env()
PREFLIGHT_EXE = _ENV["preflight_dir"] / "NrOfflineCheck.exe"
TMP_DIR = _ENV["temp_dir"]
BRIDGE_DLL = SMALL_ROOT / "runtime" / "nrvk_bridge.dll"
MANIFEST_DIR = SMALL_ROOT / "runtime" / "manifest"

PROF_RE = re.compile(
    r"^\[prof\] frame=(\d+) net=(\d+x\d+) gather_ms=([0-9.]+) network_ms=([0-9.]+) scatter_ms=([0-9.]+) total_ms=([0-9.]+)$"
)
PASS_RE = re.compile(
    r"^\[prof-pass\] idx=(\d+) name=(\S+) spv=(\S+) grid=(\d+)x(\d+)x(\d+) shmem=(\d+) ms=([0-9.]+)$"
)


def write_checker_inputs(out_dir: Path, w: int, h: int) -> None:
    out_dir.mkdir(parents=True, exist_ok=True)
    color_p = out_dir / "port_queue_backend_component_color.bin"
    motion_p = out_dir / "port_queue_backend_component_motion.bin"
    depth_p = out_dir / "port_queue_backend_component_depth.bin"
    if color_p.exists() and motion_p.exists() and depth_p.exists():
        if color_p.stat().st_size == w * h * 16:
            return

    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    gx = xx / max(w - 1, 1)
    gy = yy / max(h - 1, 1)
    chk = np.where((((xx.astype(np.int32) // 16) + (yy.astype(np.int32) // 16)) & 1) == 0, 0.08, -0.08).astype(np.float32)
    rgba = np.empty((h, w, 4), dtype=np.float32)
    rgba[:, :, 0] = np.clip(0.23 + 0.34 * gx + chk, 0.15, 0.65)
    rgba[:, :, 1] = np.clip(0.23 + 0.34 * gy + chk, 0.15, 0.65)
    rgba[:, :, 2] = np.clip(0.49 - 0.20 * gx - 0.14 * gy - chk, 0.15, 0.65)
    rgba[:, :, 3] = 1.0
    motion = np.zeros((h, w, 2), dtype=np.float32)
    depth = np.full((h, w), 0.5, dtype=np.float32)
    rgba.tofile(color_p)
    motion.tofile(motion_p)
    depth.tofile(depth_p)


def spv_family(spv_name: str) -> str:
    if "__" in spv_name:
        return spv_name.split("__", 1)[1]
    return spv_name


def run_profile(name: str, input_dir: Path, w: int, h: int, ow: int, oh: int, enable_passes: bool = True) -> dict:
    out_dir = CACHE_DIR / name
    if out_dir.exists():
        shutil.rmtree(out_dir)

    TMP_DIR.mkdir(parents=True, exist_ok=True)
    env = os.environ.copy()
    env["TEMP"] = str(TMP_DIR)
    env["TMP"] = str(TMP_DIR)
    env["NRVK_PROFILE_PASSES"] = "1" if enable_passes else "0"

    cmd = [
        str(PREFLIGHT_EXE),
        str(BRIDGE_DLL),
        str(MANIFEST_DIR),
        str(input_dir),
        str(out_dir),
        str(w),
        str(h),
        str(ow),
        str(oh),
        "0",
        "baseline",
    ]
    t0 = time.perf_counter()
    res = subprocess.run(cmd, env=env, capture_output=True, text=True, encoding="utf-8", errors="replace")
    wall_s = time.perf_counter() - t0
    log_text = (res.stdout or "") + "\n" + (res.stderr or "")
    (out_dir / "prof_runner.log").write_text(log_text, encoding="utf-8")
    if res.returncode != 0:
        raise RuntimeError(f"{name} failed rc={res.returncode}\n{log_text[-1500:]}")

    frames = []
    passes = []
    for line in log_text.splitlines():
        line = line.strip()
        m = PROF_RE.match(line)
        if m:
            frames.append({
                "frame": int(m.group(1)),
                "net": m.group(2),
                "gather_ms": float(m.group(3)),
                "network_ms": float(m.group(4)),
                "scatter_ms": float(m.group(5)),
                "total_ms": float(m.group(6)),
            })
            continue
        pm = PASS_RE.match(line)
        if pm:
            gx, gy, gz = int(pm.group(4)), int(pm.group(5)), int(pm.group(6))
            passes.append({
                "idx": int(pm.group(1)),
                "name": pm.group(2),
                "spv": spv_family(pm.group(3)),
                "grid": f"{gx}x{gy}x{gz}",
                "workgroups": gx * gy * gz,
                "shmem": int(pm.group(7)),
                "ms": float(pm.group(8)),
            })

    steady = [f for f in frames if f["frame"] in (2, 3, 4, 5)]
    if not steady:
        steady = frames[1:] if len(frames) > 1 else frames
    warmed = [f for f in frames if f["frame"] in (4, 5, 6, 7)]
    if not warmed:
        warmed = steady

    steady_avg = {
        k: sum(f[k] for f in steady) / len(steady)
        for k in ("gather_ms", "network_ms", "scatter_ms", "total_ms")
    } if steady else {}
    warmed_avg = {
        k: sum(f[k] for f in warmed) / len(warmed)
        for k in ("gather_ms", "network_ms", "scatter_ms", "total_ms")
    } if warmed else {}

    net_pass_sum = sum(p["ms"] for p in passes)
    by_spv: dict[str, dict] = defaultdict(lambda: {"count": 0, "total_ms": 0.0, "shmem": 0, "total_workgroups": 0, "sample_name": ""})
    for p in passes:
        entry = by_spv[p["spv"]]
        entry["count"] += 1
        entry["total_ms"] += p["ms"]
        entry["shmem"] = max(entry["shmem"], p["shmem"])
        entry["total_workgroups"] += p["workgroups"]
        if not entry["sample_name"]:
            entry["sample_name"] = p["name"]

    ranked = []
    for fam, info in by_spv.items():
        ranked.append({
            "spv": fam,
            "count": info["count"],
            "total_ms": info["total_ms"],
            "pct_of_network": (100.0 * info["total_ms"] / net_pass_sum) if net_pass_sum > 0 else 0.0,
            "avg_ms": info["total_ms"] / info["count"],
            "shmem": info["shmem"],
            "total_workgroups": info["total_workgroups"],
            "sample_name": info["sample_name"],
        })
    ranked.sort(key=lambda x: x["total_ms"], reverse=True)

    return {
        "name": name,
        "geometry": f"{w}x{h}->{ow}x{oh}",
        "wall_s": wall_s,
        "frames": frames,
        "steady_avg": steady_avg,
        "warmed_avg": warmed_avg,
        "pass_count": len(passes),
        "net_pass_sum_ms": net_pass_sum,
        "top_spv": ranked,
        "passes": passes,
        "golden_f0": str(out_dir / "frame0_out_fp32.bin"),
        "golden_f1": str(out_dir / "frame1_out_fp32.bin"),
    }


def main() -> None:
    parser = argparse.ArgumentParser(description="Profile A770 Small per-pass GPU timings.")
    parser.add_argument("out_json", nargs="?", default=None, help="Optional legacy output filename under cache/")
    parser.add_argument("--res", choices=["all", "540p", "720p"], default="all", help="Resolution profile to run")
    parser.add_argument("--passes", dest="passes", action="store_true", default=True, help="Enable per-pass GPU timestamps")
    parser.add_argument("--no-passes", dest="passes", action="store_false", help="Disable per-pass timestamps")
    parser.add_argument("--out", type=Path, default=None, help="Output JSON path")
    args = parser.parse_args()

    out_data = {}
    ran = []
    if args.res in ("all", "540p"):
        in_540 = CACHE_DIR / "inputs_540p_checker"
        write_checker_inputs(in_540, 960, 540)
        r540 = run_profile("p4_prof_540p", in_540, 960, 540, 1364, 768, enable_passes=args.passes)
        out_data["p540"] = r540
        ran.append(r540)
    if args.res in ("all", "720p"):
        in_720 = CACHE_DIR / "inputs_720p_checker"
        write_checker_inputs(in_720, 1280, 720)
        r720 = run_profile("p4_prof_720p", in_720, 1280, 720, 1280, 720, enable_passes=args.passes)
        out_data["p720"] = r720
        ran.append(r720)

    for r in ran:
        sa = r["steady_avg"]
        wa = r["warmed_avg"]
        if sa and wa:
            print(
                f"\n=== {r['name']} ({r['geometry']}) | wall={r['wall_s']:.2f}s | passes={r['pass_count']} ===\n"
                f"Steady avg (frames 2..5): gather={sa['gather_ms']:.3f}ms  network={sa['network_ms']:.3f}ms  "
                f"scatter={sa['scatter_ms']:.3f}ms  total={sa['total_ms']:.3f}ms\n"
                f"Warmed avg (frames 4..7): gather={wa['gather_ms']:.3f}ms  network={wa['network_ms']:.3f}ms  "
                f"scatter={wa['scatter_ms']:.3f}ms  total={wa['total_ms']:.3f}ms (pass_sum={r['net_pass_sum_ms']:.3f}ms)"
            )
        print("Per-frame totals:")
        for f in r["frames"]:
            print(f"  f{f['frame']}: gather={f['gather_ms']:.3f} net={f['network_ms']:.3f} scatter={f['scatter_ms']:.3f} total={f['total_ms']:.3f}")
        print("Top 15 slowest SPV families (frame 4):")
        for rank, item in enumerate(r["top_spv"][:15], 1):
            print(
                f"  {rank:2d}. {item['spv']:40s} cnt={item['count']:2d} sum={item['total_ms']:7.3f}ms "
                f"({item['pct_of_network']:5.1f}%) avg={item['avg_ms']:6.3f}ms shmem={item['shmem']:5d} wg={item['total_workgroups']}"
            )

    if args.out is not None:
        out_path = args.out
    elif args.out_json is not None:
        out_path = CACHE_DIR / args.out_json
    else:
        out_path = CACHE_DIR / "p4_profile_baseline.json"
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(out_data, indent=2), encoding="utf-8")
    print(f"\nSaved {out_path}")


if __name__ == "__main__":
    main()
