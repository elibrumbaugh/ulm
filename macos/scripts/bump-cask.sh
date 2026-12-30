#!/usr/bin/env bash
# Update the Homebrew cask in elibrumbaugh/homebrew-ulm to a published release.
# usage: macos/scripts/bump-cask.sh X.Y.Z
# Expects the tap checked out beside this repo (../homebrew-ulm); clones it otherwise.
set -euo pipefail
VERSION="${1:?usage: bump-cask.sh X.Y.Z}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TAP="${TAP_DIR:-$ROOT/../homebrew-ulm}"
URL="https://github.com/elibrumbaugh/ulm/releases/download/v${VERSION}/Ulm-${VERSION}-macOS-arm64.dmg"
[ -d "$TAP/.git" ] || gh repo clone elibrumbaugh/homebrew-ulm "$TAP"
git -C "$TAP" pull -q --ff-only
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
curl -fsSL -o "$TMP/ulm.dmg" "$URL"
SHA="$(shasum -a 256 "$TMP/ulm.dmg" | cut -d' ' -f1)"
CASK="$TAP/Casks/ulm.rb"
sed -i '' -E "s/^  version \".*\"/  version \"${VERSION}\"/; s/^  sha256 \".*\"/  sha256 \"${SHA}\"/" "$CASK"
grep -q "version \"${VERSION}\"" "$CASK" && grep -q "$SHA" "$CASK"
git -C "$TAP" commit -qam "Ulm ${VERSION}"
git -C "$TAP" push -q
echo "Cask updated to ${VERSION} (${SHA})"
