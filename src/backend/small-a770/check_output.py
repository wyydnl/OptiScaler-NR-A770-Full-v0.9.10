"""Quantitative and visual verification for Intel Arc A770 Small network outputs (R4 + R6)."""
from __future__ import annotations

import argparse
import math
from pathlib import Path

import numpy as np
from PIL import Image

from env_config import resolve_env

ROOT = Path(__file__).resolve().parents[1]
PREFLIGHT = resolve_env()["preflight_dir"]
BASELINE_DIR = ROOT / "cache" / "baseline_small_320"
M1_DIR = ROOT / "cache" / "m1_small_320"


def load_rgba(path: Path, w: int = 320, h: int = 320) -> np.ndarray:
    arr = np.fromfile(path, dtype=np.float32)
    expected = w * h * 4
    if arr.size != expected:
        raise ValueError(f"{path}: expected {expected} floats, got {arr.size}")
    return arr.reshape(h, w, 4)


def stats(name: str, rgba: np.ndarray) -> dict:
    rgb = rgba[:, :, :3]
    return {
        "name": name,
        "min": float(np.nanmin(rgb)),
        "max": float(np.nanmax(rgb)),
        "mean": float(np.nanmean(rgb)),
        "std": float(np.nanstd(rgb)),
        "nan": int(np.isnan(rgba).sum()),
        "inf": int(np.isinf(rgba).sum()),
        "htv": float(np.mean(np.abs(rgb[:, 1:, :] - rgb[:, :-1, :]))),
    }


def metrics_vs_ref(img_rgba: np.ndarray, ref_rgba: np.ndarray) -> dict:
    a = img_rgba[:, :, :3].astype(np.float64)
    b = ref_rgba[:, :, :3].astype(np.float64)
    diff = np.abs(a - b)
    mse = float(np.mean((a - b) ** 2))
    psnr = 10.0 * math.log10(1.0 / mse) if mse > 0.0 else float("inf")
    af = a.ravel() - a.mean()
    bf = b.ravel() - b.mean()
    denom = math.sqrt(float(np.sum(af * af) * np.sum(bf * bf)))
    corr = float(np.sum(af * bf) / denom) if denom > 0.0 else 0.0
    mae = float(np.mean(diff))
    max_abs = float(np.max(diff))
    return {"psnr": psnr, "corr": corr, "mae": mae, "max_abs": max_abs}


def save_png(rgba: np.ndarray, out_path: Path) -> None:
    rgb = np.clip(rgba[:, :, :3], 0.0, 1.0)
    u8 = np.rint(rgb * 255.0).astype(np.uint8)
    Image.fromarray(u8, mode="RGB").save(out_path)


def main() -> None:
    parser = argparse.ArgumentParser(description="Verify A770 NR fp32 frame outputs.")
    parser.add_argument("--precision", choices=["fp16", "int8", "bf16"], default="fp16")
    parser.add_argument("--psnr-gate", type=float, default=55.0)
    parser.add_argument("--max-abs-gate", type=float, default=0.000360)
    parser.add_argument("--ref", type=Path, default=None, help="Reference frame fp32 bin")
    parser.add_argument("--test", type=Path, default=None, help="Test frame fp32 bin")
    parser.add_argument("--w", type=int, default=320)
    parser.add_argument("--h", type=int, default=320)
    args = parser.parse_args()

    if args.ref is not None and args.test is not None:
        ref_arr = load_rgba(args.ref, args.w, args.h)
        tst_arr = load_rgba(args.test, args.w, args.h)
        s = stats("test", tst_arr)
        m = metrics_vs_ref(tst_arr, ref_arr)
        print(
            f"compare ({args.precision}) | psnr={m['psnr']:.2f}dB max_abs={m['max_abs']:.6f} "
            f"mae={m['mae']:.6f} corr={m['corr']:.6f} nan={s['nan']} inf={s['inf']}"
        )
        assert s["nan"] == 0 and s["inf"] == 0, "Non-finite output detected"
        assert m["psnr"] >= args.psnr_gate, f"PSNR {m['psnr']:.2f}dB < gate {args.psnr_gate:.2f}dB"
        if args.precision == "fp16":
            assert m["max_abs"] <= args.max_abs_gate, f"max_abs {m['max_abs']:.6f} > gate {args.max_abs_gate:.6f}"
        print("Check PASS.")
        return

    inp = load_rgba(PREFLIGHT / "port_queue_backend_component_color.bin", args.w, args.h)
    brk = load_rgba(BASELINE_DIR / "frame0_out_fp32.bin", args.w, args.h)
    f0 = load_rgba(M1_DIR / "frame0_out_fp32.bin", args.w, args.h)
    f1 = load_rgba(M1_DIR / "frame1_out_fp32.bin", args.w, args.h)

    save_png(inp, M1_DIR / "input.png")
    save_png(brk, M1_DIR / "before_broken.png")
    save_png(f0, M1_DIR / "after_m1_f0.png")
    save_png(f1, M1_DIR / "after_m1_f1.png")

    items = [
        ("input", inp, None),
        ("before_broken", brk, metrics_vs_ref(brk, inp)),
        ("after_m1_f0", f0, metrics_vs_ref(f0, inp)),
        ("after_m1_f1", f1, metrics_vs_ref(f1, inp)),
    ]

    for name, arr, cmp_ref in items:
        s = stats(name, arr)
        line = (
            f"{name:14s} | min={s['min']:.6f} max={s['max']:.6f} "
            f"mean={s['mean']:.6f} std={s['std']:.6f} htv={s['htv']:.6f} "
            f"nan={s['nan']} inf={s['inf']}"
        )
        if cmp_ref is not None:
            line += f" | psnr={cmp_ref['psnr']:.2f}dB corr={cmp_ref['corr']:.6f} mae={cmp_ref['mae']:.6f}"
        print(line)


if __name__ == "__main__":
    main()
