#!/usr/bin/env python3
"""Prepare the offline HTML help inside the app bundle.

Safari refuses file:// pages access to parent/sibling directories. The source
`docs/help/` tree shares `docs/help/assets` and `docs/assets` via `../` and
`../../` links (fine on GitHub Pages). For the bundled copy we therefore put a
per-language asset directory next to each page and rewrite those links, and
turn repo-relative doc links into GitHub URLs (the app bundle has no repo).
The published `docs/help/**` sources stay untouched.
"""
from __future__ import annotations

import re
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "docs" / "help"
ASSETS = ROOT / "docs" / "assets"
REPO = "https://github.com/JohnWick6999/HIVEs-Harness/blob/main/"


def copy_assets(dest: Path) -> None:
    dest.mkdir(parents=True, exist_ok=True)
    shutil.copytree(ASSETS, dest, dirs_exist_ok=True)
    shutil.copytree(SRC / "assets", dest, dirs_exist_ok=True)


def rewrite(text: str, *, deep: bool) -> str:
    # Order matters: ../../assets first, then ../assets.
    text = text.replace("../../assets/", "assets/")
    text = text.replace("../assets/", "assets/")
    if deep:
        text = text.replace("../../../docs/", REPO + "docs/")
        text = text.replace("../../../README.en.md", REPO + "README.en.md")
        text = text.replace("../../../README.md", REPO + "README.md")
    return text


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: bundle_help.py <Help output dir>", file=sys.stderr)
        return 2
    out = Path(sys.argv[1])
    if out.exists():
        shutil.rmtree(out)
    out.mkdir(parents=True)

    # Top-level chooser + shared assets (Safari: same-dir/subdir only).
    shutil.copy2(SRC / "index.html", out / "index.html")
    copy_assets(out / "assets")
    (out / "index.html").write_text(rewrite((out / "index.html").read_text(encoding="utf-8"), deep=False), encoding="utf-8")

    for lang in ("en", "zh"):
        lang_dir = out / lang
        lang_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(SRC / lang / "index.html", lang_dir / "index.html")
        copy_assets(lang_dir / "assets")
        page = lang_dir / "index.html"
        page.write_text(rewrite(page.read_text(encoding="utf-8"), deep=True), encoding="utf-8")

        # Safari ignores/drops file:// fragments passed to NSWorkspace.open (and a
        # different child-directory redirect cannot reach its parent). Generate
        # same-directory tiny redirect pages per anchor: they navigate the browser
        # to index.html#<id>, which Safari honours and scrolls to the section.
        ids = [i for i in re.findall(r'id="([^"]+)"', page.read_text(encoding="utf-8"))
               if re.fullmatch(r"[a-z0-9-]+", i)]
        for anchor in sorted(set(ids)):
            target = f"index.html#{anchor}"
            (lang_dir / f"anchor-{anchor}.html").write_text(
                "<!doctype html><html><head><meta charset=\"utf-8\">"
                f"<meta http-equiv=\"refresh\" content=\"0; url={target}\">"
                f"<title>HIVE Help</title></head><body><script>location.replace(\"{target}\");</script>"
                "</body></html>",
                encoding="utf-8",
            )

    count = sum(1 for _ in out.rglob("*") if _.is_file())
    print(f"Help bundle prepared: {out} ({count} files, per-language assets for Safari file://)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
