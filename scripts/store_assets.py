#!/usr/bin/env python3
"""Generate Chrome Web Store images for Ulm for YouTube Music.

Renders the real popup in headless Chrome at 2x, then composites those
shots with the macOS tower proof. Promo tiles are a Chrome lockup on Bone,
rendered at 2x and downsampled. Re-run after the popup HTML/CSS/JS changes.

    python3 scripts/store_assets.py
    python3 scripts/store_assets.py --promos-only
"""
from __future__ import annotations

import argparse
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

# Same stack as extensions/ytm-bridge/popup.css.
POPUP_SANS = 'system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif'
PROMO_WORD = "Ulm for YouTube Music"
PROMO_TAG = "Play, skip, and like from your toolbar."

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


def chrome_screenshot(url: str, dest: Path, width: int, height: int) -> Image.Image:
    """Capture a page at 2x. Headless Chrome writes the PNG, then often hangs."""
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
            f"--window-size={width},{height}",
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
    im = Image.open(dest).convert("RGB")
    if im.size != (width * 2, height * 2):
        raise SystemExit(f"Chrome wrote {im.size}, expected {(width * 2, height * 2)}")
    return im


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


def _not_bone(c: tuple[int, int, int], thr: int = 18) -> bool:
    return sum(abs(c[i] - BONE[i]) for i in range(3)) > thr


def _dark(c: tuple[int, int, int]) -> bool:
    return c[0] < 100 and c[1] < 100 and c[2] < 100


def _muted(c: tuple[int, int, int]) -> bool:
    return 70 < c[0] < 170 and abs(c[0] - c[1]) < 24 and _not_bone(c, 36)


def _bbox(
    im: Image.Image,
    pred,
    box: tuple[int, int, int, int] | None = None,
) -> tuple[int, int, int, int]:
    px = im.load()
    x0, y0, x1, y1 = box if box else (0, 0, im.width, im.height)
    xs: list[int] = []
    ys: list[int] = []
    for y in range(y0, y1):
        for x in range(x0, x1):
            if pred(px[x, y]):
                xs.append(x)
                ys.append(y)
    if not xs:
        raise SystemExit("promo probe found no ink")
    return min(xs), min(ys), max(xs) + 1, max(ys) + 1


def _half(box: tuple[int, int, int, int]) -> tuple[float, float, float, float]:
    return (box[0] / 2, box[1] / 2, box[2] / 2, box[3] / 2)


def _promo_page(body: str, width: int, height: int) -> str:
    return f"""<!DOCTYPE html>
<html><head><meta charset="utf-8"><style>
html,body{{margin:0;width:{width}px;height:{height}px;background:#ebe1d9;overflow:hidden}}
.s{{position:absolute;font-family:{POPUP_SANS};letter-spacing:0;white-space:nowrap;margin:0;padding:0}}
img{{position:absolute;display:block}}
</style></head><body>
{body}
</body></html>
"""


def _write_html(path: Path, body: str, width: int, height: int) -> None:
    path.write_text(_promo_page(body, width, height), encoding="utf-8")


def _measure_run(
    tmp: Path,
    name: str,
    text: str,
    size: int,
    weight: int,
    color: str,
    pred,
) -> dict[str, float]:
    origin = 40
    html = tmp / f"{name}.html"
    _write_html(
        html,
        (
            f'<div class="s" style="left:{origin}px;top:{origin}px;font-size:{size}px;'
            f'line-height:{size + 8}px;font-weight:{weight};color:{color}">{text}</div>'
        ),
        1200,
        160,
    )
    shot = chrome_screenshot(html.resolve().as_uri(), tmp / f"{name}.png", 1200, 160)
    x0, y0, x1, y1 = _half(_bbox(shot, pred))
    return {
        "cap": y0 - origin,
        "bottom": y1 - origin,
        "left": x0 - origin,
        "width": x1 - x0,
        "height": y1 - y0,
    }


def _measure_icon(tmp: Path, disc_name: str, icon: int) -> dict[str, float]:
    origin = 20
    html = tmp / f"icon-{icon}.html"
    _write_html(
        html,
        (
            f'<img src="{disc_name}" style="left:{origin}px;top:{origin}px;'
            f'width:{icon}px;height:{icon}px">'
        ),
        icon + 40,
        icon + 40,
    )
    shot = chrome_screenshot(
        html.resolve().as_uri(), tmp / f"icon-{icon}.png", icon + 40, icon + 40
    )
    disc = _half(_bbox(shot, _not_bone))
    grille = _half(_bbox(shot, _dark))
    return {
        "disc_l": disc[0] - origin,
        "disc_t": disc[1] - origin,
        "disc_r": disc[2] - origin,
        "disc_b": disc[3] - origin,
        "grille_top": grille[1] - origin,
        "grille_bot": grille[3] - origin,
    }


def promo_tile(
    tmp: Path,
    width: int,
    height: int,
    icon: int,
    word_size: int,
    tag_size: int,
    gap_icon: int,
    gap_text: int,
) -> Image.Image:
    """Chrome lockup at 2x, then Lanczos down to the store size.

    Gaps are 8 px grid values. The wordmark cap and tagline baseline are
    centered on the grille so they sit on the top and bottom rows.
    """
    disc = load_disc()
    disc.resize((icon * 2, icon * 2), Image.Resampling.LANCZOS).save(tmp / f"disc-{icon}.png")
    word = _measure_run(tmp, f"word-{word_size}", PROMO_WORD, word_size, 600, "#383431", _dark)
    tag = _measure_run(tmp, f"tag-{tag_size}", PROMO_TAG, tag_size, 400, "#6f6a64", _muted)
    tag_base = _measure_run(
        tmp, f"tagbase-{tag_size}", "toolbar", tag_size, 400, "#6f6a64", _muted
    )
    mark = _measure_icon(tmp, f"disc-{icon}.png", icon)

    disc_w = mark["disc_r"] - mark["disc_l"]
    disc_h = mark["disc_b"] - mark["disc_t"]
    icon_top = (height - disc_h) / 2 - mark["disc_t"]
    grille_top = icon_top + mark["grille_top"]
    grille_bot = icon_top + mark["grille_bot"]
    grille_span = grille_bot - grille_top

    word_span = word["bottom"] - word["cap"]
    tag_span = tag_base["bottom"] - tag["cap"]
    text_span = word_span + gap_text + tag_span
    cap = grille_top + (grille_span - text_span) / 2
    word_top = cap - word["cap"]
    tag_top = cap + word_span + gap_text - tag["cap"]

    text_w = max(word["width"], tag["width"])
    group_w = disc_w + gap_icon + text_w
    group_left = (width - group_w) / 2
    icon_left = group_left - mark["disc_l"]
    ink_left = group_left + disc_w + gap_icon
    word_left = ink_left - word["left"]
    tag_left = ink_left - tag["left"]

    html = tmp / f"promo-{width}x{height}.html"
    _write_html(
        html,
        (
            f'<img src="disc-{icon}.png" style="left:{icon_left:.3f}px;top:{icon_top:.3f}px;'
            f'width:{icon}px;height:{icon}px">'
            f'<div class="s" style="left:{word_left:.3f}px;top:{word_top:.3f}px;'
            f'font-size:{word_size}px;line-height:{word_size + 8}px;font-weight:600;'
            f'color:#383431">{PROMO_WORD}</div>'
            f'<div class="s" style="left:{tag_left:.3f}px;top:{tag_top:.3f}px;'
            f'font-size:{tag_size}px;line-height:{tag_size + 8}px;font-weight:400;'
            f'color:#6f6a64">{PROMO_TAG}</div>'
        ),
        width,
        height,
    )
    raw = chrome_screenshot(
        html.resolve().as_uri(), tmp / f"promo-{width}x{height}-2x.png", width, height
    )
    tile = downsample(raw, (width, height))
    _check_promo(tile, gap_icon, gap_text, width)
    print(
        f"  {width}x{height}: icon {icon}px, word {word_size}px, tag {tag_size}px, "
        f"icon gap {gap_icon}px, text gap {gap_text}px, group {group_w:.1f}px "
        f"({group_w / width:.1%})"
    )
    return tile


def _check_promo(im: Image.Image, gap_icon: int, gap_text: int, width: int) -> None:
    px = im.load()
    xs: list[int] = []
    ys: list[int] = []
    verm: list[tuple[int, int]] = []
    for y in range(im.height):
        for x in range(im.width):
            c = px[x, y]
            if _not_bone(c):
                xs.append(x)
                ys.append(y)
            if c[0] > 180 and c[1] < 110 and c[2] < 90:
                verm.append((x, y))
    if not xs or not verm:
        raise SystemExit("promo tile is missing the lockup or the vermilion dot")
    left, top, right, bottom = min(xs), min(ys), max(xs), max(ys)
    if abs((left + right) / 2 - im.width / 2) > 1.5 or abs((top + bottom) / 2 - im.height / 2) > 1.5:
        raise SystemExit(
            f"promo group is off-center: {(left + right) / 2}, {(top + bottom) / 2}"
        )
    span = right - left + 1
    ratio = span / width
    if width == 1400 and not 0.55 <= ratio <= 0.65:
        raise SystemExit(f"marquee group width {ratio:.1%} is outside 55-65%")
    if width == 440 and not 0.80 <= ratio <= 0.85:
        raise SystemExit(f"small group width {ratio:.1%} is outside 80-85%")

    # Icon occupies the left run; text starts after the first empty columns.
    cols = [any(_not_bone(px[x, y]) for y in range(im.height)) for x in range(im.width)]
    icon_right = left
    x = left
    while x <= right and cols[x]:
        icon_right = x
        x += 1
    text_left = x
    while text_left <= right and not cols[text_left]:
        text_left += 1
    measured_icon_gap = text_left - icon_right - 1
    if abs(measured_icon_gap - gap_icon) > 2:
        raise SystemExit(f"icon gap {measured_icon_gap}px, expected {gap_icon}px")

    def row_darkest(y: int) -> int:
        return min(px[x, y][0] for x in range(text_left, right + 1))

    def row_muted(y: int) -> int:
        return sum(1 for x in range(text_left, right + 1) if _muted(px[x, y]))

    word_rows = [y for y in range(im.height) if row_darkest(y) < 80]
    if not word_rows:
        raise SystemExit("promo tile is missing the wordmark")
    word_bottom = max(word_rows)
    # The row under a descender is anti-aliased ink, not the tagline.
    tag_rows = [
        y
        for y in range(word_bottom + 2, im.height)
        if row_muted(y) >= 8 and row_darkest(y) < 170
    ]
    if not tag_rows:
        raise SystemExit("promo tile is missing the tagline")
    measured_text_gap = min(tag_rows) - word_bottom - 1
    if measured_text_gap < gap_text - 1:
        raise SystemExit(f"text gap {measured_text_gap}px, expected {gap_text}px")
    if min(vx for vx, _ in verm) < left or max(vx for vx, _ in verm) > icon_right:
        raise SystemExit("vermilion appears outside the mark")


def promo_small(tmp: Path) -> Image.Image:
    # Horizontal lockup. 22/13 stays legible, so the mark stays beside the type.
    return promo_tile(tmp, 440, 280, 96, 22, 13, 24, 8)


def promo_marquee(tmp: Path) -> Image.Image:
    return promo_tile(tmp, 1400, 560, 320, 48, 28, 48, 64)


def save(im: Image.Image, name: str) -> None:
    dest = OUT / name
    im.save(dest, "PNG")
    print(f"wrote {dest.relative_to(ROOT)}  {im.size[0]}x{im.size[1]}")


def write_promos() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="ulm-store-promos-") as tmp:
        tmp_path = Path(tmp)
        save(promo_small(tmp_path), "promo-small-440x280.png")
        save(promo_marquee(tmp_path), "promo-marquee-1400x560.png")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--promos-only",
        action="store_true",
        help="rewrite only the two promo tiles; leave screenshots untouched",
    )
    args = parser.parse_args()
    if args.promos_only:
        write_promos()
        return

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
    write_promos()

    for name in STALE:
        path = OUT / name
        if path.exists():
            path.unlink()
            print(f"removed {path.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
