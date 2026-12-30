#!/usr/bin/env python3
"""Generate Chrome Web Store images for Ulm for YouTube Music.

Renders the real popup in headless Chrome at 2x, then composites those
shots with the macOS tower proof. Re-run after the popup HTML/CSS/JS
changes.

    python3 scripts/store_assets.py
"""
from __future__ import annotations

import importlib.util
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
TOWER = ROOT / "docs" / "renders" / "macos" / "tower-bone-2x.png"
ICON_GEN = EXT / "scripts" / "generate_icons.py"

BONE = (235, 225, 217)
INK = (56, 52, 49)
VERM = (228, 60, 25)
RIM = (192, 180, 168)
MUTED = (111, 106, 100)

INTER = "/usr/share/fonts/truetype/macos/Inter-Regular.ttf"
INTER_MED = "/usr/share/fonts/truetype/macos/Inter-Medium.ttf"
INTER_SEM = "/usr/share/fonts/truetype/macos/Inter-SemiBold.ttf"

# tower-bone-2x.png is a 2x snapshot on a near-white field with 96 px pad.
TOWER_CROP = (192, 192, 1292, 1584)

STALE = (
    "screenshot-1-popup.png",
    "screenshot-2-player.png",
    "screenshot-3-setup.png",
    "screenshot-5-states.png",
)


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
    if dest.exists():
        dest.unlink()
    with tempfile.TemporaryDirectory(prefix="ulm-store-chrome-") as profile:
        cmd = [
            "timeout",
            "20",
            chrome_bin(),
            "--headless=new",
            "--no-sandbox",
            "--disable-gpu",
            "--disable-dev-shm-usage",
            "--hide-scrollbars",
            "--no-first-run",
            "--no-default-browser-check",
            f"--user-data-dir={profile}",
            "--force-device-scale-factor=2",
            "--window-size=272,720",
            "--default-background-color=EBE1D9FF",
            "--virtual-time-budget=1500",
            f"--screenshot={dest}",
            url,
        ]
        proc = subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            last_size = -1
            stable = 0
            for _ in range(80):
                if dest.is_file() and dest.stat().st_size > 0:
                    size = dest.stat().st_size
                    if size == last_size:
                        stable += 1
                        if stable >= 2:
                            break
                    else:
                        stable = 0
                        last_size = size
                if proc.poll() is not None and dest.is_file() and dest.stat().st_size > 0:
                    break
                time.sleep(0.1)
            if proc.poll() is None:
                proc.terminate()
                try:
                    proc.wait(timeout=2)
                except subprocess.TimeoutExpired:
                    proc.kill()
        finally:
            if proc.poll() is None:
                proc.kill()
    if not dest.is_file() or dest.stat().st_size == 0:
        raise SystemExit(f"Chrome did not write {dest}")
    return crop_popup(Image.open(dest).convert("RGB"))


def crop_popup(im: Image.Image) -> Image.Image:
    px = im.load()
    last = 0
    for y in range(im.height):
        for x in range(im.width):
            if sum(abs(px[x, y][i] - BONE[i]) for i in range(3)) > 18:
                last = y
                break
    # 16 px body padding at 1x, 32 px at 2x.
    bottom = min(im.height, last + 32)
    cropped = im.crop((0, 0, im.width, bottom))
    # Hairline rim so the bone popup reads as a plate on the bone field.
    plate = Image.new("RGB", (cropped.width + 4, cropped.height + 4), RIM)
    plate.paste(cropped, (2, 2))
    return plate


def load_disc() -> Image.Image:
    spec = importlib.util.spec_from_file_location("ulm_generate_icons", ICON_GEN)
    if spec is None or spec.loader is None:
        raise SystemExit(f"cannot load {ICON_GEN}")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod.disc(4, 3, 52, 150, 72, (690, 282), 600)


def store_icon() -> Image.Image:
    # Chrome store icon: 128 canvas, about 96 px of artwork, transparent pad.
    disc = load_disc()
    bbox = disc.split()[-1].getbbox()
    diam = max(bbox[2] - bbox[0], bbox[3] - bbox[1])
    size = max(1, round(disc.width * 96 / diam))
    art = disc.resize((size, size), Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", (128, 128), (0, 0, 0, 0))
    canvas.paste(art, ((128 - size) // 2, (128 - size) // 2), art)
    return canvas


def promo_mark(size: int) -> Image.Image:
    return load_disc().resize((size, size), Image.Resampling.LANCZOS)


def downsample(im: Image.Image, size: tuple[int, int]) -> Image.Image:
    if im.size == size:
        return im
    if im.width < size[0] or im.height < size[1]:
        raise SystemExit(f"refusing to upscale {im.size} to {size}")
    return im.resize(size, Image.Resampling.LANCZOS)


def fit_down(im: Image.Image, max_w: int, max_h: int) -> Image.Image:
    scale = min(max_w / im.width, max_h / im.height, 1.0)
    size = (max(1, round(im.width * scale)), max(1, round(im.height * scale)))
    if size == im.size:
        return im
    return im.resize(size, Image.Resampling.LANCZOS)


def paste(base: Image.Image, im: Image.Image, xy: tuple[int, int]) -> None:
    if im.mode == "RGBA":
        base.paste(im, xy, im)
    else:
        base.paste(im, xy)


def center_text(
    draw: ImageDraw.ImageDraw,
    text: str,
    y: int,
    fnt: ImageFont.FreeTypeFont,
    fill: tuple[int, int, int],
    canvas_w: int,
) -> int:
    width = draw.textlength(text, font=fnt)
    draw.text(((canvas_w - width) / 2, y), text, fill=fill, font=fnt)
    bbox = fnt.getbbox(text)
    return bbox[3] - bbox[1]


def screenshot_canvas() -> tuple[Image.Image, ImageDraw.ImageDraw]:
    im = Image.new("RGB", (1280, 800), BONE)
    return im, ImageDraw.Draw(im)


def stack_popup(popup: Image.Image, headline: str, support: str) -> Image.Image:
    canvas, draw = screenshot_canvas()
    head_h = center_text(draw, headline, 52, font(34, "semibold"), INK, 1280)
    center_text(draw, support, 52 + head_h + 14, font(18, "medium"), MUTED, 1280)
    # Place the 2x Chrome capture at 1:1. Never upscale.
    if popup.width > 640 or popup.height > 640:
        popup = fit_down(popup, 640, 640)
    x = (1280 - popup.width) // 2
    y = 148
    # Keep a generous bottom margin; shift up only if the plate would clip.
    if y + popup.height > 752:
        y = 752 - popup.height
    paste(canvas, popup, (x, y))
    return canvas


def shot_hero(popup: Image.Image) -> Image.Image:
    return stack_popup(
        popup,
        "Control YouTube Music from your toolbar",
        "Play, pause, skip, seek, and like.",
    )


def shot_offline(popup: Image.Image) -> Image.Image:
    return stack_popup(
        popup,
        "Works on its own",
        "Controls still work when Ulm is not running.",
    )


def shot_player() -> Image.Image:
    canvas, draw = screenshot_canvas()
    head_h = center_text(draw, "Ulm on your Mac", 40, font(34, "semibold"), INK, 1280)
    center_text(
        draw,
        "The compact player this extension talks to.",
        40 + head_h + 12,
        font(18, "medium"),
        MUTED,
        1280,
    )
    tower = Image.open(TOWER).convert("RGBA").crop(TOWER_CROP)
    # Native 2x crop is taller than the store canvas; downsample only.
    plate = fit_down(tower, 560, 616)
    x = (1280 - plate.width) // 2
    y = 136 + (616 - plate.height) // 2
    paste(canvas, plate, (x, y))
    return canvas


def shot_privacy() -> Image.Image:
    canvas, draw = screenshot_canvas()
    mark = promo_mark(88)
    headline = "Talks only to Ulm on 127.0.0.1."
    support = "No accounts, no analytics."
    head_font = font(34, "semibold")
    support_font = font(20, "medium")
    head_box = head_font.getbbox(headline)
    support_box = support_font.getbbox(support)
    head_h = head_box[3] - head_box[1]
    support_h = support_box[3] - support_box[1]
    gap_mark, gap_copy = 32, 16
    block = mark.height + gap_mark + head_h + gap_copy + support_h
    y = (800 - block) // 2
    paste(canvas, mark, ((1280 - mark.width) // 2, y))
    center_text(draw, headline, y + mark.height + gap_mark - head_box[1], head_font, INK, 1280)
    center_text(
        draw,
        support,
        y + mark.height + gap_mark + head_h + gap_copy - support_box[1],
        support_font,
        MUTED,
        1280,
    )
    return canvas


def promo_lockup(width: int, height: int, icon: int, title: int, pitch: int, gap: int) -> Image.Image:
    """Compose at 2x, then the caller downsamples to the store size."""
    im = Image.new("RGB", (width, height), BONE)
    draw = ImageDraw.Draw(im)
    mark = promo_mark(icon)
    title_font = font(title, "semibold")
    pitch_font = font(pitch, "medium")
    word = "Ulm for YouTube Music"
    line = "Toolbar controls for YouTube Music"
    word_w = draw.textlength(word, font=title_font)
    line_w = draw.textlength(line, font=pitch_font)
    text_w = max(word_w, line_w)
    block_w = mark.width + gap + text_w
    x = int((width - block_w) / 2)
    y_mark = (height - mark.height) // 2
    paste(im, mark, (x, y_mark))
    text_x = x + mark.width + gap
    title_box = title_font.getbbox(word)
    pitch_box = pitch_font.getbbox(line)
    title_h = title_box[3] - title_box[1]
    pitch_h = pitch_box[3] - pitch_box[1]
    text_h = title_h + 10 + pitch_h
    text_y = (height - text_h) // 2 - title_box[1]
    draw.text((text_x, text_y), word, fill=INK, font=title_font)
    draw.text((text_x, text_y + title_h + 10), line, fill=MUTED, font=pitch_font)
    return im


def promo_small() -> Image.Image:
    # 2x canvas, then downsample to 440x280.
    raw = promo_lockup(880, 560, 168, 36, 20, 28)
    return downsample(raw, (440, 280))


def promo_marquee() -> Image.Image:
    raw = promo_lockup(2800, 1120, 360, 72, 36, 56)
    return downsample(raw, (1400, 560))


def save(im: Image.Image, name: str) -> None:
    dest = OUT / name
    im.save(dest, "PNG")
    print(f"wrote {dest.relative_to(ROOT)}  {im.size[0]}x{im.size[1]}")


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    PRIVACY_ICON.parent.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory(prefix="ulm-store-popups-") as tmp:
        tmp_path = Path(tmp)
        playing = render_popup("playing", tmp_path / "playing.png")
        offline = render_popup("offline", tmp_path / "offline.png")

    icon = store_icon()
    icon.save(OUT / "store-icon-128.png", "PNG")
    print(f"wrote {(OUT / 'store-icon-128.png').relative_to(ROOT)}  128x128")
    shutil.copyfile(EXT / "icons" / "icon-128.png", PRIVACY_ICON)
    print(f"wrote {PRIVACY_ICON.relative_to(ROOT)}")

    save(shot_hero(playing), "screenshot-1-hero.png")
    save(shot_offline(offline), "screenshot-2-offline.png")
    save(shot_player(), "screenshot-3-player.png")
    save(shot_privacy(), "screenshot-4-privacy.png")
    save(promo_small(), "promo-small-440x280.png")
    save(promo_marquee(), "promo-marquee-1400x560.png")

    for name in STALE:
        path = OUT / name
        if path.exists():
            path.unlink()
            print(f"removed {path.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
