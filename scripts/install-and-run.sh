#!/usr/bin/env bash
# Build WatchingYou, install to ~/Applications, then launch.
#
# Why install outside ~/Documents:
#   macOS triggers "Files and Folders" privacy prompts every time an app
#   runs from inside the user's Documents folder. Installing under
#   ~/Applications avoids that — and keeps the running app stable across
#   ad-hoc-signed rebuilds.

set -euo pipefail

cd "$(dirname "$0")/.."

INSTALL_DIR="$HOME/Applications"
APP_NAME="WatchingYou.app"
BUILD_PATH="build/Build/Products/Debug/$APP_NAME"
INSTALL_PATH="$INSTALL_DIR/$APP_NAME"

echo "→ Regenerating Xcode project"
xcodegen generate >/dev/null

echo "→ Building"
xcodebuild \
  -project WatchingYou.xcodeproj \
  -scheme WatchingYou \
  -destination 'platform=macOS' \
  -derivedDataPath build \
  build \
  -quiet

if [[ ! -d "$BUILD_PATH" ]]; then
  echo "Build did not produce $BUILD_PATH" >&2
  exit 1
fi

echo "→ Stopping any running WatchingYou processes"
# Kill any prior instance (from either build path or installed path) so we don't
# end up with two menu-bar icons fighting over Accessibility trust on different
# bundle paths.
pkill -f 'WatchingYou.app/Contents/MacOS/WatchingYou' 2>/dev/null || true
# Give the system a moment to release the bundle file handles.
sleep 0.5

# Ad-hoc signed binaries get a new cdHash every build, and macOS TCC keys
# trust by (bundleID + signature). So the new binary is treated as a
# different app from the previous build's TCC entry — the toggle in System
# Settings reads ON but the running process is denied. Reset both
# Accessibility and AppleEvents so the new build prompts cleanly.
BUNDLE_ID="ai.supahuman.WatchingYou"
echo "→ Resetting stale TCC entries for $BUNDLE_ID (re-grant required after launch)"
tccutil reset Accessibility "$BUNDLE_ID" >/dev/null 2>&1 || true
tccutil reset AppleEvents "$BUNDLE_ID" >/dev/null 2>&1 || true

echo "→ Installing to $INSTALL_PATH"
mkdir -p "$INSTALL_DIR"
ditto "$BUILD_PATH" "$INSTALL_PATH"

echo "→ Launching"
open "$INSTALL_PATH"
