#!/usr/bin/env python3
"""Bone Applications folder icon for the Ulm DMG.

The folder is a matched pair with the Ulm app icon: flat bone, the same
soft rim and shadow, a simple rounded tab, and a quiet ink 'A'. The letter
reads more clearly than a grille at 128 px, and a second vermilion dot
would compete with the app icon.

Outputs:
  design/dmg/Applications-1024.png
  design/dmg/Applications.icns
  docs/renders/macos/dmg-folder-icon.png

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

BONE = (235, 225, 217)
INK = (56, 52, 49)
RIM = (192, 180, 168)
RIM_W = 7
SIZE = 1024
SS = 4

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
                font = ImageFont.truetype(path, size)
            except OSError:
                continue
            try:
                font.set_variation_by_axes([560])
            except Exception:
                pass
            return font
    return ImageFont.load_default()


def folder_mask() -> Image.Image:
    """Folder silhouette with a tab that unions cleanly into the body."""
    s = SIZE * SS
    mask = Image.new("L", (s, s), 0)
    draw = ImageDraw.Draw(mask)
    left = 108 * SS
    right = 916 * SS
    tab_top = 142 * SS
    tab_w = 286 * SS
    tab_bottom = 268 * SS
    body_top = 214 * SS
    bottom = 898 * SS
    draw.rounded_rectangle(
        [left, tab_top, left + tab_w, tab_bottom],
        radius=30 * SS,
        fill=255,
    )
    draw.rounded_rectangle(
        [left, body_top, right, bottom],
        radius=58 * SS,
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
    blurred = np.array(mask.filter(ImageFilter.GaussianBlur(16))).astype(np.float32)
    shifted = np.zeros_like(blurred)
    dy = 12
    shifted[dy:, :] = blurred[:-dy, :]
    alpha = (shifted * 0.30).clip(0, 96).astype(np.uint8)
    arr = np.zeros((SIZE, SIZE, 4), dtype=np.uint8)
    arr[..., 3] = alpha
    return Image.fromarray(arr, "RGBA")


def render() -> Image.Image:
    mask = folder_mask()
    rgb = apply_rim(Image.new("RGB", (SIZE, SIZE), BONE), mask)
    face = rgb.convert("RGBA")
    face.putalpha(mask)

    draw = ImageDraw.Draw(face)
    font = load_font(268)
    text = "A"
    bbox = draw.textbbox((0, 0), text, font=font)
    tw = bbox[2] - bbox[0]
    th = bbox[3] - bbox[1]
    # Optical center on the folder body, below the tab.
    x = (SIZE - tw) / 2 - bbox[0]
    y = 575 - th / 2 - bbox[1]
    draw.text((x, y), text, fill=INK + (255,), font=font)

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


def preview(folder: Image.Image) -> Image.Image:
    app = Image.open(APP_ICON).convert("RGBA")
    width, height = 980, 420
    sheet = Image.new("RGB", (width, height), (236, 232, 226))
    draw = ImageDraw.Draw(sheet)
    font = load_font(18)
    small = load_font(14)

    draw.rounded_rectangle([24, 24, 478, 396], radius=18, fill=(243, 241, 236))
    draw.rounded_rectangle([502, 24, 956, 396], radius=18, fill=(28, 28, 30))

    def paste_pair(origin_x: int, ink: tuple[int, int, int]) -> None:
        a = down(app, 220)
        f = down(folder, 220)
        sheet.paste(a, (origin_x + 28, 56), a)
        sheet.paste(f, (origin_x + 226, 56), f)
        a128 = down(app, 128)
        f128 = down(folder, 128)
        sheet.paste(a128, (origin_x + 70, 292), a128)
        sheet.paste(f128, (origin_x + 250, 292), f128)
        draw.text((origin_x + 28, 32), "Ulm  ·  Applications", fill=ink, font=font)
        draw.text((origin_x + 70, 268), "128 px", fill=ink, font=small)

    paste_pair(24, INK)
    paste_pair(502, (235, 232, 226))
    return sheet


def main() -> None:
    os.makedirs(HERE, exist_ok=True)
    os.makedirs(os.path.dirname(PREVIEW_OUT), exist_ok=True)
    master = render()
    write_icon_files(master)
    preview(master).save(PREVIEW_OUT, "PNG")
    with Image.open(ICNS_OUT) as check:
        check.load()
        print("verified", ICNS_OUT, check.format, check.size)
    print("wrote", PNG_OUT, master.size)
    print("wrote", PREVIEW_OUT)


if __name__ == "__main__":
    main()
