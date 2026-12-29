#!/usr/bin/env python3
"""Draw the Ulm DMG background and a composed window preview.

The installer window is 660×400 pt. Finder places Ulm.app on the left and an
Applications alias on the right. The field is a recessed warm bone, one step
darker than the icon faces, with a quiet centered caption.

Outputs:
  design/dmg/background.png       660×400
  design/dmg/background@2x.png    1320×800
  docs/renders/macos/dmg-preview.png

Usage: python3 design/dmg/generate_background.py
"""
from __future__ import annotations

import os
from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
ICON_PATH = os.path.join(ROOT, "macos", "Resources", "UlmIcon-1024.png")
FOLDER_PATH = os.path.join(HERE, "Applications-1024.png")
PREVIEW_PATH = os.path.join(ROOT, "docs", "renders", "macos", "dmg-preview.png")

WINDOW_W = 660
WINDOW_H = 400
ICON_SIZE = 128
LEFT_CX = 180
RIGHT_CX = 480
ICON_CY = 168

FIELD = (222, 212, 202)
INK = (56, 52, 49)
# Tertiary ink with WCAG contrast above 4.5:1 on FIELD.
CAPTION = (88, 82, 76)
SS = 4
LABEL_GAP = 8
CAPTION_GAP = 16

FONT_CANDIDATES = [
    "/System/Library/Fonts/SFNS.ttf",
    "/System/Library/Fonts/Helvetica.ttc",
    "/System/Library/Fonts/Supplemental/Arial.ttf",
    "/usr/share/fonts/truetype/macos/Inter-Regular.ttf",
    "/usr/share/fonts/truetype/macos/Inter-Medium.ttf",
    "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf",
    "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
]


def load_font(size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    for path in FONT_CANDIDATES:
        if os.path.exists(path):
            try:
                return ImageFont.truetype(path, size)
            except OSError:
                continue
    return ImageFont.load_default()


def draw_background(scale: int) -> Image.Image:
    """Paint the installer field at `scale` pixels per point."""
    w, h = WINDOW_W * scale * SS, WINDOW_H * scale * SS
    img = Image.new("RGB", (w, h), FIELD)
    draw = ImageDraw.Draw(img)
    px = scale * SS

    label_font = load_font(int(round(12 * px)))
    label_bbox = draw.textbbox((0, 0), "Applications", font=label_font)
    label_h = (label_bbox[3] - label_bbox[1]) / px
    label_bottom = ICON_CY + ICON_SIZE / 2 + LABEL_GAP + label_h
    caption_top = label_bottom + CAPTION_GAP
    # Keep the caption on the 8 pt grid.
    caption_top = 8 * round(caption_top / 8)

    caption = "Drag to Applications"
    font = load_font(int(round(11 * px)))
    bbox = draw.textbbox((0, 0), caption, font=font)
    tw = bbox[2] - bbox[0]
    tx = (w - tw) / 2 - bbox[0]
    ty = caption_top * px - bbox[1]
    draw.text((tx, ty), caption, fill=CAPTION, font=font)

    out_w, out_h = WINDOW_W * scale, WINDOW_H * scale
    return img.resize((out_w, out_h), Image.Resampling.LANCZOS)


def draw_preview(background_2x: Image.Image) -> Image.Image:
    """Compose a Finder-like window with the icons placed for review."""
    if not os.path.exists(FOLDER_PATH):
        raise SystemExit(f"missing folder icon: {FOLDER_PATH}")

    scale = 2
    pad = 48 * scale
    title_h = 28 * scale
    win_w = WINDOW_W * scale
    win_h = title_h + WINDOW_H * scale
    canvas_w = win_w + pad * 2
    canvas_h = win_h + pad * 2
    canvas = Image.new("RGB", (canvas_w, canvas_h), (228, 224, 218))
    draw = ImageDraw.Draw(canvas)

    wx, wy = pad, pad
    radius = 10 * scale

    shadow = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    sd.rounded_rectangle(
        [wx, wy + 6 * scale, wx + win_w, wy + win_h + 8 * scale],
        radius=radius,
        fill=(40, 36, 32, 50),
    )
    shadow = shadow.filter(ImageFilter.GaussianBlur(10 * scale / 2))
    canvas = Image.alpha_composite(canvas.convert("RGBA"), shadow).convert("RGB")
    draw = ImageDraw.Draw(canvas)

    draw.rounded_rectangle(
        [wx, wy, wx + win_w, wy + win_h],
        radius=radius,
        fill=(246, 244, 241),
    )
    draw.rectangle(
        [wx, wy + title_h - 1, wx + win_w, wy + title_h],
        fill=(220, 214, 208),
    )
    lights = [(255, 95, 87), (255, 189, 46), (40, 200, 64)]
    for i, color in enumerate(lights):
        cx = wx + (16 + i * 16) * scale
        cy = wy + title_h / 2
        r = 5 * scale
        draw.ellipse([cx - r, cy - r, cx + r, cy + r], fill=color)

    title_font = load_font(12 * scale)
    title = "Ulm"
    tb = draw.textbbox((0, 0), title, font=title_font)
    tw = tb[2] - tb[0]
    draw.text(
        (wx + (win_w - tw) / 2 - tb[0], wy + (title_h - (tb[3] - tb[1])) / 2 - tb[1]),
        title,
        fill=INK,
        font=title_font,
    )

    content = background_2x.convert("RGB")
    canvas.paste(content, (wx, wy + title_h))
    mask = Image.new("L", (win_w, win_h), 0)
    md = ImageDraw.Draw(mask)
    md.rounded_rectangle([0, 0, win_w - 1, win_h - 1], radius=radius, fill=255)
    window = Image.new("RGB", (win_w, win_h), (246, 244, 241))
    window.paste(canvas.crop((wx, wy, wx + win_w, wy + title_h)), (0, 0))
    window.paste(content, (0, title_h))
    rounded = Image.new("RGB", canvas.size, (228, 224, 218))
    rounded.paste(canvas, (0, 0))
    rounded.paste(window, (wx, wy), mask)
    canvas = rounded
    draw = ImageDraw.Draw(canvas)

    icon_px = ICON_SIZE * scale
    app_icon = Image.open(ICON_PATH).convert("RGBA").resize(
        (icon_px, icon_px), Image.Resampling.LANCZOS
    )
    apps_icon = Image.open(FOLDER_PATH).convert("RGBA").resize(
        (icon_px, icon_px), Image.Resampling.LANCZOS
    )

    def paste_icon(icon: Image.Image, cx: int, cy: int, label: str) -> None:
        x = wx + cx * scale - icon_px // 2
        y = wy + title_h + cy * scale - icon_px // 2
        canvas.paste(icon, (x, y), icon)
        font = load_font(12 * scale)
        bbox = draw.textbbox((0, 0), label, font=font)
        tw = bbox[2] - bbox[0]
        lx = wx + cx * scale - tw / 2 - bbox[0]
        ly = wy + title_h + (cy + ICON_SIZE / 2 + 8) * scale - bbox[1]
        draw.text((lx, ly), label, fill=INK, font=font)

    paste_icon(app_icon, LEFT_CX, ICON_CY, "Ulm")
    paste_icon(apps_icon, RIGHT_CX, ICON_CY, "Applications")
    return canvas


def main() -> None:
    os.makedirs(HERE, exist_ok=True)
    os.makedirs(os.path.dirname(PREVIEW_PATH), exist_ok=True)

    bg1 = draw_background(1)
    bg2 = draw_background(2)
    bg1_path = os.path.join(HERE, "background.png")
    bg2_path = os.path.join(HERE, "background@2x.png")
    bg1.save(bg1_path, "PNG")
    bg2.save(bg2_path, "PNG")

    preview = draw_preview(bg2)
    preview.save(PREVIEW_PATH, "PNG")

    print("wrote", bg1_path, bg1.size)
    print("wrote", bg2_path, bg2.size)
    print("wrote", PREVIEW_PATH, preview.size)


if __name__ == "__main__":
    main()
