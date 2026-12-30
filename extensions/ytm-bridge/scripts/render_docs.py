#!/usr/bin/env python3
"""Docs proofs for the Ulm for YouTube Music popup and extensions card."""
from __future__ import annotations

import os

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
EXT = os.path.dirname(HERE)
ROOT = os.path.abspath(os.path.join(EXT, "..", ".."))
OUT = os.path.join(ROOT, "docs", "renders")
FIELD = (24, 26, 31)
BONE = (235, 225, 217)
INK = (56, 52, 49)
MUTED = (111, 106, 100)


def font(size: int, weight: str = "medium") -> ImageFont.FreeTypeFont:
    candidates = [
        "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
    ]
    if weight == "semibold":
        candidates = [
            "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
        ] + candidates
    for path in candidates:
        if os.path.exists(path):
            return ImageFont.truetype(path, size)
    return ImageFont.load_default()


def crop_popup(path: str) -> Image.Image:
    im = Image.open(path).convert("RGB")
    px = im.load()
    bone = BONE
    last = 0
    for y in range(im.height):
        for x in range(im.width):
            if px[x, y] != bone and sum(abs(px[x, y][i] - bone[i]) for i in range(3)) > 18:
                last = y
                break
    bottom = min(im.height, last + 32)
    return im.crop((0, 0, im.width, bottom))


def mount(popup: Image.Image, dest: str) -> None:
    margin = 48
    canvas = Image.new("RGB", (popup.width + margin * 2, popup.height + margin * 2), FIELD)
    canvas.paste(popup, (margin, margin))
    canvas.save(dest, "PNG")
    print("wrote", dest, canvas.size)


def wrap(draw: ImageDraw.ImageDraw, text: str, fnt: ImageFont.ImageFont, width: int) -> list[str]:
    words = text.split()
    lines, line = [], ""
    for word in words:
        trial = (line + " " + word).strip()
        if draw.textlength(trial, font=fnt) > width and line:
            lines.append(line)
            line = word
        else:
            line = trial
    if line:
        lines.append(line)
    return lines


def render_card() -> None:
    icon = Image.open(os.path.join(EXT, "icons", "icon-48.png")).convert("RGBA")
    w, h = 720, 220
    card = Image.new("RGB", (w, h), (248, 249, 250))
    draw = ImageDraw.Draw(card)
    draw.rounded_rectangle([24, 24, w - 24, h - 24], radius=8, fill=(255, 255, 255), outline=(218, 220, 224))
    card.paste(icon, (48, 56), icon)
    draw.text((116, 52), "Ulm for YouTube Music", fill=(32, 33, 36), font=font(20, "semibold"))
    draw.text((116, 80), "0.1.0", fill=(95, 99, 104), font=font(13))
    desc = "Lets the local Ulm app show and control YouTube Music. Talks only to Ulm on 127.0.0.1."
    y = 108
    for line in wrap(draw, desc, font(13), 540):
        draw.text((116, y), line, fill=(60, 64, 67), font=font(13))
        y += 18
    dest = os.path.join(OUT, "extension-card.png")
    card.save(dest, "PNG")
    print("wrote", dest, card.size)


def main() -> None:
    src = "/tmp/ytm-popup-render"
    mapping = {
        "connected": "extension-popup-connected.png",
        "offline": "extension-popup-offline.png",
        "idle": "extension-popup-idle.png",
    }
    os.makedirs(OUT, exist_ok=True)
    for state, name in mapping.items():
        mount(crop_popup(os.path.join(src, f"{state}.png")), os.path.join(OUT, name))
    render_card()


if __name__ == "__main__":
    main()
