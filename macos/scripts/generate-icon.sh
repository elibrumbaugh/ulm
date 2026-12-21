#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
MACOS="$ROOT/macos"
OUT="${1:-$MACOS/Resources}"
WORKDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR"' EXIT

swift "$MACOS/scripts/generate-icon.swift" "$WORKDIR"
mkdir -p "$OUT"
iconutil -c icns "$WORKDIR/Ulm.iconset" -o "$OUT/Ulm.icns"
cp "$WORKDIR/icon-preview.png" "$ROOT/docs/renders/macos/icon-preview.png"
echo "Wrote $OUT/Ulm.icns"
