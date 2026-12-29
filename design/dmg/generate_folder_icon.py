#!/usr/bin/env python3
"""Bone Applications folder icon for the Ulm DMG.

The folder matches the Ulm app icon's optical size, 7 px rim, and soft
shadow. The tab stays modest. The 'A' is a constructed geometric glyph in
the grille ink, with a stroke close to the grille dots' weight.

Outputs:
  design/dmg/Applications-1024.png
  design/dmg/Applications.icns
  docs/renders/macos/dmg-folder-icon.png
  docs/renders/macos/dmg-pair-64-128.png

Usage: python3 design/dmg/generate_folder_icon.py
"""
from __future__ import annotations

import os
import shutil
import struct
import subprocess

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
APP_ICON = os.path.join(ROOT, "macos", "Resources", "UlmIcon-1024.png")
PNG_OUT = os.path.join(HERE, "Applications-1024.png")
ICNS_OUT = os.path.join(HERE, "Applications.icns")
PREVIEW_OUT = os.path.join(ROOT, "docs", "renders", "macos", "dmg-folder-icon.png")
PAIR_OUT = os.path.join(ROOT, "docs", "renders", "macos", "dmg-pair-64-128.png")

BONE = (235, 225, 217)
FIELD = (222, 212, 202)
INK = (56, 52, 49)
RIM = (192, 180, 168)
RIM_W = 7
SIZE = 1024
SS = 4

# Match the app squircle's opaque bounds at 1024.
BODY_MIN = 101
BODY_MAX = 923
TAB_H = 52
TAB_W = 228
A_STROKE = 40
A_HEIGHT = 248
A_WIDTH = 208

FONT_CANDIDATES = [
    "/System/Library/Fonts/SFNS.ttf",
    "/System/Library/Fonts/Helvetica.ttc",
    "/System/Library/Fonts/Supplemental/Arial.ttf",
    "/usr/share/fonts/truetype/macos/Inter-Medium.ttf",
    "/usr/share/fonts/truetype/macos/Inter-Regular.ttf",
    "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf",
    "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
]

ICONSET = [
    ("icon_16x16.png", 16, b"icp4"),
    ("icon_16x16@2x.png", 32, b"ic11"),
    ("icon_32x32.png", 32, b"icp5"),
    ("icon_32x32@2x.png", 64, b"ic12"),
    ("icon_128x128.png", 128, b"ic07"),
    ("icon_128x128@2x.png", 256, b"ic13"),
    ("icon_256x256.png", 256, b"ic08"),
    ("icon_256x256@2x.png", 512, b"ic14"),
    ("icon_512x512.png", 512, b"ic09"),
    ("icon_512x512@2x.png", 1024, b"ic10"),
]


def load_font(size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    for path in FONT_CANDIDATES:
        if os.path.exists(path):
            try:
                return ImageFont.truetype(path, size)
            except OSError:
                continue
    return ImageFont.load_default()


def folder_mask() -> Image.Image:
    """Folder silhouette whose bounding height matches the app squircle."""
    s = SIZE * SS
    mask = Image.new("L", (s, s), 0)
    draw = ImageDraw.Draw(mask)
    left = BODY_MIN * SS
    right = BODY_MAX * SS
    top = BODY_MIN * SS
    bottom = BODY_MAX * SS
    body_top = top + TAB_H * SS
    draw.rounded_rectangle(
        [left, top, left + TAB_W * SS, body_top + 48 * SS],
        radius=20 * SS,
        fill=255,
    )
    draw.rounded_rectangle(
        [left, body_top, right, bottom],
        radius=56 * SS,
        fill=255,
    )
    return mask.resize((SIZE, SIZE), Image.Resampling.LANCZOS)


def apply_rim(rgb: Image.Image, mask: Image.Image) -> Image.Image:
    body = (np.array(mask) >= 250).astype(np.uint8) * 255
    k = RIM_W * 2 + 1
    inner = np.array(Image.fromarray(body).filter(ImageFilter.MinFilter(k))).astype(np.float32) / 255.0
    inner = np.array(
        Image.fromarray((inner * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(2.0))
    ).astype(np.float32) / 255.0
    arr = np.array(rgb).astype(np.float32)
    t = (1.0 - inner)[..., None] * 0.85
    arr = arr * (1 - t) + np.array(RIM, dtype=np.float32) * t
    return Image.fromarray(arr.clip(0, 255).astype(np.uint8), "RGB")


def shadow_from_mask(mask: Image.Image) -> Image.Image:
    """Soft contact shadow matched to the app icon's quiet halo."""
    blurred = np.array(mask.filter(ImageFilter.GaussianBlur(14))).astype(np.float32)
    shifted = np.zeros_like(blurred)
    dy = 8
    shifted[dy:, :] = blurred[:-dy, :]
    alpha = np.maximum(shifted, blurred * 0.55)
    alpha = (alpha * 0.32).clip(0, 104).astype(np.uint8)
    arr = np.zeros((SIZE, SIZE, 4), dtype=np.uint8)
    arr[..., 3] = alpha
    return Image.fromarray(arr, "RGBA")


def draw_round_line(
    draw: ImageDraw.ImageDraw,
    p0: tuple[float, float],
    p1: tuple[float, float],
    width: float,
    fill: tuple[int, int, int, int],
) -> None:
    draw.line([p0, p1], fill=fill, width=int(round(width)))
    r = width / 2
    for x, y in (p0, p1):
        draw.ellipse([x - r, y - r, x + r, y + r], fill=fill)


def draw_constructed_a(canvas: Image.Image) -> None:
    """Geometric A from rounded-end strokes, optically centered on the folder front."""
    draw = ImageDraw.Draw(canvas)
    stroke = A_STROKE * SS
    height = A_HEIGHT * SS
    width = A_WIDTH * SS
    body_top = (BODY_MIN + TAB_H) * SS
    body_bottom = BODY_MAX * SS
    cx = SIZE * SS / 2
    # Sit a touch above the body midpoint so the glyph feels centered.
    cy = (body_top + body_bottom) / 2 - 4 * SS
    top = cy - height / 2
    bot = cy + height / 2
    left = cx - width / 2
    right = cx + width / 2
    apex = (cx, top + stroke * 0.42)
    left_foot = (left + stroke * 0.18, bot - stroke * 0.18)
    right_foot = (right - stroke * 0.18, bot - stroke * 0.18)
    fill = INK + (255,)
    draw_round_line(draw, apex, left_foot, stroke, fill)
    draw_round_line(draw, apex, right_foot, stroke, fill)

    t = 0.60
    bar_y = top + (bot - top) * t

    def lerp(a: tuple[float, float], b: tuple[float, float], u: float) -> tuple[float, float]:
        return (a[0] + (b[0] - a[0]) * u, a[1] + (b[1] - a[1]) * u)

    left_bar = lerp(apex, left_foot, t)
    right_bar = lerp(apex, right_foot, t)
    pad = stroke * 0.22
    draw_round_line(
        draw,
        (left_bar[0] + pad, bar_y),
        (right_bar[0] - pad, bar_y),
        stroke,
        fill,
    )


def render() -> Image.Image:
    mask = folder_mask()
    rgb = apply_rim(Image.new("RGB", (SIZE, SIZE), BONE), mask)
    face = rgb.convert("RGBA")
    face.putalpha(mask)

    glyph = Image.new("RGBA", (SIZE * SS, SIZE * SS), (0, 0, 0, 0))
    draw_constructed_a(glyph)
    glyph = glyph.resize((SIZE, SIZE), Image.Resampling.LANCZOS)
    face = Image.alpha_composite(face, glyph)

    out = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    out = Image.alpha_composite(out, shadow_from_mask(mask))
    out = Image.alpha_composite(out, face)
    return out


def down(im: Image.Image, size: int) -> Image.Image:
    if im.size == (size, size):
        return im.copy()
    return im.resize((size, size), Image.Resampling.LANCZOS)


def write_icns(iconset: str, out: str) -> None:
    chunks = b""
    for name, _, code in ICONSET:
        with open(os.path.join(iconset, name), "rb") as handle:
            data = handle.read()
        chunks += code + struct.pack(">I", len(data) + 8) + data
    with open(out, "wb") as handle:
        handle.write(b"icns" + struct.pack(">I", len(chunks) + 8) + chunks)


def write_icon_files(master: Image.Image) -> None:
    master.save(PNG_OUT, "PNG")
    iconset = os.path.join(HERE, "Applications.iconset")
    if os.path.isdir(iconset):
        shutil.rmtree(iconset)
    os.makedirs(iconset, exist_ok=True)
    for name, size, _ in ICONSET:
        down(master, size).save(os.path.join(iconset, name), "PNG")
    if shutil.which("iconutil"):
        subprocess.run(["iconutil", "-c", "icns", iconset, "-o", ICNS_OUT], check=True)
    else:
        write_icns(iconset, ICNS_OUT)
    shutil.rmtree(iconset)


def pair_preview(folder: Image.Image) -> Image.Image:
    app = Image.open(APP_ICON).convert("RGBA")
    sheet = Image.new("RGB", (520, 280), FIELD)
    draw = ImageDraw.Draw(sheet)
    font = load_font(14)
    ink = (88, 82, 76)
    x = 48
    for size, y in ((128, 36), (64, 188)):
        a = down(app, size)
        f = down(folder, size)
        sheet.paste(a, (x, y), a)
        sheet.paste(f, (x + size + 32, y), f)
        draw.text((x, y - 20), f"{size} px", fill=ink, font=font)
    return sheet


def preview(folder: Image.Image) -> Image.Image:
    app = Image.open(APP_ICON).convert("RGBA")
    width, height = 980, 430
    sheet = Image.new("RGB", (width, height), (236, 232, 226))
    draw = ImageDraw.Draw(sheet)
    font = load_font(18)
    small = load_font(14)

    draw.rounded_rectangle([24, 24, 478, 406], radius=18, fill=FIELD)
    draw.rounded_rectangle([502, 24, 956, 406], radius=18, fill=(28, 28, 30))

    def paste_pair(origin_x: int, ink: tuple[int, int, int]) -> None:
        draw.text((origin_x + 28, 36), "Ulm  ·  Applications", fill=ink, font=font)
        draw.text((origin_x + 28, 68), "128 px", fill=ink, font=small)
        a128 = down(app, 128)
        f128 = down(folder, 128)
        sheet.paste(a128, (origin_x + 72, 92), a128)
        sheet.paste(f128, (origin_x + 232, 92), f128)
        draw.text((origin_x + 28, 244), "64 px", fill=ink, font=small)
        a64 = down(app, 64)
        f64 = down(folder, 64)
        sheet.paste(a64, (origin_x + 104, 272), a64)
        sheet.paste(f64, (origin_x + 200, 272), f64)

    paste_pair(24, INK)
    paste_pair(502, (235, 232, 226))
    return sheet


def report_bounds(master: Image.Image) -> None:
    app = np.array(Image.open(APP_ICON).convert("RGBA"))
    folder = np.array(master)
    app_ys, app_xs = np.where(app[..., 3] >= 200)
    fol_ys, fol_xs = np.where(folder[..., 3] >= 200)
    app_h = int(app_ys.max() - app_ys.min() + 1)
    fol_h = int(fol_ys.max() - fol_ys.min() + 1)
    print(
        "bounds app",
        int(app_xs.min()),
        int(app_ys.min()),
        int(app_xs.max()),
        int(app_ys.max()),
        "h",
        app_h,
    )
    print(
        "bounds folder",
        int(fol_xs.min()),
        int(fol_ys.min()),
        int(fol_xs.max()),
        int(fol_ys.max()),
        "h",
        fol_h,
    )
    if fol_h != app_h:
        raise SystemExit(f"folder height {fol_h} does not match app squircle height {app_h}")


def main() -> None:
    os.makedirs(HERE, exist_ok=True)
    os.makedirs(os.path.dirname(PREVIEW_OUT), exist_ok=True)
    master = render()
    report_bounds(master)
    write_icon_files(master)
    preview(master).save(PREVIEW_OUT, "PNG")
    pair_preview(master).save(PAIR_OUT, "PNG")
    with Image.open(ICNS_OUT) as check:
        check.load()
        print("verified", ICNS_OUT, check.format, check.size)
    print("wrote", PNG_OUT, master.size)
    print("wrote", PREVIEW_OUT)
    print("wrote", PAIR_OUT)


if __name__ == "__main__":
    main()
