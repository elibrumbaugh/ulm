#!/usr/bin/env python3
"""Docs proofs for the Ulm for YouTube Music popup and extensions card."""
from __future__ import annotations

import os
import shutil
import subprocess
import tempfile
import time

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
EXT = os.path.dirname(HERE)
ROOT = os.path.abspath(os.path.join(EXT, "..", ".."))
OUT = os.path.join(ROOT, "docs", "renders")
FIELD = (24, 26, 31)
BONE = (235, 225, 217)
INK = (56, 52, 49)
MUTED = (111, 106, 100)

POPUP_STATES = {
    "playing": "extension-popup-playing.png",
    "paused": "extension-popup-paused.png",
    "no-tab": "extension-popup-no-tab.png",
    "offline": "extension-popup-offline.png",
}

OLD_POPUPS = (
    "extension-popup-connected.png",
    "extension-popup-idle.png",
)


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


def chrome_bin() -> str:
    for name in ("google-chrome", "google-chrome-stable", "chromium", "chromium-browser"):
        path = shutil.which(name)
        if path:
            return path
    raise SystemExit("headless Chrome is required to render popup proofs")


def crop_popup(path: str) -> Image.Image:
    im = Image.open(path).convert("RGB")
    px = im.load()
    bone = BONE
    last = 0
    scale = 2 if im.width >= 500 else 1
    pad = 16 * scale
    for y in range(im.height):
        for x in range(im.width):
            if px[x, y] != bone and sum(abs(px[x, y][i] - bone[i]) for i in range(3)) > 18:
                last = y
                break
    # Keep the bone padding under the footer. Width stays the popup viewport.
    bottom = min(im.height, last + pad)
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
    draw.text((116, 80), "0.1.1", fill=(95, 99, 104), font=font(13))
    desc = "Lets the local Ulm app show and control YouTube Music. Talks only to Ulm on 127.0.0.1."
    y = 108
    for line in wrap(draw, desc, font(13), 540):
        draw.text((116, y), line, fill=(60, 64, 67), font=font(13))
        y += 18
    dest = os.path.join(OUT, "extension-card.png")
    card.save(dest, "PNG")
    print("wrote", dest, card.size)


def capture_popup(preview: str, dest: str) -> None:
    popup = os.path.join(EXT, "popup.html")
    url = "file://" + popup + "?preview=" + preview
    user_data = tempfile.mkdtemp(prefix="ulm-popup-chrome-")
    if os.path.exists(dest):
        os.remove(dest)
    cmd = [
        chrome_bin(),
        "--headless=new",
        "--no-sandbox",
        "--disable-gpu",
        "--disable-dev-shm-usage",
        "--hide-scrollbars",
        "--force-device-scale-factor=2",
        "--window-size=272,420",
        "--default-background-color=FFEBE1D9",
        "--virtual-time-budget=1500",
        "--user-data-dir=" + user_data,
        "--screenshot=" + dest,
        url,
    ]
    proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    try:
        deadline = time.time() + 20
        while time.time() < deadline:
            if os.path.exists(dest) and os.path.getsize(dest) > 0:
                time.sleep(0.2)
                break
            if proc.poll() is not None:
                break
            time.sleep(0.1)
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=3)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait(timeout=3)
    finally:
        shutil.rmtree(user_data, ignore_errors=True)
    if not os.path.exists(dest) or os.path.getsize(dest) == 0:
        raise SystemExit("Chrome did not write " + dest)


def render_popups() -> None:
    src = tempfile.mkdtemp(prefix="ytm-popup-render-")
    try:
        for state, name in POPUP_STATES.items():
            shot = os.path.join(src, state + ".png")
            capture_popup(state, shot)
            # Give Chrome a beat to flush the PNG on slower hosts.
            for _ in range(10):
                if os.path.exists(shot) and os.path.getsize(shot) > 0:
                    break
                time.sleep(0.1)
            mount(crop_popup(shot), os.path.join(OUT, name))
    finally:
        shutil.rmtree(src, ignore_errors=True)
    for stale in OLD_POPUPS:
        path = os.path.join(OUT, stale)
        if os.path.exists(path):
            os.remove(path)
            print("removed", path)


def main() -> None:
    os.makedirs(OUT, exist_ok=True)
    render_popups()
    render_card()


if __name__ == "__main__":
    main()
