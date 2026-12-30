#!/usr/bin/env python3
"""Final Ulm app icon, based on v4 variant D.

The 7 x 5 grille keeps its 50 px dots. Pitch is reduced slightly from 92 to 90 px
and the grille is raised so the bottom margin matches the side margins and the
bottom corner dots clear the squircle's curve.

The squircle silhouette and soft shadow come from the approved base image.
Usage: python3 generate_icons.py
"""
from PIL import Image, ImageDraw, ImageFilter, ImageFont
import numpy as np, os, math, struct, shutil, subprocess

HERE = os.path.dirname(os.path.abspath(__file__))
MASTER = os.path.join(HERE, "ulm-icon-base.png")
if not os.path.exists(MASTER):
    raise SystemExit(f"missing base silhouette: {MASTER}")
SS = 4

BONE = (235, 225, 217)
GRILLE = (56, 52, 49)
VERM = (228, 60, 25)
RIM = (192, 180, 168)
RIM_W = 7

def dot(d, cx, cy, dia, fill):
    r = dia / 2 * SS
    d.ellipse([cx * SS - r, cy * SS - r, cx * SS + r, cy * SS + r], fill=fill)


def grid(cols, rows, pitch, cx, cy):
    xs = [cx + (i - (cols - 1) / 2) * pitch for i in range(cols)]
    ys = [cy + (j - (rows - 1) / 2) * pitch for j in range(rows)]
    return [(x, y, i, j) for j, y in enumerate(ys) for i, x in enumerate(xs)]


def finish(img):
    img = img.resize((1024, 1024), Image.LANCZOS)
    master = Image.open(MASTER).convert("RGBA")
    ma = np.array(master).astype(np.float32)
    body = (ma[..., 3] >= 250).astype(np.uint8) * 255
    k = RIM_W * 2 + 1
    inner = np.array(Image.fromarray(body).filter(ImageFilter.MinFilter(k))).astype(np.float32) / 255.0
    inner = np.array(Image.fromarray((inner * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(2.0))).astype(np.float32) / 255.0
    arr = np.array(img).astype(np.float32)
    t = (1.0 - inner)[..., None] * 0.85
    arr = arr * (1 - t) + np.array(RIM, dtype=np.float32) * t
    out = np.array(Image.fromarray(arr.clip(0, 255).astype(np.uint8)).convert("RGBA")).astype(np.float32)
    inside = ma[..., 3] >= 128
    res = ma.copy()
    res[inside, :3] = out[inside, :3]
    res[..., 3] = ma[..., 3]
    return Image.fromarray(res.clip(0, 255).astype(np.uint8), "RGBA")


# Vermilion centers sit symmetrically in the top-right corner, with equal
# clearance to the curved top and right edges.
VERM_MAIN = (766, 258)
VERM_SMALL = (768, 256)


def render(small=False):
    img = Image.new("RGB", (1024 * SS, 1024 * SS), BONE)
    d = ImageDraw.Draw(img)
    if small:
        dot(d, *VERM_SMALL, 148, VERM)
        for x, y, i, j in grid(4, 3, 150, 512, 590):
            dot(d, x, y, 88, GRILLE)
    else:
        dot(d, *VERM_MAIN, 104, VERM)
        for x, y, i, j in grid(7, 5, 90, 512, 598):
            dot(d, x, y, 50, GRILLE)
    return finish(img)


FONT = "/usr/share/fonts/truetype/sand-box/google/Geist/Geist-VariableFont_wght.ttf"
DOCK = (24, 26, 31)
INK = (236, 232, 226)
MUTED = (164, 160, 154)

def font(size, weight=500):
    f = ImageFont.truetype(FONT, size)
    try:
        f.set_variation_by_axes([weight])
    except Exception:
        pass
    return f


def placeholder(size, color):
    im = Image.new("RGBA", (size * 4, size * 4), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    m = size * 4 * 100 / 1024
    d.rounded_rectangle([m, m, size * 4 - m - 1, size * 4 - m - 1], radius=size * 4 * 0.185, fill=color)
    return im.resize((size, size), Image.LANCZOS)


def wrap(d, text, fnt, width):
    lines, line = [], ""
    for w in text.split():
        trial = (line + " " + w).strip()
        if d.textlength(trial, font=fnt) > width and line:
            lines.append(line)
            line = w
        else:
            line = trial
    if line:
        lines.append(line)
    return lines



ICONSET = [
    ("icon_16x16.png", 16, b"icp4", True),
    ("icon_16x16@2x.png", 32, b"ic11", True),
    ("icon_32x32.png", 32, b"icp5", False),
    ("icon_32x32@2x.png", 64, b"ic12", False),
    ("icon_128x128.png", 128, b"ic07", False),
    ("icon_128x128@2x.png", 256, b"ic13", False),
    ("icon_256x256.png", 256, b"ic08", False),
    ("icon_256x256@2x.png", 512, b"ic14", False),
    ("icon_512x512.png", 512, b"ic09", False),
    ("icon_512x512@2x.png", 1024, b"ic10", False),
]


def down(im, size):
    return im.copy() if im.size == (size, size) else im.resize((size, size), Image.Resampling.LANCZOS)


def _paint_if_opaque(img, x, y, color):
    if 0 <= x < img.size[0] and 0 <= y < img.size[1] and img.getpixel((x, y))[3] > 40:
        img.putpixel((x, y), color)


def _cover_marks(img, bone):
    """Replace muddy downscaled grille and vermilion with bone so dots can be redrawn."""
    px = img.load()
    w, h = img.size
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            if a < 40:
                continue
            dark = r < 90 and g < 90 and b < 90
            verm = r > 180 and g < 110 and b < 90
            if dark or verm:
                px[x, y] = bone


def render_16():
    """Pixel-aligned 16 px cut: heavier 4×3 grille, vermilion in the top-right."""
    src = render(True).resize((16, 16), Image.Resampling.LANCZOS)
    bone = BONE + (255,)
    grille = GRILLE + (255,)
    verm = VERM + (255,)
    _cover_marks(src, bone)
    # 4×3 of 1 px dots, optically centred in the squircle.
    for j, y in enumerate((8, 10, 12)):
        for i, x in enumerate((3, 6, 9, 12)):
            _paint_if_opaque(src, x, y, grille)
    for dx, dy in ((0, 0), (1, 0), (0, 1), (1, 1)):
        _paint_if_opaque(src, 12 + dx, 3 + dy, verm)
    return src


def render_32():
    """Pixel-aligned 32 px cut of the 7×5 master, vermilion at the scaled (766, 258)."""
    src = render(False).resize((32, 32), Image.Resampling.LANCZOS)
    bone = BONE + (255,)
    grille = GRILLE + (255,)
    verm = VERM + (255,)
    _cover_marks(src, bone)
    # 2×2 dots, pitch 3. 7 columns span x=6..25; 5 rows span y=15..28.
    for j in range(5):
        for i in range(7):
            x0 = 6 + i * 3
            y0 = 15 + j * 3
            for dy in range(2):
                for dx in range(2):
                    _paint_if_opaque(src, x0 + dx, y0 + dy, grille)
    # 766/1024*32 ≈ 23.9, 258/1024*32 ≈ 8.1 → 3×3 block at (23, 7).
    for dy in range(3):
        for dx in range(3):
            if dx == 1 or dy == 1 or (dx, dy) in ((0, 0), (2, 0), (0, 2), (2, 2)):
                _paint_if_opaque(src, 23 + dx, 7 + dy, verm)
    return src


def write_icns(iconset, out):
    # Pack the exact iconset PNGs so the 32 px retina and non-retina cuts stay distinct.
    chunks = b""
    for name, _, code, _ in ICONSET:
        with open(os.path.join(iconset, name), "rb") as f:
            data = f.read()
        chunks += code + struct.pack(">I", len(data) + 8) + data
    with open(out, "wb") as f:
        f.write(b"icns" + struct.pack(">I", len(chunks) + 8) + chunks)


def measure(im, small=False):
    """Measure grille margins against the squircle body."""
    a = np.array(im)
    body = a[..., 3] >= 128
    ys, xs = np.where(body)
    if small:
        cols, rows, pitch, cy, dia, red_bottom = 4, 3, 150, 590, 88, VERM_SMALL[1] + 74
    else:
        cols, rows, pitch, cy, dia, red_bottom = 7, 5, 90, 598, 50, VERM_MAIN[1] + 52
    r = dia / 2
    left = 512 - (cols - 1) / 2 * pitch
    right = 512 + (cols - 1) / 2 * pitch
    top = cy - (rows - 1) / 2 * pitch
    bottom = cy + (rows - 1) / 2 * pitch
    p = np.pad(body, 1, constant_values=False)
    inner = body & p[:-2, 1:-1] & p[2:, 1:-1] & p[1:-1, :-2] & p[1:-1, 2:]
    by, bx = np.where(body & ~inner)
    corner = min(
        float(np.sqrt((bx + .5 - x) ** 2 + (by + .5 - bottom) ** 2).min() - r)
        for x in (left, right)
    )
    return {
        "left": left - r - int(xs.min()),
        "right": int(xs.max()) + 1 - (right + r),
        "bottom": int(ys.max()) + 1 - (bottom + r),
        "corner": round(corner, 1),
        "vermilion_gap": top - r - red_bottom,
    }


def preview(main, small, tuned_16=None, tuned_32=None):
    old_dir = os.path.join(HERE, "previous-final")
    old_p = os.path.join(old_dir, "ulm-icon-1024.png")
    old_s = os.path.join(old_dir, "ulm-icon-small-1024.png")
    if not (os.path.exists(old_p) and os.path.exists(old_s)):
        print("previous final not found; skipping comparison preview")
        return
    old = Image.open(old_p).convert("RGBA")
    old_small = Image.open(old_s).convert("RGBA")

    W, H = 1320, 1130
    sheet = Image.new("RGB", (W, H), (18, 19, 22))
    d = ImageDraw.Draw(sheet)
    d.text((48, 36), "Ulm icon — final D", fill=INK, font=font(38, 600))
    d.text((48, 88), "The vermilion dot is lowered so its distance to the curved top and right edges is equal. The grille is unchanged.",
           fill=MUTED, font=font(20, 400))

    columns = [
        ("Previous final", old, old_small, 48),
        ("New final", main, small, 684),
    ]
    ph = [(112, 116, 124), (196, 196, 194), (58, 60, 65)]
    for title, im, sm, x0 in columns:
        cw = 588
        d.rounded_rectangle([x0, 136, x0 + cw, H - 40], radius=20, fill=(26, 27, 31))
        d.text((x0 + 28, 154), title, fill=INK, font=font(26, 600))
        big = down(im, 512)
        sheet.paste(big, (x0 + (cw - 512)//2, 190), big)

        y = 718
        positions = [(128, 36), (64, 208), (32, 326), (16, 420)]
        for sz, off in positions:
            if title == "New final" and sz == 16 and tuned_16 is not None:
                t = tuned_16
            elif title == "New final" and sz == 32 and tuned_32 is not None:
                t = tuned_32
            else:
                src = sm if sz == 16 else im
                t = down(src, sz)
            px = x0 + off
            sheet.paste(t, (px, y + (128-sz)//2), t)
            label = f"{sz} px"
            f = font(16, 500)
            tw = d.textlength(label, font=f)
            d.text((px + (sz-tw)/2, y + 134), label, fill=MUTED, font=f)

        # Enlarged 16 px cut beside the true-size ladder.
        z = down(sm, 16).resize((96, 96), Image.Resampling.NEAREST)
        zx = x0 + 468
        sheet.paste(z, (zx, y + 16), z)
        label = "16 px ×6"
        f = font(16, 500)
        d.text((zx + (96-d.textlength(label, font=f))/2, y + 134), label, fill=MUTED, font=f)

        dy = 890
        d.rounded_rectangle([x0 + 20, dy, x0 + cw - 20, dy + 174], radius=22, fill=(38, 40, 46))
        seq = [placeholder(64, ph[0]), placeholder(64, ph[1]), down(im, 64), placeholder(64, ph[2])]
        x = x0 + 38
        for t in seq:
            sheet.paste(t, (x, dy + 34), t)
            x += 76
        d.line([x0 + 350, dy + 28, x0 + 350, dy + 126], fill=(70, 72, 78), width=1)
        retina = down(im, 128)
        sheet.paste(retina, (x0 + 396, dy + 8), retina)
        for label, cx in [("Dock 64 px", x0 + 184), ("Retina 128 px", x0 + 460)]:
            f = font(15, 500)
            d.text((cx-d.textlength(label, font=f)/2, dy + 146), label, fill=MUTED, font=f)

    out = os.path.join(HERE, "preview.png")
    sheet.save(out)
    print("wrote", out)


def main():
    os.makedirs(HERE, exist_ok=True)
    im = render(False)
    sm = render(True)
    im.save(os.path.join(HERE, "ulm-icon-1024.png"))
    sm.save(os.path.join(HERE, "ulm-icon-small-1024.png"))

    iconset = os.path.join(HERE, "Ulm.iconset")
    os.makedirs(iconset, exist_ok=True)
    tuned_16 = render_16()
    tuned_32 = render_32()
    tuned_16.save(os.path.join(HERE, "ulm-icon-16.png"))
    tuned_32.save(os.path.join(HERE, "ulm-icon-32.png"))
    for name, size, _, use_small in ICONSET:
        if name == "icon_16x16.png":
            tuned_16.save(os.path.join(iconset, name))
        elif name == "icon_32x32.png":
            tuned_32.save(os.path.join(iconset, name))
        else:
            down(sm if use_small else im, size).save(os.path.join(iconset, name))

    icns = os.path.join(HERE, "Ulm.icns")
    if shutil.which("iconutil"):
        subprocess.run(["iconutil", "-c", "icns", iconset, "-o", icns], check=True)
    else:
        write_icns(iconset, icns)

    with Image.open(icns) as check:
        check.load()
        print("verified", icns, check.format, check.size, check.info.get("sizes"))
    print("main margins", measure(im))
    print("small margins", measure(sm, small=True))
    preview(im, sm, tuned_16, tuned_32)


if __name__ == "__main__":
    main()
