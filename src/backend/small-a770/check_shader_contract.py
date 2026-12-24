"""Build-time shader contract & bank-conflict checker for A770 Small (R1 + O13)."""
from __future__ import annotations

import argparse
import json
import re
import struct
from pathlib import Path

SMALL_ROOT = Path(__file__).resolve().parent
DEFAULT_SPEC_PATH = SMALL_ROOT / "shader-spec.json"
SHADERS_DIR = SMALL_ROOT / "a770_shaders"
SPV_DIR = SMALL_ROOT / "runtime" / "assets" / "spv"

_BANK_CONFLICT_RE = re.compile(r"^\s*#define\s+NR_(?:Q|K)\b[^\n]*\*\s*64u?\b", re.MULTILINE)
_SPIRV_MAGIC = 0x07230203
_OP_CONSTANT = 43


def _scan_spirv_int_constants(spv_path: Path, targets: tuple[int, ...]) -> dict[int, int]:
    """Parse SPIR-V instruction stream strictly by word count and count OpConstant 32-bit ints."""
    data = spv_path.read_bytes()
    if len(data) < 20 or len(data) % 4 != 0:
        raise ValueError(f"Invalid SPIR-V binary: {spv_path}")
    words = struct.unpack(f"<{len(data) // 4}I", data)
    if words[0] != _SPIRV_MAGIC:
        raise ValueError(f"Bad SPIR-V magic in {spv_path}: 0x{words[0]:08x}")

    counts = {t: 0 for t in targets}
    idx = 5  # Skip 5-word SPIR-V header
    n_words = len(words)
    while idx < n_words:
        insn = words[idx]
        word_count = insn >> 16
        opcode = insn & 0xFFFF
        if word_count <= 0 or idx + word_count > n_words:
            raise ValueError(f"Corrupt SPIR-V instruction at word {idx} in {spv_path}")
        if opcode == _OP_CONSTANT and word_count == 4:
            val = words[idx + 3]
            if val in counts:
                counts[val] += 1
        idx += word_count
    return counts


def verify_shader_contract(
    spec_path: Path | None = None,
    check_compiled_spv: bool = False,
) -> dict:
    """Validate shader-spec.json, source files, SLM budget, bank conflicts, and f20 constants."""
    path = spec_path or DEFAULT_SPEC_PATH
    spec = json.loads(path.read_text(encoding="utf-8"))
    max_slm = int(spec.get("max_slm_bytes", 32768))
    constants = spec.get("constants", {})
    f20_w = int(constants.get("f20_width", 1280))
    f20_h = int(constants.get("f20_height", 720))
    shaders: dict = spec["shaders"]

    errors: list[str] = []
    if not shaders:
        errors.append("shader-spec.json contains no shaders")

    for base_spv, entry in shaders.items():
        slm = int(entry["slm_bytes"])
        if slm < 0 or slm > max_slm:
            errors.append(f"{base_spv}: slm_bytes={slm} violates 0 <= slm <= {max_slm}")
        comp_path = SHADERS_DIR / entry["comp"]
        inc_path = SHADERS_DIR / entry["include"]
        if not comp_path.is_file():
            errors.append(f"{base_spv}: missing source {comp_path}")
            continue
        if not inc_path.is_dir():
            errors.append(f"{base_spv}: missing include dir {inc_path}")

        src_text = comp_path.read_text(encoding="utf-8", errors="replace")
        if slm == 0 and ("coopmat" in src_text or "GL_KHR_cooperative_matrix" in src_text):
            errors.append(f"{base_spv}: slm_bytes == 0 entry must not contain coopmat instructions")

        if entry.get("f20_tail_constants") or base_spv == "small-next-f20-plain.spv":
            if "coarse_W" not in src_text or "coarse_H" not in src_text:
                errors.append(f"{base_spv}: missing coarse_W/coarse_H tail contract symbols")
            if f"{f20_w}" not in src_text or f"{f20_h}" not in src_text:
                errors.append(f"{base_spv}: expected {f20_w}/{f20_h} tail dimensions in source")

    # O13: scan all shader kernels for legacy 16-way bank conflict stride (NR_Q/NR_K * 64u)
    kernel_files = sorted(SHADERS_DIR.glob("*/kernel.comp"))
    for kf in kernel_files:
        ktxt = kf.read_text(encoding="utf-8", errors="replace")
        if _BANK_CONFLICT_RE.search(ktxt):
            errors.append(f"O13 bank conflict violation in {kf}: NR_Q/NR_K uses stride * 64u instead of 32u")

    spv_checked = 0
    if check_compiled_spv:
        f20_spvs = sorted(SPV_DIR.glob("*__small-next-f20-plain-a770.spv"))
        if not f20_spvs:
            errors.append(f"Compiled f20 SPV not found under {SPV_DIR}")
        else:
            for f20_spv in f20_spvs:
                counts = _scan_spirv_int_constants(f20_spv, (f20_w, f20_h))
                spv_checked += 1
                if counts[f20_w] < 2 or counts[f20_h] < 1:
                    errors.append(
                        f"{f20_spv.name}: expected OpConstant {f20_w} >= 2 and {f20_h} >= 1, got {counts}"
                    )

    if errors:
        raise RuntimeError("Shader contract check FAILED:\n  - " + "\n  - ".join(errors))

    return {
        "shader_count": len(shaders),
        "max_slm_bytes": max_slm,
        "kernels_scanned": len(kernel_files),
        "spv_checked": spv_checked,
        "f20_constants": [f20_w, f20_h],
    }


def main() -> None:
    parser = argparse.ArgumentParser(description="Validate A770 shader spec & SLM/bank-conflict contracts.")
    parser.add_argument("--spec", type=Path, default=DEFAULT_SPEC_PATH, help="Path to shader-spec.json")
    parser.add_argument("--check-spv", action="store_true", help="Also verify compiled f20 SPIR-V OpConstants")
    args = parser.parse_args()
    summary = verify_shader_contract(args.spec, check_compiled_spv=args.check_spv)
    print(
        f"Shader contract PASS: shaders={summary['shader_count']}, "
        f"max_slm<={summary['max_slm_bytes']}, kernels_scanned={summary['kernels_scanned']}, "
        f"f20_constants={summary['f20_constants']}, spv_checked={summary['spv_checked']}"
    )


if __name__ == "__main__":
    main()
