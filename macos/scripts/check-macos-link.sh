#!/usr/bin/env bash
# Verify a macOS Ulm binary does not depend on the Cargo target dir or any
# other non-system library. Usage:
#   check-macos-link.sh <binary> [fail|warn]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
BIN="${1:-}"
MODE="${2:-fail}"

if [[ -z "$BIN" ]]; then
  echo "usage: $0 <binary> [fail|warn]" >&2
  exit 1
fi
if [[ "$MODE" != "fail" && "$MODE" != "warn" ]]; then
  echo "usage: $0 <binary> [fail|warn]" >&2
  exit 1
fi
if [[ ! -e "$BIN" ]]; then
  echo "missing binary: $BIN" >&2
  exit 1
fi
if ! command -v otool >/dev/null 2>&1; then
  echo "otool is required to inspect Mach-O load commands" >&2
  exit 1
fi

echo "otool -L $BIN"
OTOOL_OUT="$(otool -L "$BIN")"
printf '%s\n' "$OTOOL_OUT"

violations=0
while IFS= read -r line; do
  # The first line is the binary path, ending in a colon.
  if [[ "$line" == *: ]]; then
    continue
  fi
  dep="$(printf '%s\n' "$line" | awk '{print $1}')"
  [[ -n "$dep" ]] || continue

  allowed=0
  case "$dep" in
    /System/*|/usr/lib/*) allowed=1 ;;
    @rpath/*|@loader_path/*|@executable_path/*) allowed=1 ;;
  esac

  reason=""
  if [[ "$allowed" -ne 1 ]]; then
    reason="dependency is outside /System/, /usr/lib/, and @rpath/@loader_path/@executable_path"
  fi
  if [[ "$dep" == *"$ROOT"* ]]; then
    reason="dependency references the repository"
  fi
  if [[ "$dep" == *"/target/"* || "$dep" == *"/target" ]]; then
    reason="dependency references the Cargo target directory"
  fi
  if [[ "$dep" == *"libulm_ffi"* ]]; then
    reason="dependency still loads libulm_ffi dynamically"
  fi

  if [[ -n "$reason" ]]; then
    echo "link check: $dep ($reason)" >&2
    violations=1
  fi
done <<< "$OTOOL_OUT"

if [[ "$violations" -eq 0 ]]; then
  echo "link check: $BIN has only system and rpath dependencies"
  exit 0
fi

if [[ "$MODE" == "warn" ]]; then
  echo "warning: $BIN is not self-contained; shipped builds must not load libraries from the build tree" >&2
  exit 0
fi

echo "error: $BIN is not self-contained" >&2
exit 1
