#!/usr/bin/env bash
# Build, sign, notarize, and package Ulm for macOS distribution.
# Run on the maintainer's Mac. See macos/README.md.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
MACOS="$ROOT/macos"
OUT="$MACOS/release"
ENTITLEMENTS="$MACOS/Resources/Ulm.entitlements"
INFO_PLIST="$MACOS/Resources/Info.plist"
ICNS="$MACOS/Resources/Ulm.icns"
BG1="$ROOT/design/dmg/background.png"
BG2="$ROOT/design/dmg/background@2x.png"
FOLDER_ICNS="$ROOT/design/dmg/Applications.icns"

IDENTITY="${ULM_SIGN_IDENTITY:-Developer ID Application: ELI BRUMBAUGH (HRV975B9P7)}"
NOTARY_PROFILE="${ULM_NOTARY_PROFILE:-ulm-notary}"

VOLUME_NAME="Ulm"
WINDOW_W=660
WINDOW_H=400
ICON_SIZE=128
APP_ICON_X=180
APP_ICON_Y=168
APPS_ICON_X=480
APPS_ICON_Y=168

VERSION=""
PUBLISH=0
SKIP_NOTARIZE=0
WORKDIR=""
MOUNT=""
NOTARYTOOL=""
STAPLER=""

usage() {
  cat <<'EOF'
usage: macos/scripts/release.sh [--version X.Y.Z] [--skip-notarize] [--publish]

Build Ulm.app, Developer ID sign it, notarize and staple, then write:
  macos/release/Ulm-<ver>-macOS-arm64.dmg
  macos/release/Ulm-<ver>-macOS-arm64.zip

Environment:
  ULM_SIGN_IDENTITY    codesign identity
                       (default: Developer ID Application: ELI BRUMBAUGH (HRV975B9P7))
  ULM_NOTARY_PROFILE   notarytool keychain profile (default: ulm-notary)
EOF
}

step() {
  printf '\n==> %s\n' "$*"
}

die() {
  echo "error: $*" >&2
  exit 1
}

assert_zip_clean() {
  local zip_path="$1"
  [[ -f "$zip_path" ]] || return 0
  if command -v zipinfo >/dev/null 2>&1; then
    if zipinfo -1 "$zip_path" | grep -E '(^|/)\._' >/dev/null; then
      die "zip contains AppleDouble entries: $zip_path"
    fi
  elif command -v unzip >/dev/null 2>&1; then
    if unzip -Z1 "$zip_path" | grep -E '(^|/)\._' >/dev/null; then
      die "zip contains AppleDouble entries: $zip_path"
    fi
  else
    die "need zipinfo or unzip to verify $zip_path has no AppleDouble entries"
  fi
}

cleanup() {
  if [[ -n "${MOUNT}" ]]; then
    if [[ -d "$MOUNT" ]]; then
      hdiutil detach "$MOUNT" -force >/dev/null 2>&1 || true
    fi
    if [[ -d "/Volumes/${VOLUME_NAME}" ]]; then
      hdiutil detach "/Volumes/${VOLUME_NAME}" -force >/dev/null 2>&1 || true
    fi
  fi
  if [[ -n "${WORKDIR}" && -d "${WORKDIR}" ]]; then
    rm -rf "$WORKDIR"
  fi
}

trap cleanup EXIT

while [[ $# -gt 0 ]]; do
  case "$1" in
    --version)
      [[ $# -ge 2 ]] || die "--version needs a value"
      VERSION="$2"
      shift 2
      ;;
    --version=*)
      VERSION="${1#--version=}"
      shift
      ;;
    --skip-notarize)
      SKIP_NOTARIZE=1
      shift
      ;;
    --publish)
      PUBLISH=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      usage >&2
      die "unknown argument: $1"
      ;;
  esac
done

if [[ "$PUBLISH" -eq 1 && "$SKIP_NOTARIZE" -eq 1 ]]; then
  die "--publish cannot be combined with --skip-notarize"
fi

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"
}

tool_runnable() {
  local bin="$1"
  local output=""
  [[ -x "$bin" ]] || return 1
  output="$("$bin" --help 2>&1 || true)"
  if [[ "$output" == *"agreeing to the Xcode license"* || "$output" == *"You have not agreed to the Xcode license"* ]]; then
    return 1
  fi
  return 0
}

resolve_xcode_tool() {
  local name="$1"
  local candidate=""
  candidate="$(xcrun -f "$name" 2>/dev/null || true)"
  if [[ -n "$candidate" ]] && tool_runnable "$candidate"; then
    printf '%s\n' "$candidate"
    return 0
  fi
  candidate="/Library/Developer/CommandLineTools/usr/bin/${name}"
  if tool_runnable "$candidate"; then
    printf '%s\n' "$candidate"
    return 0
  fi
  die "could not find ${name}; install Xcode or the Command Line Tools"
}

plist_short_version() {
  /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$INFO_PLIST"
}

cargo_workspace_version() {
  python3 - "$ROOT/Cargo.toml" <<'PY'
import pathlib
import re
import sys

text = pathlib.Path(sys.argv[1]).read_text()
block = re.search(r"(?ms)^\[workspace\.package\](.*?)(^\[|\Z)", text)
if not block:
    raise SystemExit("missing [workspace.package] in Cargo.toml")
version = re.search(r'(?m)^version\s*=\s*"([^"]+)"', block.group(1))
if not version:
    raise SystemExit("missing workspace.package.version in Cargo.toml")
print(version.group(1))
PY
}

sign_app() {
  local app="$1"
  codesign --force --options runtime --timestamp \
    --entitlements "$ENTITLEMENTS" \
    --sign "$IDENTITY" \
    "$app"
  codesign --verify --strict --verbose=2 "$app"
}

notarize_and_staple() {
  local artifact="$1"
  local staple_target="$2"
  step "Notarizing $(basename "$artifact")"
  "$NOTARYTOOL" submit "$artifact" --keychain-profile "$NOTARY_PROFILE" --wait
  step "Stapling $(basename "$staple_target")"
  "$STAPLER" staple "$staple_target"
  "$STAPLER" validate "$staple_target"
}

make_hidpi_tiff() {
  local dest="$1"
  if command -v tiffutil >/dev/null 2>&1; then
    tiffutil -cathidpicheck "$BG1" "$BG2" -out "$dest"
  else
    die "tiffutil is required to combine background.png and background@2x.png"
  fi
}

create_applications_alias() {
  local volume="$1"
  osascript - "$volume" <<'APPLESCRIPT'
on run argv
  set volPath to item 1 of argv
  tell application "Finder"
    set destFolder to POSIX file volPath as alias
    set appsFolder to POSIX file "/Applications" as alias
    set newAlias to make alias file to appsFolder at destFolder
    set name of newAlias to "Applications"
  end tell
end run
APPLESCRIPT
}

set_custom_icon() {
  local icns_path="$1"
  local file_path="$2"
  osascript - "$icns_path" "$file_path" <<'APPLESCRIPT'
use framework "AppKit"
use scripting additions

on run argv
  set icnsPath to item 1 of argv
  set filePath to item 2 of argv
  set img to current application's NSImage's alloc()'s initWithContentsOfFile:icnsPath
  if img is missing value then
    error "could not load icon " & icnsPath
  end if
  set ok to current application's NSWorkspace's sharedWorkspace()'s setIcon:img forFile:filePath options:0
  if ok is false then
    error "NSWorkspace setIcon failed for " & filePath
  end if
end run
APPLESCRIPT
}

install_applications_drop_target() {
  local volume="$1"
  local alias_path="$volume/Applications"

  step "Creating Applications drop target"
  rm -rf "$alias_path"
  if create_applications_alias "$volume" && [[ -e "$alias_path" ]]; then
    if set_custom_icon "$FOLDER_ICNS" "$alias_path"; then
      echo "Applications alias is ready with the custom folder icon"
    else
      echo "warning: could not set the custom Applications icon; the alias still points at /Applications" >&2
    fi
    return 0
  fi

  echo "warning: Finder alias to /Applications failed; falling back to a plain symlink" >&2
  rm -rf "$alias_path" "$volume/Applications alias"
  ln -s /Applications "$alias_path"
}

layout_dmg_window() {
  local background_posix="$1"
  osascript - "$VOLUME_NAME" "$background_posix" "$WINDOW_W" "$WINDOW_H" \
    "$ICON_SIZE" "$APP_ICON_X" "$APP_ICON_Y" "$APPS_ICON_X" "$APPS_ICON_Y" <<'APPLESCRIPT'
on run argv
  set volName to item 1 of argv
  set bgPosix to item 2 of argv
  set winW to (item 3 of argv) as integer
  set winH to (item 4 of argv) as integer
  set iconPx to (item 5 of argv) as integer
  set appX to (item 6 of argv) as integer
  set appY to (item 7 of argv) as integer
  set appsX to (item 8 of argv) as integer
  set appsY to (item 9 of argv) as integer

  tell application "Finder"
    tell disk volName
      open
      delay 1
      set cw to container window
      set current view of cw to icon view
      set toolbar visible of cw to false
      set statusbar visible of cw to false
      try
        set sidebar width of cw to 0
      end try
      set the bounds of cw to {140, 120, 140 + winW, 120 + winH}
      set opts to icon view options of cw
      set arrangement of opts to not arranged
      set icon size of opts to iconPx
      set background picture of opts to POSIX file bgPosix
      set position of item "Ulm.app" of cw to {appX, appY}
      set position of item "Applications" of cw to {appsX, appsY}
      delay 1
      close
      delay 1
      open
      delay 1
      update without registering applications
      delay 1
      close
    end tell
  end tell
end run
APPLESCRIPT
}

build_dmg() {
  local app="$1"
  local dmg_out="$2"
  local stage="$WORKDIR/dmg-stage"
  local rw_dmg="$WORKDIR/Ulm-rw.dmg"
  local tiff="$WORKDIR/background.tiff"

  step "Building DMG background TIFF"
  make_hidpi_tiff "$tiff"

  step "Staging DMG contents"
  rm -rf "$stage"
  mkdir -p "$stage/.background"
  ditto "$app" "$stage/Ulm.app"
  cp "$tiff" "$stage/.background/background.tiff"
  cp "$ICNS" "$stage/.VolumeIcon.icns"

  if [[ -d "/Volumes/${VOLUME_NAME}" ]]; then
    die "/Volumes/${VOLUME_NAME} is already mounted; eject it and retry"
  fi

  step "Creating read-write disk image"
  rm -f "$rw_dmg"
  hdiutil create \
    -volname "$VOLUME_NAME" \
    -srcfolder "$stage" \
    -ov \
    -fs HFS+ \
    -format UDRW \
    "$rw_dmg"

  step "Mounting disk image and applying Finder layout"
  hdiutil attach -readwrite -noverify -noautoopen "$rw_dmg" >/dev/null
  MOUNT="/Volumes/${VOLUME_NAME}"
  [[ -d "$MOUNT" ]] || die "failed to mount ${VOLUME_NAME}"

  if command -v SetFile >/dev/null 2>&1; then
    SetFile -a C "$MOUNT"
  elif [[ -x /usr/bin/SetFile ]]; then
    /usr/bin/SetFile -a C "$MOUNT"
  else
    echo "warning: SetFile not found; volume icon may not appear" >&2
  fi

  chflags hidden "$MOUNT/.background" || true
  install_applications_drop_target "$MOUNT"
  [[ -e "$MOUNT/Applications" ]] || die "Applications drop target missing from the mounted DMG"
  layout_dmg_window "$MOUNT/.background/background.tiff"

  sync
  hdiutil detach "$MOUNT"
  MOUNT=""

  step "Compressing DMG"
  rm -f "$dmg_out"
  hdiutil convert "$rw_dmg" -format UDZO -imagekey zlib-level=9 -o "$dmg_out"
}

step "Checking release environment"
[[ "$(uname -s)" == "Darwin" ]] || die "release.sh must run on macOS"
[[ "$(uname -m)" == "arm64" ]] || die "this release packages an arm64 build; run it on Apple silicon"

require_cmd codesign
require_cmd hdiutil
require_cmd ditto
require_cmd osascript
require_cmd python3
require_cmd security
[[ -x /usr/libexec/PlistBuddy ]] || die "missing required command: /usr/libexec/PlistBuddy"

[[ -f "$ENTITLEMENTS" ]] || die "missing entitlements: $ENTITLEMENTS"
[[ -f "$INFO_PLIST" ]] || die "missing Info.plist: $INFO_PLIST"
[[ -f "$ICNS" ]] || die "missing app icon: $ICNS"
[[ -f "$BG1" && -f "$BG2" ]] || die "missing DMG backgrounds; run python3 design/dmg/generate_background.py"
[[ -f "$FOLDER_ICNS" ]] || die "missing Applications icon; run python3 design/dmg/generate_folder_icon.py"
[[ -x "$MACOS/scripts/build-app.sh" ]] || die "missing macos/scripts/build-app.sh"
[[ -x "$MACOS/scripts/check-macos-link.sh" ]] || die "missing macos/scripts/check-macos-link.sh"
require_cmd otool

PLIST_VERSION="$(plist_short_version)"
CARGO_VERSION="$(cargo_workspace_version)"
if [[ -z "$VERSION" ]]; then
  VERSION="$PLIST_VERSION"
fi
[[ "$VERSION" == "$PLIST_VERSION" ]] || die "version ${VERSION} does not match Info.plist CFBundleShortVersionString ${PLIST_VERSION}"
[[ "$VERSION" == "$CARGO_VERSION" ]] || die "version ${VERSION} does not match Cargo.toml workspace version ${CARGO_VERSION}"

if ! security find-identity -v -p codesigning | grep -F -- "$IDENTITY" >/dev/null; then
  die "signing identity not found in the keychain: ${IDENTITY}"
fi

if [[ "$SKIP_NOTARIZE" -eq 0 ]]; then
  require_cmd xcrun
  NOTARYTOOL="$(resolve_xcode_tool notarytool)"
  STAPLER="$(resolve_xcode_tool stapler)"
  require_cmd spctl
fi

if [[ "$PUBLISH" -eq 1 ]]; then
  require_cmd gh
fi

WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/ulm-release.XXXXXX")"
mkdir -p "$OUT"

APP="$WORKDIR/Ulm.app"
ZIP_OUT="$OUT/Ulm-${VERSION}-macOS-arm64.zip"
DMG_OUT="$OUT/Ulm-${VERSION}-macOS-arm64.dmg"
NOTARY_ZIP="$WORKDIR/Ulm-notary.zip"

step "Building Ulm.app ${VERSION}"
"$MACOS/scripts/build-app.sh" release
[[ -d "$MACOS/dist/Ulm.app" ]] || die "build-app.sh did not produce macos/dist/Ulm.app"
ditto "$MACOS/dist/Ulm.app" "$APP"

step "Checking Mach-O load commands"
"$MACOS/scripts/check-macos-link.sh" "$APP/Contents/MacOS/Ulm" fail

step "Signing Ulm.app with ${IDENTITY}"
sign_app "$APP"
"$MACOS/scripts/check-macos-link.sh" "$APP/Contents/MacOS/Ulm" fail

if [[ "$SKIP_NOTARIZE" -eq 0 ]]; then
  step "Submitting Ulm.app for notarization"
  ditto -c -k --norsrc --keepParent "$APP" "$NOTARY_ZIP"
  notarize_and_staple "$NOTARY_ZIP" "$APP"
else
  step "Skipping notarization (--skip-notarize)"
fi

step "Writing $(basename "$ZIP_OUT")"
rm -f "$ZIP_OUT"
COPYFILE_DISABLE=1 ditto -c -k --norsrc --keepParent "$APP" "$ZIP_OUT"
assert_zip_clean "$ZIP_OUT"
assert_zip_clean "$NOTARY_ZIP"

build_dmg "$APP" "$DMG_OUT"

step "Signing $(basename "$DMG_OUT")"
codesign --force --timestamp --sign "$IDENTITY" "$DMG_OUT"
codesign --verify --strict --verbose=2 "$DMG_OUT"

if [[ "$SKIP_NOTARIZE" -eq 0 ]]; then
  notarize_and_staple "$DMG_OUT" "$DMG_OUT"

  step "Assessing stapled DMG with Gatekeeper"
  spctl -a -t open --context context:primary-signature -vv "$DMG_OUT"

  step "Assessing stapled Ulm.app inside the DMG"
  if [[ -d "/Volumes/${VOLUME_NAME}" ]]; then
    die "/Volumes/${VOLUME_NAME} is already mounted; eject it and retry"
  fi
  hdiutil attach -readonly -nobrowse -noverify -noautoopen "$DMG_OUT" >/dev/null
  MOUNT="/Volumes/${VOLUME_NAME}"
  [[ -d "$MOUNT/Ulm.app" ]] || die "Ulm.app missing from mounted DMG"
  spctl -a -t exec -vv "$MOUNT/Ulm.app"
  hdiutil detach "$MOUNT"
  MOUNT=""
else
  step "Skipping Gatekeeper assessment because notarization was skipped"
fi

if [[ "$PUBLISH" -eq 1 ]]; then
  TAG="v${VERSION}"
  step "Publishing ${TAG} with gh"
  if ! gh release view "$TAG" >/dev/null 2>&1; then
    gh release create "$TAG" --title "Ulm ${VERSION}" --notes "Ulm ${VERSION}"
  fi
  gh release upload "$TAG" "$DMG_OUT" "$ZIP_OUT" --clobber
  echo
  echo "==> Updating Homebrew cask"
  "$ROOT/macos/scripts/bump-cask.sh" "$VERSION" || echo "warning: cask bump failed; run macos/scripts/bump-cask.sh $VERSION"
fi

step "Release artifacts"
echo "  $ZIP_OUT"
echo "  $DMG_OUT"
