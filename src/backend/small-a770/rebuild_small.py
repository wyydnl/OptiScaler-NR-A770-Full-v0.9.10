"""Rebuild A770 Small SPVs, manifests, frozen identity, and nrvk_bridge.dll (R1 + O13 + R4)."""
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

from check_shader_contract import verify_shader_contract
from env_config import resolve_env

SMALL_ROOT = Path(__file__).resolve().parent
WORK_ROOT = SMALL_ROOT.parent

RUNTIME_DIR = SMALL_ROOT / "runtime"
MANIFEST_DIR = RUNTIME_DIR / "manifest"
SPV_DIR = RUNTIME_DIR / "assets/spv"
SRC_DIR = SMALL_ROOT / "src"
VULKAN_SRC = SRC_DIR / "source/source/vulkan"
BRIDGE_INC = SRC_DIR / "source/source/bridge/include"
GENERATED_DIR = SRC_DIR / "model/generated"
HISTORY_TOOL = SRC_DIR / "source/tools/history_variants.py"
A770_SHADERS_DIR = SMALL_ROOT / "a770_shaders"
BUILD_DIR = SMALL_ROOT / "build"
SHADER_SPEC_PATH = SMALL_ROOT / "shader-spec.json"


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


def ensure_orig_manifests() -> None:
    for name in ["port_network_runtime.txt", "port_network_manifest.json"]:
        orig = MANIFEST_DIR / f"{name}.orig"
        cur = MANIFEST_DIR / name
        if not orig.exists():
            shutil.copy2(cur, orig)


def load_shader_spec(spec_path: Path = SHADER_SPEC_PATH) -> dict:
    return json.loads(spec_path.read_text(encoding="utf-8"))


def build_all(use_overrides: bool = True, dry_run: bool = False) -> None:
    env_cfg = resolve_env(require_toolchain=not dry_run)
    glslang = env_cfg["glslang"]
    spirv_val = env_cfg["spirv_val"]
    vk_include = env_cfg["vk_include"]
    vcvars = env_cfg["vcvars"]
    temp_dir = env_cfg["temp_dir"]

    spec = load_shader_spec()
    overrides: dict = spec["shaders"] if use_overrides else {}
    contract_summary = verify_shader_contract(SHADER_SPEC_PATH, check_compiled_spv=False)

    if dry_run:
        print("=== rebuild_small --dry-run ===")
        print(f"Target       : {spec.get('target')} (max_slm={spec.get('max_slm_bytes')})")
        print(f"Contract     : PASS ({contract_summary['shader_count']} spec entries, {contract_summary['kernels_scanned']} kernels)")
        print(f"Vulkan SDK   : {env_cfg['vulkan_sdk']}")
        print(f"glslang      : {glslang} (exists={glslang.is_file()})")
        print(f"spirv-val    : {spirv_val} (exists={spirv_val.is_file()})")
        print(f"vcvars       : {vcvars} (exists={vcvars.is_file()})")
        print(f"temp_dir     : {temp_dir}")
        print(f"Overrides    : {len(overrides)} SPVs")
        print("Dry-run complete (no files modified).")
        return

    temp_dir.mkdir(parents=True, exist_ok=True)
    BUILD_DIR.mkdir(parents=True, exist_ok=True)
    ensure_orig_manifests()

    rt_text = (MANIFEST_DIR / "port_network_runtime.txt.orig").read_text(encoding="utf-8")
    mf_obj = json.loads((MANIFEST_DIR / "port_network_manifest.json.orig").read_text(encoding="utf-8"))

    frozen_orig_text = GENERATED_DIR / "port_network_bridge_backend_frozen.inc.orig"
    if not frozen_orig_text.exists():
        shutil.copy2(GENERATED_DIR / "port_network_bridge_backend_frozen.inc", frozen_orig_text)
    frozen_src = frozen_orig_text.read_text(encoding="utf-8")

    replaced_map: dict[str, str] = {}

    if overrides:
        for old_a770 in SPV_DIR.glob("*-a770.spv"):
            old_a770.unlink()

    for base_spv, spec_entry in overrides.items():
        comp_rel = spec_entry["comp"]
        inc_rel = spec_entry["include"]
        shmem_bytes = int(spec_entry["slm_bytes"])
        comp_path = A770_SHADERS_DIR / comp_rel
        inc_path = A770_SHADERS_DIR / inc_rel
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

    if overrides:
        post_contract = verify_shader_contract(SHADER_SPEC_PATH, check_compiled_spv=True)
        print(f"Post-compile SPV contract PASS: f20 checked ({post_contract['spv_checked']} file)")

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
        'static constexpr const char* kFrozenBuildId="intel-dlss5nr-small-next-a770";\n'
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
    print("Building nrvk_bridge.dll ...")
    run_checked(["cmd", "/c", str(build_bat)], env=env)
    print(f"Built OK: {out_dll} ({out_dll.stat().st_size} bytes)")


def main() -> None:
    parser = argparse.ArgumentParser(description="Rebuild A770 Small SPVs, manifests, and nrvk_bridge.dll.")
    parser.add_argument("--baseline", action="store_true", help="Build without A770 shader overrides")
    parser.add_argument("--dry-run", action="store_true", help="Validate config & contracts and print plan only")
    args = parser.parse_args()
    build_all(use_overrides=not args.baseline, dry_run=args.dry_run)


if __name__ == "__main__":
    main()
