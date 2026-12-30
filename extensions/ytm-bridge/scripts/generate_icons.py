#!/usr/bin/env python3
"""Generate the round Chrome toolbar icons for Ulm for YouTube Music.

Chrome's toolbar is mostly round icons, so the extension uses a smooth bone
disc with the Ulm grille and vermilion dot instead of the app's squircle.
Everything is drawn at 1024 px and downsampled with Lanczos so edges stay
anti-aliased (no pixel-snapped dots). 16 px gets a simplified 3x2 grille so
it still reads at toolbar size on non-Retina screens.
"""
from pathlib import Path
from PIL import Image, ImageDraw

BONE = (235, 225, 217, 255)
INK = (56, 52, 49, 255)
VERM = (228, 60, 25, 255)
RIM = (192, 180, 168, 255)
S = 1024
OUT = Path(__file__).resolve().parent.parent / "icons"


def disc(cols, rows, dot_r, pitch, red_r, red_xy, grid_cy):
    im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    m = int(S * 0.02)
    rim = int(S * 0.025)
    d.ellipse([m, m, S - m, S - m], fill=RIM)
    d.ellipse([m + rim, m + rim, S - m - rim, S - m - rim], fill=BONE)
    x0 = S / 2 - (cols - 1) * pitch / 2
    y0 = grid_cy - (rows - 1) * pitch / 2
    for r in range(rows):
        for c in range(cols):
            cx, cy = x0 + c * pitch, y0 + r * pitch
            d.ellipse([cx - dot_r, cy - dot_r, cx + dot_r, cy + dot_r], fill=INK)
    rx, ry = red_xy
    d.ellipse([rx - red_r, ry - red_r, rx + red_r, ry + red_r], fill=VERM)
    return im


def main():
    OUT.mkdir(exist_ok=True)
    full = disc(4, 3, 52, 150, 72, (690, 282), 600)
    tiny = disc(3, 2, 92, 250, 100, (700, 290), 640)
    tiny.resize((16, 16), Image.LANCZOS).save(OUT / "icon-16.png")
    for s in (32, 48, 128):
        full.resize((s, s), Image.LANCZOS).save(OUT / f"icon-{s}.png")
    print(f"wrote icons to {OUT}")


if __name__ == "__main__":
    main()
