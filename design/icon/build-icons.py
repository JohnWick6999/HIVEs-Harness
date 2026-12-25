#!/usr/bin/env python3
"""Regenerate the HIVE's Harness icon assets from the SVG sources.

Usage:
    python3 design/icon/build-icons.py

Requirements (macOS):
    * Google Chrome / Chromium (or set CHROME_BIN) — used headlessly only to
      rasterise the two SVG files with a transparent background.
    * Python 3 with Pillow and numpy — for the premultiplied LANCZOS downscale.
    * iconutil + sips — ship with macOS.

Outputs (next to this script):
    app-icon-1024.png, app-icon-256.png, brand-mark-512.png,
    AppIcon.iconset/ (10 standard PNGs), AppIcon.icns

The pipeline is deterministic; re-running overwrites the generated files.
icon-preview.png is the hand-composed presentation board and is not produced here.
"""
from __future__ import annotations

import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
SIZE = 1024

ICONSET = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]


def find_chrome() -> str:
    candidates = [
        os.environ.get("CHROME_BIN", ""),
        "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
        "/Applications/Chromium.app/Contents/MacOS/Chromium",
        "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge",
        "/Applications/Brave Browser.app/Contents/MacOS/Brave Browser",
    ]
    for candidate in candidates:
        if candidate and Path(candidate).is_file():
            return candidate
    sys.exit(
        "Chrome/Chromium not found. Install Google Chrome, or set CHROME_BIN to a "
        "Chromium-based browser binary, then re-run."
    )


def render_svg(chrome: str, svg: Path, png: Path) -> None:
    """Rasterise an SVG at 1024 x 1024 with transparent corners (headless Chrome)."""
    cmd = [
        chrome,
        "--headless=new",
        "--disable-gpu",
        "--hide-scrollbars",
        "--no-first-run",
        "--force-device-scale-factor=1",
        f"--window-size={SIZE},{SIZE}",
        f"--screenshot={png}",
        "--default-background-color=00000000",
        svg.resolve().as_uri(),
    ]
    subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    im = Image.open(png)
    if im.size != (SIZE, SIZE) or im.mode != "RGBA":
        sys.exit(f"Unexpected screenshot {png}: {im.size} {im.mode}")


def premul_resize(im: Image.Image, size: int) -> Image.Image:
    """Downscale RGBA with premultiplied alpha + LANCZOS (no edge colour fringing)."""
    if im.size == (size, size):
        return im.copy()
    arr = np.asarray(im.convert("RGBA"), dtype=np.float32) / 255.0
    rgb, alpha = arr[..., :3], arr[..., 3]
    prem = rgb * alpha[..., None]

    def resize(channel: np.ndarray) -> np.ndarray:
        f = Image.fromarray(channel.astype(np.float32), mode="F")
        return np.asarray(f.resize((size, size), Image.Resampling.LANCZOS), dtype=np.float32)

    prem_out = np.stack([resize(prem[..., c]) for c in range(3)], axis=-1)
    alpha_out = np.clip(resize(alpha), 0.0, 1.0)
    prem_out = np.clip(prem_out, 0.0, 1.0)
    rgb_out = np.where(
        alpha_out[..., None] > 1e-6,
        prem_out / np.maximum(alpha_out[..., None], 1e-6),
        0.0,
    )
    out = np.concatenate([np.clip(rgb_out, 0.0, 1.0), alpha_out[..., None]], axis=-1)
    return Image.fromarray((out * 255.0 + 0.5).astype(np.uint8), "RGBA")


def main() -> None:
    chrome = find_chrome()

    print("1/5  rendering app-icon.svg  →  app-icon-1024.png")
    render_svg(chrome, HERE / "app-icon.svg", HERE / "app-icon-1024.png")
    master = Image.open(HERE / "app-icon-1024.png").convert("RGBA")

    print("2/5  building AppIcon.iconset/  (premultiplied LANCZOS, 10 sizes)")
    iconset = HERE / "AppIcon.iconset"
    if iconset.exists():
        shutil.rmtree(iconset)
    iconset.mkdir()
    cache: dict[int, Image.Image] = {}
    for name, size in ICONSET:
        if size not in cache:
            cache[size] = premul_resize(master, size)
        cache[size].save(iconset / name, optimize=True)

    print("3/5  writing app-icon-256.png")
    cache[256].save(HERE / "app-icon-256.png", optimize=True)

    print("4/5  rendering brand-mark.svg  →  brand-mark-512.png")
    with tempfile.TemporaryDirectory(prefix="hive-brand-") as tmp:
        raw = Path(tmp) / "brand-mark-1024.png"
        render_svg(chrome, HERE / "brand-mark.svg", raw)
        premul_resize(Image.open(raw).convert("RGBA"), 512).save(
            HERE / "brand-mark-512.png", optimize=True
        )

    print("5/5  iconutil -c icns AppIcon.iconset -o AppIcon.icns")
    subprocess.run(
        ["iconutil", "-c", "icns", str(iconset), "-o", str(HERE / "AppIcon.icns")],
        check=True,
    )

    print("\nDone. Verifying the .icns round-trip with iconutil -c iconset ...")
    with tempfile.TemporaryDirectory(prefix="hive-verify-") as tmp:
        out = Path(tmp) / "verify.iconset"
        subprocess.run(["iconutil", "-c", "iconset", str(HERE / "AppIcon.icns"), "-o", str(out)], check=True)
        names = sorted(p.name for p in out.glob("*.png"))
        if names != sorted(n for n, _ in ICONSET):
            sys.exit(f"Round-trip size mismatch: {names}")
        for name, size in ICONSET:
            a = np.asarray(Image.open(iconset / name).convert("RGBA"))
            b = np.asarray(Image.open(out / name).convert("RGBA"))
            if a.shape != b.shape or not np.array_equal(a[..., 3], b[..., 3]):
                sys.exit(f"Round-trip alpha/size mismatch in {name}")
    print("OK — 10/10 sizes present, alpha channels identical after round-trip.")


if __name__ == "__main__":
    main()
