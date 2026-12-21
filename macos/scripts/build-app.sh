#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
MACOS="$ROOT/macos"
CONFIG="${1:-release}"

cd "$ROOT"
if [[ "$CONFIG" == "debug" ]]; then
  cargo build -p ulm-ffi
  SWIFT_CONFIG="debug"
else
  cargo build -p ulm-ffi --release
  SWIFT_CONFIG="release"
fi

swift build -c "$SWIFT_CONFIG" --package-path "$MACOS"
BIN_DIR="$(swift build -c "$SWIFT_CONFIG" --package-path "$MACOS" --show-bin-path)"

APP="$MACOS/dist/Ulm.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/skins"
cp "$BIN_DIR/Ulm" "$APP/Contents/MacOS/Ulm"
cp "$MACOS/Resources/Info.plist" "$APP/Contents/Info.plist"
cp -R "$ROOT/skins/ulm-studio" "$APP/Contents/Resources/skins/ulm-studio"
cp -R "$ROOT/skins/ulm-studio-dark" "$APP/Contents/Resources/skins/ulm-studio-dark"
"$MACOS/scripts/generate-icon.sh" "$MACOS/Resources"
cp "$MACOS/Resources/Ulm.icns" "$APP/Contents/Resources/Ulm.icns"
chmod +x "$APP/Contents/MacOS/Ulm"

echo "Built $APP"
