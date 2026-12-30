#!/usr/bin/env python3
"""Generate Chrome Web Store images for Ulm for YouTube Music.

Renders the real popup in headless Chrome, then composites those shots with
macOS Ulm proofs. Re-run after the popup HTML/CSS/JS changes.

    python3 scripts/store_assets.py
"""
from __future__ import annotations

import os
import shutil
import subprocess
import tempfile
import time
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
EXT = ROOT / "extensions" / "ytm-bridge"
OUT = ROOT / "docs" / "chrome-web-store" / "assets"
PRIVACY_ICON = ROOT / "docs" / "privacy" / "icon-128.png"
MAC = ROOT / "docs" / "renders" / "macos"

BONE = (235, 225, 217)
INK = (56, 52, 49)
VERM = (228, 60, 25)
RIM = (192, 180, 168)
MUTED = (111, 106, 100)
WELL = (20, 20, 20)
PAPER = (243, 236, 229)
FIELD = (42, 39, 37)

INTER = "/usr/share/fonts/truetype/macos/Inter-Regular.ttf"
INTER_MED = "/usr/share/fonts/truetype/macos/Inter-Medium.ttf"
INTER_SEM = "/usr/share/fonts/truetype/macos/Inter-SemiBold.ttf"


def font(size: int, weight: str = "regular") -> ImageFont.FreeTypeFont:
    path = {"regular": INTER, "medium": INTER_MED, "semibold": INTER_SEM}[weight]
    if os.path.exists(path):
        return ImageFont.truetype(path, size)
    fallback = "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf"
    return ImageFont.truetype(fallback, size)


def chrome_bin() -> str:
    for name in ("google-chrome", "google-chrome-stable", "chromium", "chromium-browser"):
        path = shutil.which(name)
        if path:
            return path
    raise SystemExit("Chrome or Chromium is required to render the popup")


def render_popup(preview: str, dest: Path) -> Image.Image:
    url = (EXT / "popup.html").resolve().as_uri() + f"?preview={preview}"
    dest.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="ulm-store-chrome-") as profile:
        cmd = [
            "timeout",
            "20",
            chrome_bin(),
            "--headless=new",
            "--disable-gpu",
            "--hide-scrollbars",
            "--no-first-run",
            "--no-default-browser-check",
            f"--user-data-dir={profile}",
            "--force-device-scale-factor=2",
            "--window-size=272,720",
            "--default-background-color=EBE1D9FF",
            f"--screenshot={dest}",
            url,
        ]
        proc = subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            for _ in range(80):
                if dest.is_file() and dest.stat().st_size > 0:
                    break
                if proc.poll() is not None:
                    break
                time.sleep(0.1)
            else:
                proc.kill()
            if proc.poll() is None:
                proc.terminate()
                try:
                    proc.wait(timeout=2)
                except subprocess.TimeoutExpired:
                    proc.kill()
        finally:
            if proc.poll() is None:
                proc.kill()
    if not dest.is_file():
        raise SystemExit(f"Chrome did not write {dest}")
    shot = Image.open(dest).convert("RGB")
    return crop_popup(shot)


def crop_popup(im: Image.Image) -> Image.Image:
    px = im.load()
    last = 0
    for y in range(im.height):
        for x in range(im.width):
            if px[x, y] != BONE:
                last = y
                break
    bottom = min(im.height, last + 32)
    cropped = im.crop((0, 0, im.width, bottom))
    # Keep a 1 px rim so the popup reads as a plate on the field.
    plate = Image.new("RGB", (cropped.width + 2, cropped.height + 2), RIM)
    plate.paste(cropped, (1, 1))
    return plate


def store_icon() -> Image.Image:
    src = Image.open(EXT / "icons" / "icon-128.png").convert("RGBA")
    # Circular store artwork: ~112 px diameter on a 128 px canvas.
    art = src.resize((112, 112), Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", (128, 128), (0, 0, 0, 0))
    canvas.paste(art, (8, 8), art)
    return canvas


def fit(im: Image.Image, max_w: int, max_h: int) -> Image.Image:
    scale = min(max_w / im.width, max_h / im.height)
    size = (max(1, round(im.width * scale)), max(1, round(im.height * scale)))
    resample = Image.Resampling.NEAREST if scale >= 1 and abs(scale - round(scale)) < 1e-6 else Image.Resampling.LANCZOS
    if scale >= 2 and abs(scale - round(scale)) < 1e-6:
        resample = Image.Resampling.NEAREST
    return im.resize(size, resample)


def paste(base: Image.Image, im: Image.Image, xy: tuple[int, int]) -> None:
    if im.mode == "RGBA":
        base.paste(im, xy, im)
    else:
        base.paste(im, xy)


def caption(draw: ImageDraw.ImageDraw, text: str, y: int = 736) -> None:
    draw.text((64, y), text, fill=MUTED, font=font(22, "medium"))


def screenshot_canvas() -> tuple[Image.Image, ImageDraw.ImageDraw]:
    im = Image.new("RGB", (1280, 800), BONE)
    draw = ImageDraw.Draw(im)
    return im, draw


def shot_popup(popup: Image.Image) -> Image.Image:
    canvas, draw = screenshot_canvas()
    draw.text((64, 56), "Ulm for YouTube Music", fill=INK, font=font(36, "semibold"))
    draw.text((64, 108), "Toolbar popup", fill=MUTED, font=font(22, "medium"))
    plate = fit(popup, 600, 620)
    paste(canvas, plate, (1280 - plate.width - 96, (800 - plate.height) // 2 + 12))
    caption(draw, "Shows whether Ulm is following the YouTube Music tab.")
    return canvas


def shot_player(popup: Image.Image) -> Image.Image:
    del popup  # The main-window proof is a local file session; do not pair it with a YouTube Music track.
    canvas, draw = screenshot_canvas()
    draw.text((64, 56), "The Ulm player", fill=INK, font=font(36, "semibold"))
    draw.text((64, 108), "The local app this extension talks to", fill=MUTED, font=font(22, "medium"))
    player = Image.open(MAC / "main-2x.png").convert("RGBA")
    player = player.resize((player.width * 2, player.height * 2), Image.Resampling.NEAREST)
    paste(canvas, player, ((1280 - player.width) // 2, 220))
    caption(draw, "The extension talks only to Ulm on 127.0.0.1.")
    return canvas


def shot_setup() -> Image.Image:
    canvas, draw = screenshot_canvas()
    draw.text((64, 56), "Setup", fill=INK, font=font(36, "semibold"))
    draw.text((64, 108), "Ulm Settings, YouTube Music Bridge", fill=MUTED, font=font(22, "medium"))
    settings = Image.open(MAC / "settings-ytm.png").convert("RGB")
    crop = settings.crop((0, 728, 420, 996))
    # Settings proof is 1x; integer 2x keeps the type crisp.
    plate = crop.resize((crop.width * 2, crop.height * 2), Image.Resampling.NEAREST)
    if plate.height > 560 or plate.width > 840:
        plate = fit(plate, 840, 560)
    paste(canvas, plate, ((1280 - plate.width) // 2, 168))
    caption(draw, "Install the extension, then open music.youtube.com.")
    return canvas


def shot_privacy() -> Image.Image:
    canvas, draw = screenshot_canvas()
    draw.text((64, 56), "Stays on this Mac", fill=INK, font=font(36, "semibold"))
    draw.text((64, 108), "No account. No analytics. No remote server.", fill=MUTED, font=font(22, "medium"))

    panel = Image.new("RGB", (1152, 500), PAPER)
    pd = ImageDraw.Draw(panel)
    pd.rectangle([0, 0, 1151, 499], outline=RIM)
    rows = [
        ("Reads", "Track metadata and playback state on music.youtube.com"),
        ("Sends", "Only to Ulm at 127.0.0.1:43822 on this computer"),
        ("Does not", "Collect, sell, or transmit data to anyone else"),
        ("Code", "No remote scripts. Logic ships in the extension package"),
    ]
    y = 36
    for label, body in rows:
        pd.text((40, y), label.upper(), fill=VERM if label == "Sends" else MUTED, font=font(16, "semibold"))
        pd.text((40, y + 28), body, fill=INK, font=font(26, "medium"))
        y += 112
    paste(canvas, panel, (64, 176))
    caption(draw, "Full policy: elibrumbaugh.github.io/ulm/privacy/")
    return canvas


def shot_states(connected: Image.Image, offline: Image.Image, idle: Image.Image) -> Image.Image:
    canvas, draw = screenshot_canvas()
    draw.text((64, 56), "Three states", fill=INK, font=font(36, "semibold"))
    draw.text((64, 108), "Connected, Ulm closed, YouTube Music closed", fill=MUTED, font=font(22, "medium"))
    plates = [fit(p, 340, 420) for p in (connected, offline, idle)]
    gap = 36
    total = sum(p.width for p in plates) + gap * 2
    x = (1280 - total) // 2
    y = 188
    label_y = y + max(p.height for p in plates) + 20
    labels = ("Connected", "Ulm not running", "Open YouTube Music")
    for plate, label in zip(plates, labels):
        paste(canvas, plate, (x, y))
        tw = draw.textlength(label, font=font(18, "medium"))
        draw.text((x + (plate.width - tw) / 2, label_y), label, fill=MUTED, font=font(18, "medium"))
        x += plate.width + gap
    caption(draw, "Each state names the next step.")
    return canvas


def promo_small(icon: Image.Image) -> Image.Image:
    im = Image.new("RGB", (440, 280), FIELD)
    mark = icon.resize((168, 168), Image.Resampling.LANCZOS)
    paste(im, mark, ((440 - 168) // 2, (280 - 168) // 2))
    return im


def promo_marquee(icon: Image.Image) -> Image.Image:
    im = Image.new("RGB", (1400, 560), FIELD)
    mark = icon.resize((320, 320), Image.Resampling.LANCZOS)
    paste(im, mark, ((1400 - 320) // 2, (560 - 320) // 2))
    return im


def save(im: Image.Image, name: str) -> None:
    dest = OUT / name
    im.save(dest, "PNG")
    print(f"wrote {dest.relative_to(ROOT)}  {im.size[0]}x{im.size[1]}")


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    PRIVACY_ICON.parent.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory(prefix="ulm-store-popups-") as tmp:
        tmp_path = Path(tmp)
        connected = render_popup("connected", tmp_path / "connected.png")
        offline = render_popup("offline", tmp_path / "offline.png")
        idle = render_popup("idle", tmp_path / "idle.png")

    icon = store_icon()
    icon.save(OUT / "store-icon-128.png", "PNG")
    print(f"wrote {(OUT / 'store-icon-128.png').relative_to(ROOT)}  128x128")
    shutil.copyfile(EXT / "icons" / "icon-128.png", PRIVACY_ICON)
    print(f"wrote {PRIVACY_ICON.relative_to(ROOT)}")

    save(shot_popup(connected), "screenshot-1-popup.png")
    save(shot_player(connected), "screenshot-2-player.png")
    save(shot_setup(), "screenshot-3-setup.png")
    save(shot_privacy(), "screenshot-4-privacy.png")
    save(shot_states(connected, offline, idle), "screenshot-5-states.png")
    save(promo_small(icon), "promo-small-440x280.png")
    save(promo_marquee(icon), "promo-marquee-1400x560.png")


if __name__ == "__main__":
    main()
