"""Portable environment & toolchain path resolution for A770 build scripts (R4 + cleanup).

Resolution order for the Vulkan SDK:
  1. A770_SDK_ROOT
  2. VULKAN_SDK
  3. Common installation directories (D:/VulkanSDK/*, C:/VulkanSDK/*)
  4. <root>/tools/VulkanSDK/1.4.363.0

Resolution order for MSVC vcvars64.bat:
  1. A770_VCVARS
  2. VCVARS64
  3. Visual Studio 2022 BuildTools / Community / Professional / Enterprise
"""
from __future__ import annotations

import json
import os
import re
from pathlib import Path

SMALL_ROOT = Path(__file__).resolve().parent
BACKEND_ROOT = SMALL_ROOT.parent
SRC_ROOT = BACKEND_ROOT.parent
ROOT = SRC_ROOT.parent
DEFAULT_CONFIG_PATH = SMALL_ROOT / "build-config.json"

_ENV_RE = re.compile(r"\$\{([A-Za-z_][A-Za-z0-9_]*)(?::-([^}]*))?\}")


def _env(name: str) -> str:
    return os.environ.get(name, "").strip()


def _find_vulkan_sdk() -> Path:
    for candidate in (
        _env("A770_SDK_ROOT"),
        _env("VULKAN_SDK"),
        "D:/VulkanSDK/1.4.363.0",
        "C:/VulkanSDK/1.4.363.0",
        str(ROOT / "tools" / "VulkanSDK" / "1.4.363.0"),
    ):
        if candidate and (Path(candidate) / "Bin" / "glslangValidator.exe").is_file():
            return Path(candidate).resolve()
    return Path(_env("A770_SDK_ROOT") or _env("VULKAN_SDK") or "D:/VulkanSDK/1.4.363.0").resolve()


def _find_vcvars() -> Path:
    candidates = [_env("A770_VCVARS"), _env("VCVARS64")]
    for base in ("C:/Program Files (x86)/Microsoft Visual Studio/2022",
                 "C:/Program Files/Microsoft Visual Studio/2022"):
        for edition in ("BuildTools", "Community", "Professional", "Enterprise"):
            candidates.append(f"{base}/{edition}/VC/Auxiliary/Build/vcvars64.bat")
    for candidate in candidates:
        if candidate and Path(candidate).is_file():
            return Path(candidate).resolve()
    return Path(_env("A770_VCVARS") or candidates[-1]).resolve()


def _expand_expr(expr: str, placeholders: dict[str, str]) -> Path:
    if expr == "<auto>":
        return Path(".")

    def _sub_env(m: re.Match[str]) -> str:
        var_name = m.group(1)
        default_val = m.group(2) if m.group(2) is not None else ""
        val = os.environ.get(var_name, "").strip()
        return val if val else default_val

    expanded = _ENV_RE.sub(_sub_env, expr)
    for token, replacement in placeholders.items():
        expanded = expanded.replace(token, replacement)
    return Path(expanded).resolve()


def resolve_env(
    require_toolchain: bool = False,
    config_path: Path | None = None,
    model: str = "small",
) -> dict[str, Path]:
    """Load build-config.json and resolve toolchain, content, preflight, and temp paths."""
    cfg_path = config_path or DEFAULT_CONFIG_PATH
    cfg = json.loads(cfg_path.read_text(encoding="utf-8"))
    placeholders = {
        "<root>": str(ROOT),
        "<src>": str(SRC_ROOT),
        "<backend>": str(BACKEND_ROOT),
        "<small>": str(SMALL_ROOT),
        "<repo>": str(SRC_ROOT),
        "<work>": str(BACKEND_ROOT),
    }

    vulkan_sdk = (_find_vulkan_sdk() if cfg["vulkan_sdk"] == "${A770_SDK_ROOT:-<auto>}"
                  else _expand_expr(cfg["vulkan_sdk"], placeholders))
    vcvars = (_find_vcvars() if cfg["vcvars"] == "${A770_VCVARS:-<auto>}"
              else _expand_expr(cfg["vcvars"], placeholders))
    content_root = _expand_expr(cfg["content_root"], placeholders)
    preflight_dir = _expand_expr(cfg["preflight_dir"], placeholders)
    runtime_dir = _expand_expr(cfg.get("runtime_dir", "<root>/payload/nr-intel/" + model), placeholders)
    temp_dir = _expand_expr(cfg["temp_dir"], placeholders)

    glslang = vulkan_sdk / "Bin" / "glslangValidator.exe"
    spirv_val = vulkan_sdk / "Bin" / "spirv-val.exe"
    vk_include = vulkan_sdk / "Include"

    if require_toolchain:
        missing = []
        if not glslang.is_file():
            missing.append(f"glslangValidator.exe not found at {glslang} (set A770_SDK_ROOT / VULKAN_SDK)")
        if not spirv_val.is_file():
            missing.append(f"spirv-val.exe not found at {spirv_val} (set A770_SDK_ROOT / VULKAN_SDK)")
        if not vk_include.is_dir():
            missing.append(f"Vulkan Include dir not found at {vk_include} (Vulkan SDK headers required)")
        if not vcvars.is_file():
            missing.append(f"vcvars64.bat not found at {vcvars} (set A770_VCVARS)")
        if missing:
            raise RuntimeError("Missing build toolchain dependencies:\n  - " + "\n  - ".join(missing))

    return {
        "root": ROOT,
        "src_root": SRC_ROOT,
        "backend_root": BACKEND_ROOT,
        "repo_root": SRC_ROOT,
        "work_root": BACKEND_ROOT,
        "small_root": SMALL_ROOT,
        "vulkan_sdk": vulkan_sdk,
        "glslang": glslang,
        "spirv_val": spirv_val,
        "vk_include": vk_include,
        "vcvars": vcvars,
        "content_root": content_root,
        "preflight_dir": preflight_dir,
        "runtime_dir": runtime_dir,
        "temp_dir": temp_dir,
    }


def resolve_content(sha256: str, content_root: Path | None = None) -> Path:
    """Resolve a content-addressed blob by SHA-256 and fail clearly if absent."""
    root = content_root if content_root is not None else resolve_env()["content_root"]
    blob = root / sha256
    if not blob.is_file():
        raise FileNotFoundError(
            f"Missing content blob {blob}; set A770_CONTENT_ROOT to the directory holding <sha256> blobs."
        )
    return blob
