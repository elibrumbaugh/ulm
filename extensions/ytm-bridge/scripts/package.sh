#!/usr/bin/env bash
# Build the Chrome Web Store zip for Ulm for YouTube Music.
# Runtime files only: manifest, JS, HTML, CSS, icons.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
EXT="$(cd "$HERE/.." && pwd)"
ROOT="$(cd "$EXT/../.." && pwd)"
MANIFEST="$EXT/manifest.json"
DIST="$EXT/dist-store"

python3 "$HERE/validate_manifest.py"

VERSION="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' "$MANIFEST")"
ZIP_NAME="ulm-for-youtube-music-${VERSION}.zip"
ZIP_PATH="$DIST/$ZIP_NAME"

cd "$ROOT"
TAG_MATCH=0
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  if git rev-parse -q --verify "refs/tags/v${VERSION}" >/dev/null; then
    TAG_MATCH=1
    echo "version ${VERSION} matches tag v${VERSION}"
  elif git rev-parse -q --verify "refs/tags/${VERSION}" >/dev/null; then
    TAG_MATCH=1
    echo "version ${VERSION} matches tag ${VERSION}"
  else
    echo "warning: manifest version ${VERSION} has no matching git tag (looked for v${VERSION} and ${VERSION})"
    echo "warning: existing tags:"
    git tag -l | sed 's/^/  /' || true
  fi
  if [[ "$TAG_MATCH" -eq 1 ]]; then
    TAGGED="$(git rev-parse "v${VERSION}^{commit}" 2>/dev/null || git rev-parse "${VERSION}^{commit}")"
    HEAD="$(git rev-parse HEAD)"
    if [[ "$TAGGED" != "$HEAD" ]]; then
      echo "warning: HEAD is not the commit tagged for ${VERSION}"
    fi
  fi
else
  echo "warning: not a git checkout; skipped tag check"
fi

RUNTIME=(
  manifest.json
  background.js
  content.js
  popup.html
  popup.css
  popup.js
  icons/icon-16.png
  icons/icon-32.png
  icons/icon-48.png
  icons/icon-128.png
)

for rel in "${RUNTIME[@]}"; do
  if [[ ! -f "$EXT/$rel" ]]; then
    echo "error: missing runtime file $rel" >&2
    exit 1
  fi
done

# Refuse unexpected runtime leftovers that look like sources or maps.
if find "$EXT" -name '*.map' -o -name '*.ts' | grep -q .; then
  echo "error: source maps or TypeScript files are present; remove them before packaging" >&2
  exit 1
fi

rm -rf "$DIST"
mkdir -p "$DIST"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

for rel in "${RUNTIME[@]}"; do
  mkdir -p "$STAGE/$(dirname "$rel")"
  cp "$EXT/$rel" "$STAGE/$rel"
done

(
  cd "$STAGE"
  zip -X -q "$ZIP_PATH" "${RUNTIME[@]}"
)

echo
echo "wrote $ZIP_PATH"
echo "contents:"
unzip -l "$ZIP_PATH"

# Guard: zip root must be the extension files, not a parent folder.
if unzip -l "$ZIP_PATH" | grep -q 'scripts/'; then
  echo "error: zip contains scripts/" >&2
  exit 1
fi
if unzip -l "$ZIP_PATH" | grep -q 'README'; then
  echo "error: zip contains README" >&2
  exit 1
fi
if ! unzip -l "$ZIP_PATH" | grep -q 'manifest.json'; then
  echo "error: zip is missing manifest.json at the root" >&2
  exit 1
fi
