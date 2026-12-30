#!/usr/bin/env bash
# Copy the Cargo static archive into macos/.build-ffi so Swift links
# libulm_ffi.a by explicit path. The directory contains only the .a, never
# the cdylib that ld would otherwise prefer.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
MACOS="$ROOT/macos"
CONFIG="${1:-debug}"
STAGE="$MACOS/.build-ffi"
TARGET_DIR="${CARGO_TARGET_DIR:-$ROOT/target}"

case "$CONFIG" in
  debug|release) ;;
  *)
    echo "usage: $0 [debug|release]" >&2
    exit 1
    ;;
esac

find_archive() {
  local candidate
  for candidate in \
    "$TARGET_DIR/$CONFIG/libulm_ffi.a" \
    "$TARGET_DIR/aarch64-apple-darwin/$CONFIG/libulm_ffi.a" \
    "$TARGET_DIR/x86_64-apple-darwin/$CONFIG/libulm_ffi.a"
  do
    if [[ -f "$candidate" ]]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  return 1
}

ARCHIVE="$(find_archive || true)"
if [[ -z "$ARCHIVE" ]]; then
  echo "missing libulm_ffi.a for $CONFIG under $TARGET_DIR" >&2
  echo "build it with: cargo build -p ulm-ffi$([[ "$CONFIG" == "release" ]] && echo " --release")" >&2
  exit 1
fi

mkdir -p "$STAGE"
# Drop any leftover dylib so a stale -L search cannot resurrect the old link.
rm -f "$STAGE/libulm_ffi.dylib" "$STAGE/libulm_ffi.a"
cp "$ARCHIVE" "$STAGE/libulm_ffi.a"

# SwiftPM does not watch the staged archive. Remove linked products so the
# next swift build or swift test links the archive that was just copied.
if [[ -d "$MACOS/.build" ]]; then
  find "$MACOS/.build" \( -name Ulm -o -name 'UlmPackageTests.xctest' \) -prune -exec rm -rf {} +
fi

echo "Staged $ARCHIVE -> $STAGE/libulm_ffi.a"
