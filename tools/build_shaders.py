"""Compile and validate all A770 GLSL compute shaders with Vulkan SDK tools.

Usage:
    python tools/build_shaders.py                 # compile into build/spv/ and validate
    python tools/build_shaders.py --check-only    # compile to temp and validate, keep nothing
    python tools/build_shaders.py --out DIR       # custom output directory

Requires glslangValidator.exe and spirv-val.exe (Vulkan SDK). The SDK is located
automatically via A770_SDK_ROOT, VULKAN_SDK, or common install directories.
"""
from __future__ import annotations

import argparse
import hashlib
import os
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "src"
TARGET_ENV = "vulkan1.3"


def find_tool(binary: str) -> Path:
    candidates = []
    for var in ("A770_SDK_ROOT", "VULKAN_SDK"):
        if os.environ.get(var):
            candidates.append(Path(os.environ[var]) / "Bin" / binary)
    candidates += [
        Path("D:/VulkanSDK/1.4.363.0/Bin") / binary,
        Path("C:/VulkanSDK/1.4.363.0/Bin") / binary,
        ROOT / "tools" / "VulkanSDK" / "1.4.363.0" / "Bin" / binary,
    ]
    for c in candidates:
        if c.is_file():
            return c.resolve()
    return candidates[0]


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--check-only", action="store_true", help="Compile to a temporary directory only")
    ap.add_argument("--out", type=Path, default=ROOT / "build" / "spv", help="SPIR-V output directory")
    args = ap.parse_args()

    glslang = find_tool("glslangValidator.exe")
    spirv_val = find_tool("spirv-val.exe")
    if not glslang.is_file() or not spirv_val.is_file():
        print(f"ERROR: Vulkan SDK tools not found (glslang={glslang}, spirv-val={spirv_val})", file=sys.stderr)
        print("Install Vulkan SDK or set A770_SDK_ROOT.", file=sys.stderr)
        return 2

    shaders = sorted(p for p in SRC.rglob("*.comp"))
    if not shaders:
        print("ERROR: no .comp shaders found under src/", file=sys.stderr)
        return 2

    out_dir = args.out
    if not args.check_only:
        out_dir.mkdir(parents=True, exist_ok=True)

    ok = failed = 0
    failures: list[str] = []
    with tempfile.TemporaryDirectory() as tmp:
        for comp in shaders:
            out = (Path(tmp) / (str(comp.relative_to(SRC)).replace("\\", "_") + ".spv")
                   if args.check_only else out_dir / (comp.stem + "_" + hashlib.sha256(
                       str(comp.relative_to(SRC)).encode("utf-8")).hexdigest()[:10] + ".spv"))
            r = subprocess.run(
                [str(glslang), "-V", "--target-env", TARGET_ENV,
                 f"-I{comp.parent}", str(comp), "-o", str(out)],
                capture_output=True, text=True, encoding="utf-8", errors="replace",
            )
            if r.returncode != 0:
                failed += 1
                failures.append(f"{comp}: {r.stdout.strip()} {r.stderr.strip()}")
                continue
            v = subprocess.run(
                [str(spirv_val), "--target-env", TARGET_ENV, str(out)],
                capture_output=True, text=True, encoding="utf-8", errors="replace",
            )
            if v.returncode != 0:
                failed += 1
                failures.append(f"{comp}: {v.stdout.strip()} {v.stderr.strip()}")
            else:
                ok += 1

    print(f"Shader build: {ok} passed, {failed} failed (total {len(shaders)})")
    for f in failures:
        print("  FAIL:", f)
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
