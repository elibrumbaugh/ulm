#!/usr/bin/env python3
"""Chrome icons for Ulm for YouTube Music.

Crops the macOS squircle padding so the mark fills the Chrome canvas.
The 128 px icon keeps about 8 px of transparent margin around a 112 px cut.
16 and 32 px come from the heavier small master.

Usage (from the repo root):
    python3 extensions/ytm-bridge/scripts/generate_icons.py
"""
from __future__ import annotations

import os
import sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
EXT = os.path.dirname(HERE)
ROOT = os.path.abspath(os.path.join(EXT, "..", ".."))
MAIN = os.path.join(ROOT, "macos", "Resources", "UlmIcon-1024.png")
SMALL = os.path.join(ROOT, "design", "icon", "ulm-icon-small-1024.png")
OUT = os.path.join(EXT, "icons")

# Chrome store / toolbar sizes. 16 and 32 use the heavier grille.
SIZES = (
    (16, True),
    (32, True),
    (48, False),
    (128, False),
)

# Keep the anti-aliased squircle edge; drop the macOS drop shadow.
BODY_ALPHA = 128
FRINGE_PX = 6


def chrome_padding(size: int) -> int:
    """About 8 px on a 128 px canvas, scaled and kept on the integer grid."""
    return max(1, round(size * 8 / 128))


def squircle_crop(im: Image.Image) -> Image.Image:
    rgba = im.convert("RGBA")
    alpha = np.array(rgba)[..., 3]
    body = alpha >= BODY_ALPHA
    ys, xs = np.where(body)
    if len(xs) == 0:
        raise SystemExit("icon master has no opaque squircle")
    left = max(0, int(xs.min()) - FRINGE_PX)
    top = max(0, int(ys.min()) - FRINGE_PX)
    right = min(rgba.width, int(xs.max()) + 1 + FRINGE_PX)
    bottom = min(rgba.height, int(ys.max()) + 1 + FRINGE_PX)
    return rgba.crop((left, top, right, bottom))


def render_size(master: Image.Image, size: int) -> Image.Image:
    cropped = squircle_crop(master)
    pad = chrome_padding(size)
    inner = size - 2 * pad
    if inner < 1:
        raise SystemExit(f"padding {pad} leaves no room on {size}px canvas")
    fitted = cropped.resize((inner, inner), Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    canvas.paste(fitted, (pad, pad), fitted)
    return canvas


def measure(im: Image.Image) -> dict[str, int]:
    alpha = np.array(im.convert("RGBA"))[..., 3]
    ys, xs = np.where(alpha >= 16)
    return {
        "left": int(xs.min()),
        "top": int(ys.min()),
        "right": int(im.width - 1 - xs.max()),
        "bottom": int(im.height - 1 - ys.max()),
        "width": int(xs.max() - xs.min() + 1),
        "height": int(ys.max() - ys.min() + 1),
    }


def main() -> None:
    for path in (MAIN, SMALL):
        if not os.path.exists(path):
            raise SystemExit(f"missing icon master: {path}")
    os.makedirs(OUT, exist_ok=True)
    main_im = Image.open(MAIN)
    small_im = Image.open(SMALL)
    for size, use_small in SIZES:
        icon = render_size(small_im if use_small else main_im, size)
        dest = os.path.join(OUT, f"icon-{size}.png")
        icon.save(dest, "PNG")
        box = measure(icon)
        print(f"wrote {dest} pad={chrome_padding(size)} bounds={box}")
        if size == 128 and not (6 <= box["left"] <= 10 and 108 <= box["width"] <= 116):
            print("warning: 128 px icon is outside the 8 px / 112 px target", file=sys.stderr)


if __name__ == "__main__":
    main()
