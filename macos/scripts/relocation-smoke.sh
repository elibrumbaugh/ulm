#!/usr/bin/env bash
# Copy Ulm.app out of the build tree, hide target/, and launch the binary.
# A leftover absolute dylib path fails here even if the original tree still
# happens to contain the library.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
APP_SRC="${1:-$ROOT/macos/dist/Ulm.app}"
TARGET_DIR="${CARGO_TARGET_DIR:-$ROOT/target}"

if [[ ! -d "$APP_SRC" ]]; then
  echo "missing app bundle: $APP_SRC" >&2
  exit 1
fi

WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/ulm-reloc.XXXXXX")"
HIDDEN=""
restore_target() {
  if [[ -n "$HIDDEN" && -d "$HIDDEN" && ! -e "$TARGET_DIR" ]]; then
    mv "$HIDDEN" "$TARGET_DIR"
  fi
  rm -rf "$WORKDIR"
}
trap restore_target EXIT

APP_COPY="$WORKDIR/Ulm.app"
cp -R "$APP_SRC" "$APP_COPY"
BIN="$APP_COPY/Contents/MacOS/Ulm"
[[ -x "$BIN" ]] || { echo "missing relocated binary: $BIN" >&2; exit 1; }

if [[ -d "$TARGET_DIR" ]]; then
  HIDDEN="${TARGET_DIR}.ulm-reloc-hidden"
  rm -rf "$HIDDEN"
  mv "$TARGET_DIR" "$HIDDEN"
fi

echo "Launching relocated $BIN --snapshot"
"$BIN" --snapshot "$WORKDIR/renders"
echo "Relocation smoke test passed"
