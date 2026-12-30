#!/usr/bin/env python3
"""Generate Chrome Web Store images for Ulm for YouTube Music.

All type is rendered in Chrome on macOS at 2x so the popup and the store
captions use the system font a Mac user sees. Re-run after the popup
HTML/CSS/JS changes.

    python3 scripts/store_assets.py
"""
from __future__ import annotations

import importlib.util
import json
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
EXT = ROOT / "extensions" / "ytm-bridge"
OUT = ROOT / "docs" / "chrome-web-store" / "assets"
PRIVACY_ICON = ROOT / "docs" / "privacy" / "icon-128.png"
TOWER = ROOT / "docs" / "renders" / "macos" / "tower-bone-2x.png"
ICON_GEN = EXT / "scripts" / "generate_icons.py"

BONE = (235, 225, 217)
INK = (56, 52, 49)
RIM = (192, 180, 168)
# Warm secondary ink. #6f6a64 is 4.16:1 on Bone and fails 4.5:1 below 24 px.
SECONDARY = (95, 87, 79)  # #5f574f, 5.50:1 on Bone

POPUP_SANS = 'system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif'
PROMO_WORD = "Ulm for YouTube Music"
PROMO_TAG = "Play, skip, and like from your toolbar."

# tower-bone-2x.png is a 2x snapshot on a near-white field with 96 px pad.
TOWER_CROP = (192, 192, 1292, 1584)

STALE = (
    "screenshot-1-popup.png",
    "screenshot-2-player.png",
    "screenshot-3-setup.png",
    "screenshot-4-privacy.png",
    "screenshot-5-states.png",
)

STORE_TYPE_CSS = """
html, body {
  -webkit-font-smoothing: antialiased;
  -moz-osx-font-smoothing: grayscale;
  font-synthesis: none;
}
"""


def chrome_bin() -> str:
    mac = Path("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
    if mac.is_file():
        return str(mac)
    for name in (
        "google-chrome",
        "google-chrome-stable",
        "chromium",
        "chromium-browser",
        "Google Chrome",
    ):
        path = shutil.which(name)
        if path:
            return path
    raise SystemExit("Chrome is required to render the store art")


def _run_chrome(args: list[str], dest: Path | None = None) -> None:
    proc = subprocess.Popen(args, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    try:
        deadline = time.time() + 20
        last_size = -1
        stable = 0
        while time.time() < deadline:
            if dest is not None and dest.is_file() and dest.stat().st_size > 0:
                size = dest.stat().st_size
                if size == last_size:
                    stable += 1
                    if stable >= 2:
                        break
                else:
                    stable = 0
                    last_size = size
            if proc.poll() is not None:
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


def chrome_screenshot(url: str, dest: Path, width: int, height: int) -> Image.Image:
    """Capture a page at 2x. Headless Chrome writes the PNG, then often hangs."""
    dest.parent.mkdir(parents=True, exist_ok=True)
    if dest.exists():
        dest.unlink()
    with tempfile.TemporaryDirectory(prefix="ulm-store-chrome-", ignore_cleanup_errors=True) as profile:
        cmd = [
            chrome_bin(),
            "--headless=new",
            "--disable-gpu",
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
        _run_chrome(cmd, dest)
    if not dest.is_file() or dest.stat().st_size == 0:
        raise SystemExit(f"Chrome did not write {dest}")
    im = Image.open(dest).convert("RGB")
    if im.size != (width * 2, height * 2):
        raise SystemExit(f"Chrome wrote {im.size}, expected {(width * 2, height * 2)}")
    return im


def chrome_dump(url: str) -> str:
    with tempfile.TemporaryDirectory(prefix="ulm-store-chrome-", ignore_cleanup_errors=True) as profile:
        cmd = [
            chrome_bin(),
            "--headless=new",
            "--disable-gpu",
            "--no-first-run",
            "--no-default-browser-check",
            f"--user-data-dir={profile}",
            "--virtual-time-budget=1500",
            "--dump-dom",
            url,
        ]
        proc = subprocess.run(cmd, check=False, capture_output=True, text=True, timeout=60)
    if proc.returncode != 0 or not proc.stdout.strip():
        raise SystemExit("Chrome did not dump the font probe")
    return proc.stdout


def resolved_system_font() -> str:
    """Name the macOS system face Chrome uses for system-ui."""
    proc = subprocess.run(
        [
            "osascript",
            "-l",
            "JavaScript",
            "-e",
            'ObjC.import("AppKit"); var f=$.NSFont.systemFontOfSize(16);'
            ' f.displayName.js + " (" + f.fontName.js + ", " + f.familyName.js + ")"',
        ],
        check=False,
        capture_output=True,
        text=True,
        timeout=10,
    )
    name = proc.stdout.strip()
    if proc.returncode != 0 or not name:
        raise SystemExit("could not read the macOS system font name")
    return name


def report_font(tmp: Path) -> dict[str, object]:
    html = tmp / "font-probe.html"
    html.write_text(
        f"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><style>
{STORE_TYPE_CSS}
body {{ margin: 0; font-family: {POPUP_SANS}; font-weight: 600; }}
</style></head>
<body>
<script>
const sample = document.body;
const style = getComputedStyle(sample);
document.body.textContent = "ULMFONT" + JSON.stringify({{
  family: style.fontFamily,
  weight: style.fontWeight,
  smoothing: style.webkitFontSmoothing || "",
  synthesis: style.fontSynthesis || "",
  regular: document.fonts.check('400 16px -apple-system'),
  medium: document.fonts.check('500 16px -apple-system'),
  semibold: document.fonts.check('600 16px -apple-system')
}});
</script>
</body></html>
""",
        encoding="utf-8",
    )
    dom = chrome_dump(html.resolve().as_uri())
    marker = dom.find("ULMFONT")
    if marker < 0:
        raise SystemExit(f"font probe returned no JSON: {dom[:200]}")
    start = dom.find("{", marker)
    end = dom.find("}", start)
    if start < 0 or end < 0:
        raise SystemExit(f"font probe returned no JSON: {dom[:200]}")
    info = json.loads(dom[start : end + 1])
    info["resolved"] = resolved_system_font()
    if not info.get("regular") or not info.get("medium") or not info.get("semibold"):
        raise SystemExit(f"required system weights are missing: {info}")
    print(
        "font: {resolved}  stack={family}  weights 400/500/600 real  smoothing={smoothing}  synthesis={synthesis}".format(
            **info
        )
    )
    return info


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


def render_popup(preview: str, dest: Path, ext: Path) -> Image.Image:
    url = (ext / "popup.html").resolve().as_uri() + f"?preview={preview}"
    raw = dest.with_name(dest.stem + "-raw.png")
    shot = chrome_screenshot(url, raw, 272, 720)
    cropped = crop_popup(shot)
    cropped.save(dest, "PNG")
    return cropped


def stage_extension(tmp: Path) -> Path:
    staged = tmp / "ext"
    shutil.copytree(EXT, staged)
    css = staged / "popup.css"
    css.write_text(css.read_text(encoding="utf-8") + "\n" + STORE_TYPE_CSS, encoding="utf-8")
    return staged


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


def write_page(path: Path, css: str, body: str, width: int, height: int) -> None:
    path.write_text(
        f"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><style>
html, body {{
  margin: 0;
  width: {width}px;
  height: {height}px;
  background: #ebe1d9;
  overflow: hidden;
  font-family: {POPUP_SANS};
  -webkit-font-smoothing: antialiased;
  -moz-osx-font-smoothing: grayscale;
  font-synthesis: none;
}}
{css}
</style></head>
<body>
{body}
</body></html>
""",
        encoding="utf-8",
    )


def render_page(tmp: Path, name: str, css: str, body: str, width: int, height: int) -> Image.Image:
    html = tmp / f"{name}.html"
    write_page(html, css, body, width, height)
    raw = chrome_screenshot(html.resolve().as_uri(), tmp / f"{name}-2x.png", width, height)
    return downsample(raw, (width, height))


def shot_stack(tmp: Path, name: str, popup: Path | None, headline: str, support: str, art: Path | None = None) -> Image.Image:
    """Headline, subhead, then the product. Gaps follow the type size."""
    art_path = popup if popup is not None else art
    if art_path is None:
        raise SystemExit("screenshot needs a product image")
    im = Image.open(art_path)
    # Popup captures are 2x bitmaps. Show them at that pixel size on the
    # 1280 canvas, matching the previous store layout. The tower plate is
    # already fitted to store pixels. Shrink only when the required gaps
    # would otherwise clip the product.
    css_w, css_h = im.size
    # Popup shots are centered as a group. The tower keeps the previous top pad.
    popup_shot = popup is not None
    max_h = 800 - 48 - 40 - 4 - 28 - 28 - 32
    if css_h > max_h:
        scale = max_h / css_h
        css_w = max(1, round(css_w * scale))
        css_h = max_h
    stage_place = (
        "justify-content: center; padding-bottom: 8px;"
        if popup_shot
        else "padding-top: 48px;"
    )
    css = f"""
.stage {{
  width: 1280px;
  height: 800px;
  display: flex;
  flex-direction: column;
  align-items: center;
  {stage_place}
  box-sizing: border-box;
}}
h1 {{
  margin: 0;
  max-width: 920px;
  color: #383431;
  font-size: 32px;
  font-weight: 600;
  line-height: 1.15;
  letter-spacing: -0.02em;
  text-align: center;
  text-wrap: balance;
}}
p {{
  margin: 4px 0 0;
  color: #5f574f;
  font-size: 18px;
  font-weight: 400;
  line-height: 1.35;
  letter-spacing: 0;
  text-align: center;
}}
img {{
  display: block;
  width: {css_w}px;
  height: {css_h}px;
  margin-top: 28px;
}}
"""
    body = f'<div class="stage"><h1>{headline}</h1><p>{support}</p><img src="{art_path.resolve().as_uri()}" alt=""></div>'
    return render_page(tmp, name, css, body, 1280, 800)


def tower_plate(tmp: Path) -> Path:
    tower = Image.open(TOWER).convert("RGBA").crop(TOWER_CROP)
    plate = fit_down(tower, 560, 616)
    # Store canvas is 1x. Keep the tower at the fitted store size.
    dest = tmp / "tower.png"
    plate.save(dest, "PNG")
    return dest


def promo_marquee(tmp: Path, popup: Path) -> Image.Image:
    im = Image.open(popup)
    # Natural popup size is the 1x CSS size. Show it at 1.1x.
    nat_w = im.width / 2
    nat_h = im.height / 2
    css_w = round(nat_w * 1.1)
    css_h = round(nat_h * 1.1)
    css = f"""
.stage {{
  width: 1400px;
  height: 560px;
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 40px;
}}
img {{
  display: block;
  width: {css_w}px;
  height: {css_h}px;
}}
.copy {{
  display: flex;
  flex-direction: column;
  align-items: flex-start;
}}
h1 {{
  margin: 0;
  color: #383431;
  font-size: 40px;
  font-weight: 600;
  line-height: 1.12;
  letter-spacing: -0.02em;
  text-align: left;
}}
p {{
  margin: 4px 0 0;
  color: #5f574f;
  font-size: 22px;
  font-weight: 400;
  line-height: 1.2;
  letter-spacing: 0;
  text-align: left;
}}
"""
    body = (
        f'<div class="stage"><img src="{popup.resolve().as_uri()}" alt="">'
        f'<div class="copy"><h1>{PROMO_WORD}</h1><p>{PROMO_TAG}</p></div></div>'
    )
    tile = render_page(tmp, "marquee", css, body, 1400, 560)
    print(
        f"  marquee: popup {css_w}x{css_h} (1.1x), word 40px, tag 22px, "
        "popup gap 40px, text gap 4px"
    )
    return tile


def promo_small(tmp: Path) -> Image.Image:
    disc = load_disc()
    mark = tmp / "mark.png"
    disc.resize((160, 160), Image.Resampling.LANCZOS).save(mark, "PNG")
    # One line at 24 px if the name stays at least 20 px and the group fits.
    css = """
.stage {
  width: 440px;
  height: 280px;
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 16px;
}
img { display: block; width: 80px; height: 80px; }
h1 {
  margin: 0;
  color: #383431;
  font-size: 24px;
  font-weight: 600;
  line-height: 1.12;
  letter-spacing: -0.01em;
  white-space: nowrap;
}
"""
    body = (
        f'<div class="stage"><img src="{mark.resolve().as_uri()}" alt="">'
        f"<h1>{PROMO_WORD}</h1></div>"
    )
    tile = render_page(tmp, "small", css, body, 440, 280)
    print("  small: mark 80px, wordmark 24px, gap 16px, no tagline")
    return tile


def save(im: Image.Image, name: str) -> None:
    dest = OUT / name
    im.save(dest, "PNG")
    print(f"wrote {dest.relative_to(ROOT)}  {im.size[0]}x{im.size[1]}")


def main() -> None:
    if sys.platform != "darwin":
        raise SystemExit("store art must be rendered on macOS so Chrome uses the system font")

    OUT.mkdir(parents=True, exist_ok=True)
    PRIVACY_ICON.parent.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory(prefix="ulm-store-") as tmp:
        tmp_path = Path(tmp)
        report_font(tmp_path)
        ext = stage_extension(tmp_path)
        playing = render_popup("playing", tmp_path / "playing.png", ext)
        offline = render_popup("offline", tmp_path / "offline.png", ext)
        tower = tower_plate(tmp_path)

        icon = store_icon()
        icon.save(OUT / "store-icon-128.png", "PNG")
        print(f"wrote {(OUT / 'store-icon-128.png').relative_to(ROOT)}  128x128")
        shutil.copyfile(EXT / "icons" / "icon-128.png", PRIVACY_ICON)
        print(f"wrote {PRIVACY_ICON.relative_to(ROOT)}")

        save(
            shot_stack(
                tmp_path,
                "hero",
                tmp_path / "playing.png",
                "Control YouTube Music from your toolbar",
                "Play, pause, skip, seek, and like.",
            ),
            "screenshot-1-hero.png",
        )
        save(
            shot_stack(
                tmp_path,
                "offline",
                tmp_path / "offline.png",
                "Works on its own",
                "Controls still work when Ulm is not running.",
            ),
            "screenshot-2-offline.png",
        )
        save(
            shot_stack(
                tmp_path,
                "player",
                None,
                "Ulm on your Mac",
                "The compact player this extension talks to.",
                art=tower,
            ),
            "screenshot-3-player.png",
        )
        # Three screenshots. A privacy frame repeated the offline popup and
        # added only a headline; the Privacy link is already on shots 1 and 2.
        save(promo_small(tmp_path), "promo-small-440x280.png")
        save(promo_marquee(tmp_path, tmp_path / "playing.png"), "promo-marquee-1400x560.png")

    for name in STALE:
        path = OUT / name
        if path.exists():
            path.unlink()
            print(f"removed {path.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
