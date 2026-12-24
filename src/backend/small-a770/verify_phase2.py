"""Phase 2 A770 hardware verification: history/switch_modes, flat-gray stripe check, and native 720p (R4 + R6)."""
from __future__ import annotations

import argparse
import json
import math
import os
import shutil
import subprocess
import time
from pathlib import Path

import numpy as np
from PIL import Image

from env_config import resolve_env

ROOT = Path(__file__).resolve().parents[1]
SMALL_ROOT = Path(__file__).resolve().parent
RUNTIME_DIR = SMALL_ROOT / "runtime"
CACHE_DIR = ROOT / "cache"

_ENV = resolve_env()
PREFLIGHT_DIR = _ENV["preflight_dir"]
TMP_DIR = _ENV["temp_dir"]

NROFFLINE = PREFLIGHT_DIR / "NrOfflineCheck.exe"
BRIDGE_DLL = RUNTIME_DIR / "nrvk_bridge.dll"
MANIFEST_DIR = RUNTIME_DIR / "manifest"


def write_synthetic_inputs(out_dir: Path, w: int, h: int, kind: str) -> Path:
    out_dir.mkdir(parents=True, exist_ok=True)
    color_p = out_dir / "port_queue_backend_component_color.bin"
    motion_p = out_dir / "port_queue_backend_component_motion.bin"
    depth_p = out_dir / "port_queue_backend_component_depth.bin"

    rgba = np.empty((h, w, 4), dtype=np.float32)
    if kind == "flat_gray_025":
        rgba[:, :, :3] = 0.25
        rgba[:, :, 3] = 1.0
    elif kind == "checker":
        yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
        gx = xx / max(w - 1, 1)
        gy = yy / max(h - 1, 1)
        chk = np.where((((xx.astype(np.int32) // 16) + (yy.astype(np.int32) // 16)) & 1) == 0, 0.08, -0.08).astype(np.float32)
        rgba[:, :, 0] = np.clip(0.23 + 0.34 * gx + chk, 0.15, 0.65)
        rgba[:, :, 1] = np.clip(0.23 + 0.34 * gy + chk, 0.15, 0.65)
        rgba[:, :, 2] = np.clip(0.49 - 0.20 * gx - 0.14 * gy - chk, 0.15, 0.65)
        rgba[:, :, 3] = 1.0
    else:
        raise ValueError(kind)

    motion = np.zeros((h, w, 2), dtype=np.float32)
    depth = np.full((h, w), 0.5, dtype=np.float32)

    rgba.tofile(color_p)
    motion.tofile(motion_p)
    depth.tofile(depth_p)
    return color_p


def linear_detrend(vec: np.ndarray) -> np.ndarray:
    x = np.arange(vec.size, dtype=np.float64)
    if vec.size < 2:
        return vec.astype(np.float64) - float(vec.mean())
    slope, intercept = np.polyfit(x, vec.astype(np.float64), 1)
    return vec.astype(np.float64) - (slope * x + intercept)


def stripe_metrics(rgba: np.ndarray, crop: int = 0) -> dict:
    sub = rgba[crop:rgba.shape[0] - crop, crop:rgba.shape[1] - crop, :3] if crop > 0 else rgba[:, :, :3]
    luma = (0.2126 * sub[:, :, 0] + 0.7152 * sub[:, :, 1] + 0.0722 * sub[:, :, 2]).astype(np.float64)
    col_prof = linear_detrend(luma.mean(axis=0))
    row_prof = linear_detrend(luma.mean(axis=1))
    col_std = float(np.std(col_prof))
    row_std = float(np.std(row_prof))
    v2h = col_std / max(row_std, 1e-12)

    spec = np.abs(np.fft.rfft(col_prof)) ** 2
    if spec.size > 1:
        ac = spec[1:]
        total = float(ac.sum())
        if total > 0.0:
            pk = int(np.argmax(ac)) + 1
            dom_period = float(col_prof.size) / float(pk)
            dom_ratio = float(ac[pk - 1] / total)
        else:
            dom_period, dom_ratio = 0.0, 0.0
    else:
        dom_period, dom_ratio = 0.0, 0.0

    return {
        "col_detrended_std": col_std,
        "row_detrended_std": row_std,
        "v2h": v2h,
        "dom_period_px": dom_period,
        "dom_energy_ratio": dom_ratio,
    }


def rgb_metrics(rgba: np.ndarray, ref_rgba: np.ndarray | None = None) -> dict:
    rgb = rgba[:, :, :3]
    d = {
        "min": float(np.nanmin(rgb)),
        "max": float(np.nanmax(rgb)),
        "mean": float(np.nanmean(rgb)),
        "std": float(np.nanstd(rgb)),
        "htv": float(np.mean(np.abs(rgb[:, 1:, :] - rgb[:, :-1, :]))),
        "nan": int(np.isnan(rgba).sum()),
        "inf": int(np.isinf(rgba).sum()),
    }
    if ref_rgba is not None:
        a = rgb.astype(np.float64)
        b = ref_rgba[:, :, :3].astype(np.float64)
        mse = float(np.mean((a - b) ** 2))
        d["psnr"] = 10.0 * math.log10(1.0 / mse) if mse > 0.0 else float("inf")
        af = a.ravel() - a.mean()
        bf = b.ravel() - b.mean()
        denom = math.sqrt(float(np.sum(af * af) * np.sum(bf * bf)))
        d["corr"] = float(np.sum(af * bf) / denom) if denom > 0.0 else 0.0
    return d


def save_png(rgb01: np.ndarray, path: Path) -> None:
    u8 = np.rint(np.clip(rgb01, 0.0, 1.0) * 255.0).astype(np.uint8)
    Image.fromarray(u8, mode="RGB").save(path)


def run_suite(
    name: str,
    input_dir: Path,
    w: int,
    h: int,
    ow: int,
    oh: int,
    golden_dir: Path | None = None,
    psnr_gate: float = 55.0,
) -> dict:
    out_dir = CACHE_DIR / name
    if out_dir.exists():
        shutil.rmtree(out_dir)

    env = os.environ.copy()
    TMP_DIR.mkdir(parents=True, exist_ok=True)
    env["TEMP"] = str(TMP_DIR)
    env["TMP"] = str(TMP_DIR)

    cmd = [
        str(NROFFLINE),
        str(BRIDGE_DLL),
        str(MANIFEST_DIR),
        str(input_dir),
        str(out_dir),
        str(w),
        str(h),
        str(ow),
        str(oh),
        "0",
    ]
    t0 = time.perf_counter()
    res = subprocess.run(cmd, env=env, capture_output=True, text=True, encoding="utf-8", errors="replace")
    elapsed_s = time.perf_counter() - t0
    combined_log = (res.stdout or "") + "\n" + (res.stderr or "")
    (out_dir / "runner_output.log").write_text(combined_log, encoding="utf-8")

    caps_line = ""
    for line in combined_log.splitlines():
        if "[nrvk] coopmat caps:" in line:
            caps_line = line.strip()
            break

    if res.returncode != 0:
        raise RuntimeError(f"{name} failed rc={res.returncode}\n{combined_log[-1500:]}")

    receipt = json.loads((out_dir / "receipt.json").read_text(encoding="utf-8"))
    status = json.loads((out_dir / "component_status.json").read_text(encoding="utf-8"))

    assert receipt["status"] == "MULTIRES_COMPONENT_SEVEN_FRAME_PASS", receipt
    assert receipt["finite_all"] is True
    assert receipt["reset_history_mode_return_bit_exact"] is True
    assert receipt["zero_residual_original_detail_bit_exact"] is True
    assert "dev=0x56a0 8x8x16=1 8x16x16=0" in caps_line, caps_line

    inp = np.fromfile(input_dir / "port_queue_backend_component_color.bin", dtype=np.float32).reshape(h, w, 4)
    frames = {
        idx: np.fromfile(out_dir / f"frame{idx}_out_fp32.bin", dtype=np.float32).reshape(h, w, 4)
        for idx in range(7)
    }

    assert np.array_equal(frames[2], frames[0]), f"{name}: frame2 != frame0"
    assert np.array_equal(frames[6], inp), f"{name}: frame6 != input"

    golden_psnr = None
    if golden_dir is not None:
        cand = golden_dir / name / "frame0_out_fp32.bin"
        if not cand.is_file():
            cand = golden_dir / "frame0_out_fp32.bin"
        if cand.is_file():
            g0 = np.fromfile(cand, dtype=np.float32).reshape(h, w, 4)
            gm = rgb_metrics(frames[0], g0)
            golden_psnr = gm["psnr"]
            assert golden_psnr >= psnr_gate, f"{name}: golden PSNR {golden_psnr:.2f}dB < gate {psnr_gate:.2f}dB"

    summary = {
        "name": name,
        "w": w,
        "h": h,
        "elapsed_s": elapsed_s,
        "caps_line": caps_line,
        "golden_psnr": golden_psnr,
        "receipt": receipt,
        "status": status,
        "frames": {},
    }
    for idx in (0, 1, 3):
        rm = rgb_metrics(frames[idx], inp)
        assert rm["nan"] == 0 and rm["inf"] == 0, f"{name} frame{idx} has non-finite values"
        sm_full = stripe_metrics(frames[idx], crop=0)
        sm_int = stripe_metrics(frames[idx], crop=16)
        summary["frames"][idx] = {"rgb": rm, "stripe_full": sm_full, "stripe_interior": sm_int}

    return summary


def main() -> None:
    parser = argparse.ArgumentParser(description="A770 hardware verification matrix (R6).")
    parser.add_argument(
        "--suite",
        choices=["all", "p2_320_switch", "p2_320_flat_gray", "p2_720p_checker", "p2_720p_flat_gray"],
        default="all",
        help="Suite to run (default: all)",
    )
    parser.add_argument("--golden", type=Path, default=None, help="Optional golden directory for PSNR gate check")
    parser.add_argument("--psnr-gate", type=float, default=55.0, help="Minimum Golden PSNR threshold in dB")
    parser.add_argument("--driver", type=str, default="", help="Optional driver tag recorded in output JSON")
    parser.add_argument("--device-id", type=str, default="0x56a0", help="Target GPU PCI device ID tag")
    parser.add_argument("--out", type=Path, default=CACHE_DIR / "p2_summary.json", help="Output JSON summary path")
    args = parser.parse_args()

    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    in_320_flat = CACHE_DIR / "inputs_320_flat"
    in_720_chk = CACHE_DIR / "inputs_720p_checker"
    in_720_flat = CACHE_DIR / "inputs_720p_flat"

    all_suites = [
        ("p2_320_switch", PREFLIGHT_DIR, 320, 320, 640, 640, None),
        ("p2_320_flat_gray", in_320_flat, 320, 320, 640, 640, (320, 320, "flat_gray_025")),
        ("p2_720p_checker", in_720_chk, 1280, 720, 1280, 720, (1280, 720, "checker")),
        ("p2_720p_flat_gray", in_720_flat, 1280, 720, 1280, 720, (1280, 720, "flat_gray_025")),
    ]
    selected = all_suites if args.suite == "all" else [s for s in all_suites if s[0] == args.suite]

    results = []
    ran_names = set()
    for name, in_dir, w, h, ow, oh, synth in selected:
        if synth is not None:
            write_synthetic_inputs(in_dir, synth[0], synth[1], synth[2])
        print(f"=== Running {name} ({w}x{h} -> {ow}x{oh}, switch_modes=true) ===")
        s = run_suite(name, in_dir, w, h, ow, oh, golden_dir=args.golden, psnr_gate=args.psnr_gate)
        s["environment"] = {"driver": args.driver, "device_id": args.device_id}
        results.append(s)
        ran_names.add(name)
        print(f"  PASS in {s['elapsed_s']:.2f}s | {s['caps_line']}")
        print(
            f"  status: processed={s['status'].get('processed_count')} "
            f"last_ms={s['status'].get('last_process_ms')} avg_ms={s['status'].get('avg_process_ms')} gpu_ms={s['status'].get('gpu_ms')}"
        )
        for idx in (0, 1, 3):
            f = s["frames"][idx]
            r = f["rgb"]
            sf = f["stripe_full"]
            si = f["stripe_interior"]
            print(
                f"  frame{idx}: min={r['min']:.5f} max={r['max']:.5f} mean={r['mean']:.5f} "
                f"psnr={r['psnr']:.2f}dB corr={r['corr']:.6f} htv={r['htv']:.5f} nan={r['nan']} | "
                f"int(colStd={si['col_detrended_std']:.6f}, rowStd={si['row_detrended_std']:.6f}, "
                f"v2h={si['v2h']:.2f}, domP={si['dom_period_px']:.1f}px@{si['dom_energy_ratio']:.2f}) | "
                f"full(colStd={sf['col_detrended_std']:.6f}, domP={sf['dom_period_px']:.1f}px@{sf['dom_energy_ratio']:.2f})"
            )

    if "p2_720p_checker" in ran_names:
        inp_chk = np.fromfile(in_720_chk / "port_queue_backend_component_color.bin", dtype=np.float32).reshape(720, 1280, 4)
        out_chk = CACHE_DIR / "p2_720p_checker"
        f0_chk = np.fromfile(out_chk / "frame0_out_fp32.bin", dtype=np.float32).reshape(720, 1280, 4)
        f1_chk = np.fromfile(out_chk / "frame1_out_fp32.bin", dtype=np.float32).reshape(720, 1280, 4)
        f3_chk = np.fromfile(out_chk / "frame3_out_fp32.bin", dtype=np.float32).reshape(720, 1280, 4)
        save_png(inp_chk[:, :, :3], out_chk / "input.png")
        save_png(f0_chk[:, :, :3], out_chk / "f0_native720.png")
        save_png(f1_chk[:, :, :3], out_chk / "f1_history720.png")
        save_png(f3_chk[:, :, :3], out_chk / "f3_multires360.png")

    if "p2_720p_flat_gray" in ran_names:
        out_flat = CACHE_DIR / "p2_720p_flat_gray"
        f0_flat = np.fromfile(out_flat / "frame0_out_fp32.bin", dtype=np.float32).reshape(720, 1280, 4)
        save_png(f0_flat[:, :, :3], out_flat / "f0_flat720.png")
        mean_rgb = np.mean(f0_flat[16:-16, 16:-16, :3], axis=(0, 1), keepdims=True)
        amp8 = 0.5 + 8.0 * (f0_flat[:, :, :3] - mean_rgb)
        save_png(amp8, out_flat / "f0_flat720_amp8x.png")

    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(results, indent=2), encoding="utf-8")
    print(f"Phase 2 verification COMPLETE -> {args.out}")


if __name__ == "__main__":
    main()
