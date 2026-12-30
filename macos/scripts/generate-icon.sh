#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
MACOS="$ROOT/macos"
OUT="${1:-$MACOS/Resources}"
MASTER="$MACOS/Resources/UlmIcon-1024.png"
SMALL="$ROOT/design/icon/ulm-icon-small-1024.png"
WORKDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR"' EXIT

if [[ ! -f "$MASTER" ]]; then
  echo "missing master icon: $MASTER" >&2
  exit 1
fi
if [[ ! -f "$SMALL" ]]; then
  echo "missing small icon cut: $SMALL" >&2
  exit 1
fi

ICONSET="$WORKDIR/Ulm.iconset"
mkdir -p "$ICONSET" "$OUT"

scale() {
  local src="$1"
  local px="$2"
  local name="$3"
  sips -z "$px" "$px" "$src" --out "$ICONSET/$name" >/dev/null
}

# The heavier small cut is reserved for the 16 pt slots.
# 16 px and 32 px non-Retina slices are hand-tuned in design/icon/generate_icons.py.
TUNED16="$ROOT/design/icon/ulm-icon-16.png"
TUNED32="$ROOT/design/icon/ulm-icon-32.png"
if [[ -f "$TUNED16" ]]; then
  cp "$TUNED16" "$ICONSET/icon_16x16.png"
else
  scale "$SMALL" 16 icon_16x16.png
fi
scale "$SMALL" 32 icon_16x16@2x.png
if [[ -f "$TUNED32" ]]; then
  cp "$TUNED32" "$ICONSET/icon_32x32.png"
else
  scale "$MASTER" 32 icon_32x32.png
fi
scale "$MASTER" 64 icon_32x32@2x.png
scale "$MASTER" 128 icon_128x128.png
scale "$MASTER" 256 icon_128x128@2x.png
scale "$MASTER" 256 icon_256x256.png
scale "$MASTER" 512 icon_256x256@2x.png
scale "$MASTER" 512 icon_512x512.png
scale "$MASTER" 1024 icon_512x512@2x.png

iconutil -c icns "$ICONSET" -o "$OUT/Ulm.icns"
mkdir -p "$ROOT/docs/renders/macos"
python3 - "$MASTER" "$SMALL" "$ROOT/docs/renders/macos/icon-preview.png" "$ROOT" <<'PY'
import os
import sys
from PIL import Image, ImageDraw, ImageFont

master = Image.open(sys.argv[1]).convert("RGBA")
small = Image.open(sys.argv[2]).convert("RGBA")
out_path = sys.argv[3]
root = sys.argv[4]
sizes = [256, 128, 64, 32, 16]
pad = 28
label_h = 28
caption_h = 22
row_h = label_h + 256 + caption_h + 18
width = pad + sum(sizes) + pad * (len(sizes) + 1)
height = pad + row_h * 2 + pad
canvas = Image.new("RGBA", (width, height), (243, 241, 236, 255))
draw = ImageDraw.Draw(canvas)
try:
    font = ImageFont.truetype("/System/Library/Fonts/SFNS.ttf", 13)
except OSError:
    font = ImageFont.load_default()

rows = [
    ("Light Dock", (236, 236, 241, 255), (60, 60, 67, 255)),
    ("Dark Dock", (28, 28, 30, 255), (235, 235, 245, 255)),
]
for row, (title, bg, ink) in enumerate(rows):
    y0 = pad + row * row_h
    draw.rounded_rectangle(
        (pad // 2, y0, width - pad // 2, y0 + row_h - 12),
        radius=18,
        fill=bg,
    )
    draw.text((pad, y0 + 8), title, fill=ink, font=font)
    x = pad
    for size in sizes:
        tuned16 = os.path.join(root, "design/icon/ulm-icon-16.png")
        tuned32 = os.path.join(root, "design/icon/ulm-icon-32.png")
        if size == 16 and os.path.exists(tuned16):
            icon = Image.open(tuned16).convert("RGBA")
        elif size == 32 and os.path.exists(tuned32):
            icon = Image.open(tuned32).convert("RGBA")
        else:
            source = small if size == 16 else master
            icon = source.resize((size, size), Image.Resampling.LANCZOS)
        top = y0 + label_h + (256 - size) // 2
        canvas.alpha_composite(icon, (x, top))
        label = f"{size}"
        bbox = draw.textbbox((0, 0), label, font=font)
        tw = bbox[2] - bbox[0]
        draw.text((x + (size - tw) / 2, y0 + label_h + 256 + 2), label, fill=ink, font=font)
        x += size + pad

canvas.convert("RGB").save(out_path, "PNG")
PY
echo "Wrote $OUT/Ulm.icns"
