"""Rebuild A770 Full (71-block) SPVs, manifests, frozen identity, and nrvk_bridge.dll."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

FULL_ROOT = Path(__file__).resolve().parent
WORK_ROOT = FULL_ROOT.parent
SMALL_ROOT = WORK_ROOT / "small-a770"
sys.path.insert(0, str(SMALL_ROOT))

from check_shader_contract import _scan_spirv_int_constants  # noqa: E402
from env_config import resolve_env  # noqa: E402

RUNTIME_DIR = FULL_ROOT / "runtime"
MANIFEST_DIR = RUNTIME_DIR / "manifest"
SPV_DIR = RUNTIME_DIR / "assets/spv"
SRC_DIR = FULL_ROOT / "src"
VULKAN_SRC = SRC_DIR / "source/source/vulkan"
BRIDGE_INC = SRC_DIR / "source/source/bridge/include"
GENERATED_DIR = SRC_DIR / "model/generated"
HISTORY_TOOL = SMALL_ROOT / "src/source/tools/history_variants.py"
A770_SHADERS_DIR = FULL_ROOT / "a770_shaders"
BUILD_DIR = FULL_ROOT / "build"
SHADER_SPEC_PATH = FULL_ROOT / "shader-spec.json"

_BANK_CONFLICT_RE = re.compile(r"^\s*#define\s+NR_(?:Q|K)\b[^\n]*\*\s*64u?\b", re.MULTILINE)


def sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def run_checked(cmd: list[str], env=None):
    res = subprocess.run(cmd, env=env, capture_output=True, text=True, encoding="utf-8", errors="replace")
    if res.returncode != 0:
        print("FAILED:", " ".join(str(x) for x in cmd))
        if res.stdout:
            print(res.stdout)
        if res.stderr:
            print(res.stderr)
        raise RuntimeError(f"Command exited {res.returncode}")
    return res


def verify_full_contract(spec: dict) -> None:
    max_slm = int(spec.get("max_slm_bytes", 32768))
    shaders: dict = spec["shaders"]
    errors: list[str] = []
    for base_spv, entry in shaders.items():
        slm = int(entry["slm_bytes"])
        if slm < 0 or slm > max_slm:
            errors.append(f"{base_spv}: slm_bytes={slm} > {max_slm}")
        comp_path = (A770_SHADERS_DIR / entry["comp"]).resolve()
        inc_path = (A770_SHADERS_DIR / entry["include"]).resolve()
        if not comp_path.is_file():
            errors.append(f"{base_spv}: missing {comp_path}")
            continue
        if not inc_path.is_dir():
            errors.append(f"{base_spv}: missing include {inc_path}")
        txt = comp_path.read_text(encoding="utf-8", errors="replace")
        if _BANK_CONFLICT_RE.search(txt):
            errors.append(f"{base_spv}: O13 bank conflict *64u")
    if errors:
        raise RuntimeError("Full shader contract FAILED:\n  - " + "\n  - ".join(errors))


def build_all() -> None:
    env_cfg = resolve_env(require_toolchain=True)
    glslang = env_cfg["glslang"]
    spirv_val = env_cfg["spirv_val"]
    vk_include = env_cfg["vk_include"]
    vcvars = env_cfg["vcvars"]
    temp_dir = env_cfg["temp_dir"]

    spec = json.loads(SHADER_SPEC_PATH.read_text(encoding="utf-8"))
    verify_full_contract(spec)
    overrides: dict = spec["shaders"]

    temp_dir.mkdir(parents=True, exist_ok=True)
    BUILD_DIR.mkdir(parents=True, exist_ok=True)

    rt_text = (MANIFEST_DIR / "port_network_runtime.txt.orig").read_text(encoding="utf-8")
    mf_obj = json.loads((MANIFEST_DIR / "port_network_manifest.json.orig").read_text(encoding="utf-8"))
    frozen_src = (GENERATED_DIR / "port_network_bridge_backend_frozen.inc.orig").read_text(encoding="utf-8")

    for old_a770 in SPV_DIR.glob("*-a770.spv"):
        old_a770.unlink()

    replaced_map: dict[str, str] = {}
    for base_spv, spec_entry in overrides.items():
        shmem_bytes = int(spec_entry["slm_bytes"])
        comp_path = (A770_SHADERS_DIR / spec_entry["comp"]).resolve()
        inc_path = (A770_SHADERS_DIR / spec_entry["include"]).resolve()
        tmp_spv = BUILD_DIR / f"{base_spv}.tmp.spv"
        run_checked([
            str(glslang), "-V", "--target-env", "vulkan1.3",
            f"-I{inc_path}", str(comp_path), "-o", str(tmp_spv),
        ])
        run_checked([str(spirv_val), "--target-env", "vulkan1.3", str(tmp_spv)])
        h = sha256_file(tmp_spv)
        stem = base_spv[:-4]
        new_spv_name = f"{h}__{stem}-a770.spv"
        dest_spv = SPV_DIR / new_spv_name
        shutil.copy2(tmp_spv, dest_spv)
        print(f"  [SPV] {base_spv} -> {new_spv_name} (shmem={shmem_bytes} B)")

        if spec_entry.get("f20_tail_constants"):
            counts = _scan_spirv_int_constants(dest_spv, (1280, 720))
            assert counts[1280] >= 2 and counts[720] >= 1, f"f20 constants check failed: {counts}"

        pat = re.compile(rf'([0-9a-f]{{64}}__{re.escape(base_spv)})')
        matches = set(pat.findall(rt_text))
        if not matches:
            raise RuntimeError(f"Could not find {base_spv} in port_network_runtime.txt")
        for old_name in matches:
            replaced_map[old_name] = new_spv_name

        def rewrite_pass(m):
            prefix, sg, _old_sh, rest = m.groups()
            return f'{prefix}"../assets/spv/{new_spv_name}" {sg} {shmem_bytes} {rest}'

        for old_name in matches:
            pass_re = re.compile(
                rf'^(PASS \d+ "[^"]+" )"[^"]*{re.escape(old_name)}" (\d+) (\d+) (.*)$',
                re.MULTILINE,
            )
            rt_text = pass_re.sub(rewrite_pass, rt_text)

        if "network_shaders" in mf_obj and base_spv in mf_obj["network_shaders"]:
            mf_obj["network_shaders"][base_spv] = {
                "bytes": dest_spv.stat().st_size,
                "sha256": h,
                "path": f"../assets/spv/{new_spv_name}",
            }

        history_variant = spec_entry.get("history_variant")
        if history_variant:
            hist_out = SPV_DIR / f"history-{history_variant}.spv"
            run_checked([sys.executable, str(HISTORY_TOOL), str(dest_spv), str(hist_out), history_variant])
            run_checked([str(spirv_val), "--target-env", "vulkan1.3", str(hist_out)])
            hh = sha256_file(hist_out)
            print(f"  [HIST] regenerated {hist_out.name} sha256={hh[:16]}...")
            if "production_history_shaders" in mf_obj and history_variant in mf_obj["production_history_shaders"]:
                mf_obj["production_history_shaders"][history_variant] = {
                    "bytes": hist_out.stat().st_size,
                    "sha256": hh,
                    "path": f"../assets/spv/{hist_out.name}",
                }

    rt_path = MANIFEST_DIR / "port_network_runtime.txt"
    mf_path = MANIFEST_DIR / "port_network_manifest.json"
    rt_path.write_text(rt_text, encoding="utf-8")
    mf_path.write_text(json.dumps(mf_obj, indent=2) + "\n", encoding="utf-8")

    new_mf_sha = sha256_file(mf_path)
    new_rt_sha = sha256_file(rt_path)

    frozen_lines = []
    entry_re = re.compile(r'^\{"([^"]+)","([0-9a-f]{64})"\},$')
    for line in frozen_src.splitlines():
        if line.startswith("static constexpr const char* frozen_manifest_sha="):
            frozen_lines.append(f'static constexpr const char* frozen_manifest_sha="{new_mf_sha}";')
            continue
        if line.startswith("static constexpr const char* frozen_runtime_sha="):
            frozen_lines.append(f'static constexpr const char* frozen_runtime_sha="{new_rt_sha}";')
            continue
        m = entry_re.match(line)
        if m:
            rel_p, _old_sha = m.groups()
            fname = Path(rel_p).name
            if fname in replaced_map:
                rel_p = f"../assets/spv/{replaced_map[fname]}"
            actual_sha = sha256_file(MANIFEST_DIR / rel_p)
            frozen_lines.append(f'{{"{rel_p}","{actual_sha}"}},')
        else:
            frozen_lines.append(line)

    (GENERATED_DIR / "port_network_bridge_backend_frozen.inc").write_text(
        "\n".join(frozen_lines) + "\n", encoding="utf-8"
    )
    (GENERATED_DIR / "nrvk_build_identity.inc").write_text(
        'static constexpr const char* kFrozenBuildId="intel-dlss5nr-full-next-a770";\n'
        f'static constexpr const char* kFrozenManifestSha="{new_mf_sha}";\n'
        f'static constexpr const char* kFrozenRuntimeSha="{new_rt_sha}";\n',
        encoding="utf-8",
    )

    env = os.environ.copy()
    env["TEMP"] = str(temp_dir)
    env["TMP"] = str(temp_dir)
    out_dll = RUNTIME_DIR / "nrvk_bridge.dll"
    exports = " ".join([
        "/EXPORT:NRVK_AttachToBridge",
        "/EXPORT:NRVK_Shutdown",
        "/EXPORT:NRVK_InteropSelfTestD3D12",
        "/EXPORT:NRVK_DiagSetState",
        "/EXPORT:NRVK_DiagGetLastCpuSubstage",
        "/EXPORT:NRVK_DiagHarvestRetired",
        "/EXPORT:NRVK_DiagGetRecords",
        "/EXPORT:NRVK_DiagGetDeviceInfo",
    ])
    cmd_str = (
        f'@echo off\r\n'
        f'chcp 65001 >nul\r\n'
        f'call "{vcvars}"\r\n'
        f'if errorlevel 1 exit /b 1\r\n'
        f'cl /nologo /std:c++17 /O2 /EHsc /utf-8 '
        f'/D_DISABLE_CONSTEXPR_MUTEX_CONSTRUCTOR /LD '
        f'/I"{vk_include}" /I"{BRIDGE_INC}" /I"{GENERATED_DIR}" /I"{VULKAN_SRC}" '
        f'"{VULKAN_SRC / "port_network_bridge_backend.cpp"}" '
        f'"{VULKAN_SRC / "nrb_vulkan_processor.cpp"}" '
        f'/Fo"{BUILD_DIR}\\\\" /Fe"{out_dll}" '
        f'/link bcrypt.lib d3d12.lib dxgi.lib {exports}\r\n'
    )
    build_bat = BUILD_DIR / "build_dll.cmd"
    build_bat.write_text(cmd_str, encoding="utf-8")
    print("Building Full nrvk_bridge.dll ...")
    run_checked(["cmd", "/c", str(build_bat)], env=env)
    print(f"Built OK: {out_dll} ({out_dll.stat().st_size} bytes)")


if __name__ == "__main__":
    build_all()
