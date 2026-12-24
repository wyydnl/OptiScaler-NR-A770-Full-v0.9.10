"""Comprehensive integrity and build-readiness verification for the cleaned project.

Checks:
  1. PACKAGE-MANIFEST.json (payload-relative POSIX paths) vs payload/ SHA-256
  2. RELEASE-MANIFEST.json vs project root SHA-256 (optional --full)
  3. All JSON files parse
  4. All Python sources pass ast.parse
  5. GLSL shaders compile & validate via tools/build_shaders.py --check-only
  6. Documentation contains no image embeds / image files / stale file:// links
  7. Attribution string is present in README.md and key docs

Usage:
    python tools/verify_project.py            # standard checks (fast)
    python tools/verify_project.py --full     # include full release manifest SHA-256
"""
from __future__ import annotations

import argparse
import ast
import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ATTRIBUTION = "该项目由安曦和布丁制作完成"
IMAGE_EXT = {".png", ".jpg", ".jpeg", ".gif", ".bmp", ".webp", ".ico", ".tif", ".tiff", ".svg", ".pdf"}


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def check_manifest(path: Path, base: Path, errors: list[str]) -> int:
    if not path.is_file():
        errors.append(f"missing manifest: {path}")
        return 0
    data = json.loads(path.read_text(encoding="utf-8"))
    count = 0
    for item in data["files"]:
        rel = item["path"].replace("\\", "/")
        p = base / rel
        if not p.is_file():
            errors.append(f"{path.name}: missing {rel}")
            continue
        if sha256_file(p) != item["sha256"].lower():
            errors.append(f"{path.name}: hash mismatch {rel}")
        if p.stat().st_size != item["size"]:
            errors.append(f"{path.name}: size mismatch {rel}")
        count += 1
    if data.get("file_count") != count:
        errors.append(f"{path.name}: file_count {data.get('file_count')} != {count}")
    return count


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--full", action="store_true", help="Also verify RELEASE-MANIFEST.json")
    args = ap.parse_args()

    errors: list[str] = []
    pkg_n = check_manifest(ROOT / "PACKAGE-MANIFEST.json", ROOT / "payload", errors)
    print(f"[1] PACKAGE-MANIFEST.json: {pkg_n} payload files verified")
    if args.full:
        rel_n = check_manifest(ROOT / "RELEASE-MANIFEST.json", ROOT, errors)
        print(f"[2] RELEASE-MANIFEST.json: {rel_n} project files verified")

    # JSON parse
    jn = 0
    for p in ROOT.rglob("*.json"):
        try:
            json.loads(p.read_text(encoding="utf-8-sig"))
            jn += 1
        except Exception as e:
            errors.append(f"JSON parse error {p}: {e}")
    print(f"[3] JSON parse: {jn} files OK")

    # Python syntax
    pn = 0
    for p in ROOT.rglob("*.py"):
        try:
            ast.parse(p.read_text(encoding="utf-8-sig"), filename=str(p))
            pn += 1
        except SyntaxError as e:
            errors.append(f"Python syntax error {p}:{e.lineno}: {e.msg}")
    print(f"[4] Python syntax: {pn} files OK")

    # Shader compilation
    r = subprocess.run([sys.executable, str(ROOT / "tools" / "build_shaders.py"), "--check-only"],
                       capture_output=True, text=True, encoding="utf-8", errors="replace")
    print("[5]", r.stdout.strip().replace("\n", " | "))
    if r.returncode != 0:
        errors.append(f"shader compilation failed: {r.stdout} {r.stderr}")

    # Docs: no images, no file:// links
    doc_n = 0
    for p in ROOT.rglob("*"):
        if not p.is_file() or p.suffix.lower() not in (".md", ".txt"):
            continue
        if "docs" not in p.parts and p.name != "README.md":
            continue
        text = p.read_text(encoding="utf-8-sig", errors="replace")
        doc_n += 1
        if (re.search(r"!\[[^\]]*\]\(", text)
                or re.search(r"<img\b", text, re.I)
                or re.search(r"\]\(file:///", text)):
            errors.append(f"image/stale link in doc: {p.relative_to(ROOT)}")
        if re.search(r"\.(png|jpg|jpeg|gif|bmp|webp|ico|svg)\b", text, re.I):
            errors.append(f"image filename reference in doc: {p.relative_to(ROOT)}")
    print(f"[6] Docs checked: {doc_n} files (no images / stale links)")

    # No image files anywhere
    imgs = [str(p.relative_to(ROOT)) for p in ROOT.rglob("*")
            if p.is_file() and p.suffix.lower() in IMAGE_EXT]
    if imgs:
        errors.append(f"image files present: {imgs[:10]}")
    print(f"[7] Image files in project: {len(imgs)}")

    # Attribution
    for rel in ("README.md", "CREDITS.md", "NOTICE", "docs/USER-GUIDE.md", "docs/CHANGELOG.md"):
        p = ROOT / rel
        if not p.is_file() or ATTRIBUTION not in p.read_text(encoding="utf-8-sig", errors="replace"):
            errors.append(f"attribution missing in {rel}")
    print(f"[8] Attribution '{ATTRIBUTION}' checked in key docs")

    # GPL-3.0 license & upstream attribution docs
    lic = ROOT / "LICENSE"
    if not lic.is_file() or "GNU GENERAL PUBLIC LICENSE" not in lic.read_text(encoding="utf-8-sig", errors="replace") or "Version 3" not in lic.read_text(encoding="utf-8-sig", errors="replace"):
        errors.append("LICENSE missing GPL-3.0 text")
    for rel in ("NOTICE", "docs/UPSTREAM-LICENSES.md"):
        if not (ROOT / rel).is_file():
            errors.append(f"missing {rel}")
    print("[9] GPL-3.0 LICENSE / NOTICE / UPSTREAM-LICENSES.md checked")

    if errors:
        print("\nFAILED:")
        for e in errors[:40]:
            print("  -", e)
        return 1
    print("\nALL CHECKS PASSED")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
