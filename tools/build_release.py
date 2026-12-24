"""Regenerate SHA-256 manifests and optionally package a release archive.

Usage:
    python tools/build_release.py
    python tools/build_release.py --archive dist/OptiScaler-NR-A770-v0.9.10.7z

PACKAGE-MANIFEST.json lists only the deployable payload files, with paths relative
to `payload/` and POSIX separators. This is the contract expected by
Install-A770-Small.ps1 and A770-Small-Manager.ps1.

RELEASE-MANIFEST.json lists every file in the project root, with paths relative
to the project root, for full distribution integrity verification.
"""
from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PAYLOAD = ROOT / "payload"
VERSION = "optiscaler-nr-a770-v0.9.10"
MANIFEST_NAMES = {"PACKAGE-MANIFEST.json", "RELEASE-MANIFEST.json"}


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def entry(path: Path, base: Path) -> dict:
    return {
        "path": path.relative_to(base).as_posix(),
        "size": path.stat().st_size,
        "sha256": sha256_file(path),
    }


def write_manifest(path: Path, data: dict) -> None:
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def regenerate() -> tuple[dict, dict]:
    now = dt.datetime.now(dt.timezone.utc).isoformat()

    payload_files = sorted((p for p in PAYLOAD.rglob("*") if p.is_file()),
                           key=lambda p: p.relative_to(PAYLOAD).as_posix())
    pkg = {
        "version": VERSION,
        "root": "payload",
        "generated_utc": now,
        "file_count": len(payload_files),
        "files": [entry(p, PAYLOAD) for p in payload_files],
    }
    write_manifest(ROOT / "PACKAGE-MANIFEST.json", pkg)

    all_files = sorted(
        (p for p in ROOT.rglob("*")
         if p.is_file() and p.name not in MANIFEST_NAMES
         and "__pycache__" not in p.parts and ".git" not in p.parts),
        key=lambda p: p.relative_to(ROOT).as_posix(),
    )
    rel = {
        "version": VERSION,
        "root": ".",
        "generated_utc": now,
        "file_count": len(all_files),
        "files": [entry(p, ROOT) for p in all_files],
    }
    write_manifest(ROOT / "RELEASE-MANIFEST.json", rel)
    return pkg, rel


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--archive", help="Optional 7z archive output path (requires 7z on PATH)")
    args = ap.parse_args()

    pkg, rel = regenerate()
    print(f"PACKAGE-MANIFEST.json: {pkg['file_count']} payload files (paths relative to payload/)")
    print(f"RELEASE-MANIFEST.json: {rel['file_count']} project files (paths relative to root)")

    if args.archive:
        from shutil import which
        sevenz = which("7z") or which("7za")
        if not sevenz:
            print("ERROR: 7z/7za not found on PATH; manifests were still regenerated.", file=sys.stderr)
            return 1
        archive = Path(args.archive)
        if not archive.is_absolute():
            archive = ROOT / archive
        archive.parent.mkdir(parents=True, exist_ok=True)
        cmd = [sevenz, "a", "-t7z", "-mx=7", str(archive)]
        cmd += [p.relative_to(ROOT).as_posix() for p in sorted(ROOT.iterdir())
                if p.name not in ("dist", "build")]
        subprocess.run(cmd, cwd=ROOT, check=True)
        print(f"Archive created: {archive}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
