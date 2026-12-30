#!/usr/bin/env python3
"""Chrome icons for Ulm for YouTube Music.

48 and 128 px are cropped from the master generator in design/icon/, so the
7×5 grille and vermilion at (766, 258) stay identical to the macOS app icon.
16 and 32 px are hand-drawn, pixel-aligned toolbar cuts.

Usage (from the repo root):
    python3 extensions/ytm-bridge/scripts/generate_icons.py
"""
from __future__ import annotations

import importlib.util
import os
import sys

import numpy as np
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
EXT = os.path.dirname(HERE)
ROOT = os.path.abspath(os.path.join(EXT, "..", ".."))
MASTER_PY = os.path.join(ROOT, "design", "icon", "generate_icons.py")
APP_ICON = os.path.join(ROOT, "macos", "Resources", "UlmIcon-1024.png")
OUT = os.path.join(EXT, "icons")
PROOF = os.path.join(ROOT, "docs", "renders", "extension-icons.png")

BONE = (235, 225, 217, 255)
INK = (56, 52, 49, 255)
VERM = (228, 60, 25, 255)
RIM = (192, 180, 168, 255)

BODY_ALPHA = 128
FRINGE_PX = 6


def load_master():
    spec = importlib.util.spec_from_file_location("ulm_icon_master", MASTER_PY)
    if spec is None or spec.loader is None:
        raise SystemExit(f"cannot load master generator: {MASTER_PY}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def chrome_padding(size: int) -> int:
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


def render_from_master(master: Image.Image, size: int) -> Image.Image:
    cropped = squircle_crop(master)
    pad = chrome_padding(size)
    inner = size - 2 * pad
    fitted = cropped.resize((inner, inner), Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    canvas.paste(fitted, (pad, pad), fitted)
    return canvas


def put(im, x, y, color):
    if 0 <= x < im.size[0] and 0 <= y < im.size[1]:
        im.putpixel((x, y), color)


def fill_rect(im, x0, y0, x1, y1, color):
    for y in range(y0, y1 + 1):
        for x in range(x0, x1 + 1):
            put(im, x, y, color)


def in_round_rect(x, y, x0, y0, x1, y1, radius):
    if x < x0 or x > x1 or y < y0 or y > y1:
        return False
    cx = x0 + radius if x < x0 + radius else x1 - radius if x > x1 - radius else x
    cy = y0 + radius if y < y0 + radius else y1 - radius if y > y1 - radius else y
    if cx == x and cy == y:
        return True
    return (x - cx) ** 2 + (y - cy) ** 2 <= radius ** 2


def draw_plate(im, size, inset, radius):
    x0 = y0 = inset
    x1 = y1 = size - inset - 1
    for y in range(size):
        for x in range(size):
            if in_round_rect(x, y, x0, y0, x1, y1, radius):
                edge = not in_round_rect(x, y, x0 + 1, y0 + 1, x1 - 1, y1 - 1, max(0, radius - 1))
                put(im, x, y, RIM if edge else BONE)


def draw_dot_block(im, x, y, side, color):
    fill_rect(im, x, y, x + side - 1, y + side - 1, color)


def draw_disc(im, cx, cy, radius, color):
    r2 = radius * radius
    for y in range(cy - radius, cy + radius + 1):
        for x in range(cx - radius, cx + radius + 1):
            if (x - cx) ** 2 + (y - cy) ** 2 <= r2:
                put(im, x, y, color)


def render_16() -> Image.Image:
    """16 px toolbar cut: 3×3 grille, 2 px dots, 2×2 vermilion."""
    im = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
    draw_plate(im, 16, inset=1, radius=3)
    fill_rect(im, 11, 3, 12, 4, VERM)
    for y in (6, 9, 12):
        for x in (3, 6, 9):
            draw_dot_block(im, x, y, 2, INK)
    return im


def render_32() -> Image.Image:
    """32 px toolbar cut: 4×3 grille, 3 px dots, 5 px vermilion."""
    im = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
    draw_plate(im, 32, inset=2, radius=6)
    # 5 px disc, pixel-aligned.
    fill_rect(im, 22, 6, 24, 6, VERM)
    fill_rect(im, 21, 7, 25, 9, VERM)
    fill_rect(im, 22, 10, 24, 10, VERM)
    for y in (14, 19, 24):
        for x in (7, 12, 17, 22):
            draw_dot_block(im, x, y, 3, INK)
    return im


def render_48() -> Image.Image:
    """48 px cut: 7×5 grille with 3 px dots so the store icon stays crisp."""
    im = Image.new("RGBA", (48, 48), (0, 0, 0, 0))
    draw_plate(im, 48, inset=3, radius=9)
    fill_rect(im, 34, 8, 38, 8, VERM)
    fill_rect(im, 33, 9, 39, 13, VERM)
    fill_rect(im, 34, 14, 38, 14, VERM)
    for y in (18, 23, 28, 33, 38):
        for x in (7, 12, 17, 22, 27, 32, 37):
            draw_dot_block(im, x, y, 3, INK)
    return im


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


def count_ink_dots(im: Image.Image) -> int:
    a = np.array(im.convert("RGBA"))
    rgb = a[..., :3].astype(int)
    dark = (a[..., 3] > 128) & (rgb[..., 0] < 90) & (rgb[..., 1] < 90) & (rgb[..., 2] < 90)
    h, w = dark.shape
    seen = np.zeros_like(dark, dtype=bool)
    count = 0
    for y in range(h):
        for x in range(w):
            if not dark[y, x] or seen[y, x]:
                continue
            stack = [(y, x)]
            seen[y, x] = True
            n = 0
            while stack:
                cy, cx = stack.pop()
                n += 1
                for dy in (-1, 0, 1):
                    for dx in (-1, 0, 1):
                        ny, nx = cy + dy, cx + dx
                        if 0 <= ny < h and 0 <= nx < w and dark[ny, nx] and not seen[ny, nx]:
                            seen[ny, nx] = True
                            stack.append((ny, nx))
            if n >= 3:
                count += 1
    return count


def write_proof(icons: dict[int, Image.Image], master: Image.Image) -> None:
    sizes = (16, 32, 48, 128)
    pad = 32
    sheet_w = 1120
    sheet_h = 1480
    sheet = Image.new("RGB", (sheet_w, sheet_h), (24, 26, 31))
    draw = ImageDraw.Draw(sheet)
    ink = (236, 232, 226)
    muted = (164, 160, 154)
    draw.text((pad, 20), "Ulm for YouTube Music — toolbar icons", fill=ink)
    draw.text(
        (pad, 42),
        "128 px is cropped from the design/icon master. 16, 32, and 48 are pixel-aligned cuts.",
        fill=muted,
    )

    chrome_128 = icons[128]
    mac_crop = squircle_crop(master).resize((112, 112), Image.Resampling.LANCZOS)
    mac_128 = Image.new("RGBA", (128, 128), (0, 0, 0, 0))
    mac_128.paste(mac_crop, (8, 8), mac_crop)
    mac_2x = mac_128.resize((256, 256), Image.Resampling.NEAREST)
    chrome_2x = chrome_128.resize((256, 256), Image.Resampling.NEAREST)
    sheet.paste(mac_2x, (pad, 76), mac_2x)
    sheet.paste(chrome_2x, (pad + 288, 76), chrome_2x)
    draw.text((pad, 340), "macOS app icon, same crop", fill=muted)
    draw.text((pad + 288, 340), "Chrome 128", fill=muted)

    row_y = 380
    for size in sizes:
        icon = icons[size]
        retina = icon.resize((size * 2, size * 2), Image.Resampling.NEAREST)
        zoom = max(2, 192 // size)
        zoom_1x = icon.resize((size * zoom, size * zoom), Image.Resampling.NEAREST)
        zoom_2x = retina.resize((size * zoom // 2 * 2, size * zoom // 2 * 2), Image.Resampling.NEAREST)
        if zoom_2x.width != zoom_1x.width:
            zoom_2x = retina.resize((zoom_1x.width, zoom_1x.height), Image.Resampling.NEAREST)
        draw.text((pad, row_y), f"{size} px", fill=ink)
        one_x = pad + 72
        two_x = one_x + size + 28
        draw.text((one_x, row_y), "1×", fill=muted)
        sheet.paste(icon, (one_x, row_y + 20), icon)
        draw.text((two_x, row_y), "2×", fill=muted)
        sheet.paste(retina, (two_x, row_y + 20), retina)
        zoom_x = two_x + retina.width + 36
        sheet.paste(zoom_1x, (zoom_x, row_y + 8), zoom_1x)
        sheet.paste(zoom_2x, (zoom_x + zoom_1x.width + 24, row_y + 8), zoom_2x)
        row_y += max(zoom_1x.height, retina.height + 20) + 36

    os.makedirs(os.path.dirname(PROOF), exist_ok=True)
    sheet.save(PROOF, "PNG")
    print("wrote", PROOF, sheet.size)


def main() -> None:
    master_mod = load_master()
    master = master_mod.render(False)
    app = Image.open(APP_ICON).convert("RGBA")
    if np.array(master).tolist() != np.array(app).tolist():
        # Allow a regenerated master that still matches the committed app icon.
        delta = np.abs(np.array(master).astype(int) - np.array(app).astype(int)).max()
        if delta:
            print(f"warning: generated master differs from app icon by {delta}", file=sys.stderr)

    os.makedirs(OUT, exist_ok=True)
    icons = {
        16: render_16(),
        32: render_32(),
        48: render_48(),
        128: render_from_master(master, 128),
    }
    for size, icon in icons.items():
        dest = os.path.join(OUT, f"icon-{size}.png")
        icon.save(dest, "PNG")
        print(f"wrote {dest} bounds={measure(icon)} dots={count_ink_dots(icon)}")

    if count_ink_dots(icons[128]) != 35:
        raise SystemExit("128 px icon must keep the 7×5 grille")
    if count_ink_dots(icons[16]) != 9:
        raise SystemExit("16 px icon must keep a 3×3 grille")
    if count_ink_dots(icons[32]) != 12:
        raise SystemExit("32 px icon must keep a 4×3 grille")
    if count_ink_dots(icons[48]) != 35:
        raise SystemExit("48 px icon must keep the 7×5 grille")

    write_proof(icons, master)


if __name__ == "__main__":
    main()
