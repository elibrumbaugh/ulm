#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
MACOS="$ROOT/macos"
CONFIG="release"
REGENERATE_ICON=0

for arg in "$@"; do
  case "$arg" in
    debug|release)
      CONFIG="$arg"
      ;;
    --regenerate-icon)
      REGENERATE_ICON=1
      ;;
    *)
      echo "usage: $0 [debug|release] [--regenerate-icon]" >&2
      exit 1
      ;;
  esac
done

cd "$ROOT"
if [[ "$CONFIG" == "debug" ]]; then
  cargo build -p ulm-ffi
  SWIFT_CONFIG="debug"
else
  cargo build -p ulm-ffi --release
  SWIFT_CONFIG="release"
fi
"$MACOS/scripts/stage-ffi.sh" "$CONFIG"

swift build -c "$SWIFT_CONFIG" --package-path "$MACOS"
BIN_DIR="$(swift build -c "$SWIFT_CONFIG" --package-path "$MACOS" --show-bin-path)"

APP="$MACOS/dist/Ulm.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/skins"
cp "$BIN_DIR/Ulm" "$APP/Contents/MacOS/Ulm"
cp "$MACOS/Resources/Info.plist" "$APP/Contents/Info.plist"
cp -R "$ROOT/skins/ulm-studio" "$APP/Contents/Resources/skins/ulm-studio"
cp -R "$ROOT/skins/ulm-studio-dark" "$APP/Contents/Resources/skins/ulm-studio-dark"
mkdir -p "$APP/Contents/Resources/extensions"
cp -R "$ROOT/extensions/ytm-bridge" "$APP/Contents/Resources/extensions/ytm-bridge"

ICNS="$MACOS/Resources/Ulm.icns"
if [[ "$REGENERATE_ICON" -eq 1 || ! -f "$ICNS" ]]; then
  "$MACOS/scripts/generate-icon.sh" "$MACOS/Resources"
fi
if [[ ! -f "$ICNS" ]]; then
  echo "missing app icon: $ICNS" >&2
  exit 1
fi
cp "$ICNS" "$APP/Contents/Resources/Ulm.icns"
chmod +x "$APP/Contents/MacOS/Ulm"

# Apple silicon refuses unsigned binaries, and a sealed bundle keeps Info.plist
# and resources bound for local macOS 26 launches and file-panel services.
codesign --force --deep --sign - "$APP"

"$MACOS/scripts/check-macos-link.sh" "$APP/Contents/MacOS/Ulm" warn

echo "Built $APP"
