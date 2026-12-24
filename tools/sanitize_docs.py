"""Strip image embeds, image-based tutorial references and stale absolute file://
links from carried-over documentation files. Text-only, no images retained.
"""
from __future__ import annotations

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DOCS = ROOT / "docs"

FILE_LINK_RE = re.compile(r"\[([^\]]+)\]\(file:///[^)]+\)")
IMG_MD_RE = re.compile(r"!\[[^\]]*\]\([^)]+\)")
IMG_HTML_RE = re.compile(r"<img\b[^>]*>", re.IGNORECASE)
IMAGE_NAME_RE = re.compile(r"`[^`]*\.(?:png|jpg|jpeg|gif|bmp|webp|ico|svg)`", re.IGNORECASE)
DROP_LINE_RE = re.compile(
    r"教程图|图文使用教程|图文教程|全彩 A4|高清教学图|高清带标注教学图|"
    r"页全彩|张高清|01~08 号图片|带图一步步教学|看图照点即可|"
    r"配套文件：|^  - OptiScaler-NR-A770-图文",
    re.IGNORECASE,
)


def sanitize(text: str) -> str:
    text = IMG_MD_RE.sub("", text)
    text = IMG_HTML_RE.sub("", text)
    text = FILE_LINK_RE.sub(lambda m: f"`{m.group(1)}`", text)
    lines = []
    for line in text.splitlines():
        if DROP_LINE_RE.search(line):
            continue
        lines.append(line)
    text = "\n".join(lines)
    text = IMAGE_NAME_RE.sub("测试输出图像", text)
    text = re.sub(r"\b[a-z0-9_-]+\.(?:png|jpg|jpeg|gif|bmp|webp|ico|svg)\b", "测试输出图像", text, flags=re.I)
    text = re.sub(r"\n{3,}", "\n\n", text)
    return text


def main() -> None:
    count = 0
    for p in sorted(DOCS.rglob("*")):
        if not p.is_file() or p.suffix.lower() not in (".md", ".txt", ".jsonl"):
            continue
        old = p.read_text(encoding="utf-8-sig", errors="replace")
        new = sanitize(old)
        if new != old:
            p.write_text(new, encoding="utf-8")
            count += 1
    print("sanitized files:", count)


if __name__ == "__main__":
    main()
