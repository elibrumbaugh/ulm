#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
MACOS="$ROOT/macos"
OUT="${1:-$MACOS/Resources}"
MASTER="$MACOS/Resources/UlmIcon-1024.png"
WORKDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR"' EXIT

if [[ ! -f "$MASTER" ]]; then
  echo "missing master icon: $MASTER" >&2
  exit 1
fi

ICONSET="$WORKDIR/Ulm.iconset"
mkdir -p "$ICONSET" "$OUT"

scale() {
  local px="$1"
  local name="$2"
  sips -z "$px" "$px" "$MASTER" --out "$ICONSET/$name" >/dev/null
}

scale 16 icon_16x16.png
scale 32 icon_16x16@2x.png
scale 32 icon_32x32.png
scale 64 icon_32x32@2x.png
scale 128 icon_128x128.png
scale 256 icon_128x128@2x.png
scale 256 icon_256x256.png
scale 512 icon_256x256@2x.png
scale 512 icon_512x512.png
scale 1024 icon_512x512@2x.png

iconutil -c icns "$ICONSET" -o "$OUT/Ulm.icns"
mkdir -p "$ROOT/docs/renders/macos"
sips -z 512 512 "$MASTER" --out "$ROOT/docs/renders/macos/icon-preview.png" >/dev/null
echo "Wrote $OUT/Ulm.icns"
