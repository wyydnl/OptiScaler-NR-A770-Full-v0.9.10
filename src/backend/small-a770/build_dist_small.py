"""Assemble deployable Intel Arc A770 Small package under a770-work/dist-small-a770."""
from __future__ import annotations

import hashlib
import json
import os
import re
import shutil
from pathlib import Path

from env_config import resolve_content, resolve_env

SMALL_ROOT = Path(__file__).resolve().parent
WORK_ROOT = SMALL_ROOT.parent
REPO_ROOT = WORK_ROOT.parent

BUNDLE_JSON = REPO_ROOT / "BUNDLE.json"
RUNTIME_DIR = SMALL_ROOT / "runtime"
FROZEN_INC = SMALL_ROOT / "src" / "model" / "generated" / "port_network_bridge_backend_frozen.inc"
FULL_ROOT = WORK_ROOT / "full-a770"
FULL_RUNTIME_DIR = FULL_ROOT / "runtime"
FULL_FROZEN_INC = FULL_ROOT / "src" / "model" / "generated" / "port_network_bridge_backend_frozen.inc"

VERIFIED_ENVIRONMENT = {
    "device_id": "0x56a0",
    "driver": "32.0.101.9175",
    "vulkan": "1.4.359",
    "coopmat": "8x8x16-sg32",
}

DIST_DIR = WORK_ROOT / "dist-small-a770"
PAYLOAD_DIR = DIST_DIR / "payload"
DIST_PREFLIGHT_DIR = DIST_DIR / "preflight"
HOST_OVERRIDE_DIR = WORK_ROOT / "host-build" / "out"

BRIDGE_SPVS = (
    "port_network_bridge_gather.spv",
    "port_network_bridge_scatter.spv",
    "port_network_bridge_scatter32.spv",
    "port_network_bridge_low_gather.spv",
    "port_network_bridge_low_scatter.spv",
    "port_network_bridge_low_scatter32.spv",
)

OPTISCALER_SUBDIR_FILES = frozenset({
    "libxess.dll",
    "libxess_dx11.dll",
    "libxess_fg.dll",
    "libxell.dll",
    "igxess.dll",
    "XeFX.dll",
    "XeFX_Loader.dll",
    "amd_fidelityfx_dx12.dll",
    "amd_fidelityfx_loader_dx12.dll",
    "amd_fidelityfx_upscaler_dx12.dll",
    "amd_fidelityfx_framegeneration_dx12.dll",
    "amd_fidelityfx_denoiser_dx12.dll",
    "dlssg_to_fsr3_amd_is_better.dll",
    "dxcompiler.dll",
    "dxil.dll",
    "nvngx_dlss.dll",
    "fakenvapi.dll",
    "fakenvapi.ini",
    "fsr-original.dll",
})

OPTISCALER_INI_A770 = (
    "[Upscalers]\r\n"
    "Dx12Upscaler=ffx\r\n"
    "[Libraries]\r\n"
    "OptiDllPath=OptiScaler\r\n"
    "XeSSPath=OptiScaler\\libxess.dll\r\n"
    "XeSSDx11Path=OptiScaler\\libxess_dx11.dll\r\n"
    "XeFGPath=OptiScaler\\libxess_fg.dll\r\n"
    "XeLLPath=OptiScaler\\libxell.dll\r\n"
    "FfxDx12Path=OptiScaler\\amd_fidelityfx_loader_dx12.dll\r\n"
    "FfxDx12SRPath=OptiScaler\\amd_fidelityfx_upscaler_dx12.dll\r\n"
    "FfxDx12FGPath=OptiScaler\\amd_fidelityfx_framegeneration_dx12.dll\r\n"
    "FfxDx12RRPath=OptiScaler\\amd_fidelityfx_denoiser_dx12.dll\r\n"
    "NvngxDlssPath=OptiScaler\\nvngx_dlss.dll\r\n"
    "NvapiPath=OptiScaler\\fakenvapi.dll\r\n"
    "[FSR]\r\n"
    "UpscalerIndex=auto\r\n"
    "[FrameGen]\r\n"
    "Enabled=auto\r\n"
    "FGInput=dlssg\r\n"
    "FGOutput=xefg\r\n"
    "[Spoofing]\r\n"
    "Dxgi=true\r\n"
    "StreamlineSpoofing=true\r\n"
    "SpoofedVendorId=0x10de\r\n"
    "SpoofedDeviceId=0x2684\r\n"
    "SpoofedGPUName=NVIDIA GeForce RTX 4090\r\n"
    "[DlssNr]\r\n"
    "Enabled=true\r\n"
    "RunBeforeSR=true\r\n"
    "NrBackend=intel\r\n"
    "IntelNetworkModel=1\r\n"
    "IntelInputHeight=540\r\n"
    "IntelStyle=0\r\n"
    "IntelTone=1\r\n"
    "IntelDisplayStrength=1\r\n"
    "IntelShadowHold=0.80\r\n"
    "IntelBilateralRecover=true\r\n"
    "IntelColourLimit=0.65\r\n"
    "IntelHdrProtect=0.50\r\n"
    "IntelHudFix=true\r\n"
    "IntelAutoExposure=1\r\n"
    "IntelFastPasses=1.50\r\n"
    "IntelFastPassesFine=1.00\r\n"
    "IntelFastPassesHaloLimit=0.75\r\n"
    "IntelFrameReuse=false\r\n"
    "[Menu]\r\n"
    "ShortcutKey=0x24\r\n"
    "ShowFps=true\r\n"
    "FpsOverlayPos=0\r\n"
    "FpsOverlayType=2\r\n"
    "[Plugins]\r\n"
    "LoadAsiPlugins=true\r\n"
    "[Log]\r\n"
    "LogToFile=true\r\n"
    "LogLevel=2\r\n"
    "LogFileName=OptiScaler.log\r\n"
)


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def link_or_copy(src: Path, dst: Path) -> None:
    dst.parent.mkdir(parents=True, exist_ok=True)
    if dst.exists():
        dst.unlink()
    try:
        os.link(src, dst)
    except OSError:
        shutil.copy2(src, dst)


def stage_nr_model(src_runtime: Path, frozen_inc: Path, dst_dir: Path, label: str) -> tuple[int, int, int]:
    (dst_dir / "manifest").mkdir(parents=True, exist_ok=True)
    (dst_dir / "assets" / "cold").mkdir(parents=True, exist_ok=True)
    (dst_dir / "assets" / "spv").mkdir(parents=True, exist_ok=True)

    shutil.copy2(src_runtime / "nrvk_bridge.dll", dst_dir / "nrvk_bridge.dll")
    for mf_name in ("port_network_manifest.json", "port_network_runtime.txt"):
        shutil.copy2(src_runtime / "manifest" / mf_name, dst_dir / "manifest" / mf_name)

    cold_count = 0
    for cold_file in sorted((src_runtime / "assets" / "cold").iterdir()):
        if cold_file.is_file():
            shutil.copy2(cold_file, dst_dir / "assets" / "cold" / cold_file.name)
            cold_count += 1

    rt_text = (src_runtime / "manifest" / "port_network_runtime.txt").read_text(encoding="utf-8")
    spv_names = set(re.findall(r'assets/spv/([^"\s]+\.spv)', rt_text))
    spv_names.update(("history-f01.spv", "history-f21.spv"))
    spv_names.update(BRIDGE_SPVS)

    frozen_txt = frozen_inc.read_text(encoding="utf-8")
    frozen_entries = re.findall(r'\{"([^"]+)","([0-9a-f]{64})"\}', frozen_txt)
    for rel_p, _sha in frozen_entries:
        if "/spv/" in rel_p:
            spv_names.add(Path(rel_p).name)

    spv_count = 0
    for name in sorted(spv_names):
        src_spv = src_runtime / "assets" / "spv" / name
        if not src_spv.exists():
            raise FileNotFoundError(f"[{label}] Missing required SPV: {src_spv}")
        shutil.copy2(src_spv, dst_dir / "assets" / "spv" / name)
        spv_count += 1

    mf_sha_expected = re.search(r'frozen_manifest_sha="([0-9a-f]{64})"', frozen_txt).group(1)
    rt_sha_expected = re.search(r'frozen_runtime_sha="([0-9a-f]{64})"', frozen_txt).group(1)
    assert sha256_file(dst_dir / "manifest" / "port_network_manifest.json") == mf_sha_expected, f"[{label}] manifest sha mismatch"
    assert sha256_file(dst_dir / "manifest" / "port_network_runtime.txt") == rt_sha_expected, f"[{label}] runtime sha mismatch"
    for rel_p, expected_sha in frozen_entries:
        p = (dst_dir / "manifest" / rel_p).resolve()
        assert p.exists(), f"[{label}] Missing frozen entry: {rel_p}"
        assert sha256_file(p) == expected_sha, f"[{label}] Frozen SHA mismatch: {rel_p}"

    return cold_count, spv_count, len(frozen_entries)


def main() -> None:
    env_cfg = resolve_env()
    content_dir = env_cfg["content_root"]
    preflight_dir = env_cfg["preflight_dir"]

    bundle = json.loads(BUNDLE_JSON.read_text(encoding="utf-8"))
    payload_entries = bundle["payload"]["files"]

    for d in (PAYLOAD_DIR, DIST_PREFLIGHT_DIR):
        if d.exists():
            shutil.rmtree(d)
        d.mkdir(parents=True, exist_ok=True)

    # 1. Copy all non-nr-intel host files from content/<sha256> except nrvk_bridge.dll & OptiScaler.ini
    host_count = 0
    for item in payload_entries:
        rel_payload = item["path"]
        if rel_payload.startswith("payload/nr-intel/"):
            continue
        if rel_payload in ("payload/nrvk_bridge.dll", "payload/OptiScaler.ini"):
            continue
        rel = rel_payload.removeprefix("payload/")
        custom_override = HOST_OVERRIDE_DIR / rel
        if rel in ("OptiScaler.dll", "nr_hdr_proxy.hlsl") and custom_override.exists():
            src = custom_override
            dst = (PAYLOAD_DIR / "OptiScaler" / rel) if rel in OPTISCALER_SUBDIR_FILES else (PAYLOAD_DIR / rel)
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dst)
        else:
            src = resolve_content(item["sha256"], content_dir)
            dst = (PAYLOAD_DIR / "OptiScaler" / rel) if rel in OPTISCALER_SUBDIR_FILES else (PAYLOAD_DIR / rel)
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dst)
            actual_sha = sha256_file(dst)
            if actual_sha != item["sha256"].lower():
                raise RuntimeError(f"SHA mismatch on {rel_payload}: {actual_sha} != {item['sha256']}")
        host_count += 1

    # 2. Write A770-tuned OptiScaler.ini (UTF-8 no BOM, CRLF)
    (PAYLOAD_DIR / "OptiScaler.ini").write_bytes(OPTISCALER_INI_A770.encode("utf-8"))

    # 3. Stage verified A770 Small runtime -> payload/nr-intel/small/ and payload/nrvk_bridge.dll
    small_dst = PAYLOAD_DIR / "nr-intel" / "small"
    cold_count, spv_count, frozen_small = stage_nr_model(RUNTIME_DIR, FROZEN_INC, small_dst, "small")
    shutil.copy2(RUNTIME_DIR / "nrvk_bridge.dll", PAYLOAD_DIR / "nrvk_bridge.dll")

    # 4. Stage verified A770 Full (71-block) runtime -> payload/nr-intel/full/
    full_dst = PAYLOAD_DIR / "nr-intel" / "full"
    full_cold, full_spv, frozen_full = stage_nr_model(FULL_RUNTIME_DIR, FULL_FROZEN_INC, full_dst, "full")

    # 5. Copy preflight tools and component inputs
    for p in sorted(preflight_dir.iterdir()):
        if p.is_file():
            shutil.copy2(p, DIST_PREFLIGHT_DIR / p.name)

    # 6. Generate PACKAGE-MANIFEST.json for all files under payload/
    manifest_files = []
    total_bytes = 0
    for p in sorted(PAYLOAD_DIR.rglob("*")):
        if p.is_file():
            rel = p.relative_to(PAYLOAD_DIR).as_posix()
            sz = p.stat().st_size
            total_bytes += sz
            manifest_files.append({
                "path": rel,
                "bytes": sz,
                "sha256": sha256_file(p).upper(),
            })

    pkg_manifest = {
        "version": "a770-flagship-v0.8",
        "target_gpu": "Intel Arc A770 (VEN_8086&DEV_56A0)",
        "model": "dual: full (71-block A770 native 8x8x16) + small (31-block A770 native 8x8x16)",
        "verified_environment": VERIFIED_ENVIRONMENT,
        "file_count": len(manifest_files),
        "total_bytes": total_bytes,
        "files": manifest_files,
    }
    (DIST_DIR / "PACKAGE-MANIFEST.json").write_text(json.dumps(pkg_manifest, indent=2) + "\n", encoding="utf-8")

    print(
        f"Built dist-small-a770 OK: host={host_count}, "
        f"small(cold={cold_count}, spv={spv_count}, frozen={frozen_small}), "
        f"full(cold={full_cold}, spv={full_spv}, frozen={frozen_full}), "
        f"total_payload_files={len(manifest_files)}"
    )


if __name__ == "__main__":
    main()
