#!/usr/bin/env bash
# Build Timedrift, install to ~/Applications, then launch.
#
# Why install outside ~/Documents:
#   macOS triggers "Files and Folders" privacy prompts every time an app
#   runs from inside the user's Documents folder. Installing under
#   ~/Applications avoids that — and keeps the running app stable across
#   ad-hoc-signed rebuilds.

set -euo pipefail

cd "$(dirname "$0")/.."

INSTALL_DIR="$HOME/Applications"
APP_NAME="Timedrift.app"
BUILD_PATH="build/Build/Products/Debug/$APP_NAME"
INSTALL_PATH="$INSTALL_DIR/$APP_NAME"

echo "→ Regenerating Xcode project"
xcodegen generate >/dev/null

echo "→ Building"
xcodebuild \
  -project Timedrift.xcodeproj \
  -scheme Timedrift \
  -destination 'platform=macOS' \
  -derivedDataPath build \
  build \
  -quiet

if [[ ! -d "$BUILD_PATH" ]]; then
  echo "Build did not produce $BUILD_PATH" >&2
  exit 1
fi

# One-time migration from legacy "WatchingYou" directory.
LEGACY_DIR="$HOME/Library/Application Support/WatchingYou"
NEW_DIR="$HOME/Library/Application Support/Timedrift"
if [ -d "$LEGACY_DIR" ] && [ ! -d "$NEW_DIR" ]; then
  echo "→ Migrating ~/Library/Application Support/WatchingYou → Timedrift"
  mv "$LEGACY_DIR" "$NEW_DIR"
fi

echo "→ Stopping any running Timedrift processes"
# Kill any prior instance (from either build path or installed path) so we don't
# end up with two menu-bar icons fighting over Accessibility trust on different
# bundle paths.
pkill -f 'Timedrift.app/Contents/MacOS/Timedrift' 2>/dev/null || true
# Give the system a moment to release the bundle file handles.
sleep 0.5

# Stable codesigning ("Timedrift Dev" identity, see scripts/setup-codesign-identity.sh)
# keeps cdHash consistent across rebuilds, so TCC trust persists. Only reset
# when explicitly requested (e.g. switching cert, debugging permission issues).
BUNDLE_ID="dev.andykim.Timedrift"
if [[ "${RESET_TCC:-0}" == "1" ]]; then
  echo "→ RESET_TCC=1 set — resetting Accessibility & AppleEvents (re-grant required)"
  tccutil reset Accessibility "$BUNDLE_ID" >/dev/null 2>&1 || true
  tccutil reset AppleEvents "$BUNDLE_ID" >/dev/null 2>&1 || true
fi

echo "→ Installing to $INSTALL_PATH"
mkdir -p "$INSTALL_DIR"
ditto "$BUILD_PATH" "$INSTALL_PATH"

echo "→ Launching"
open "$INSTALL_PATH"
