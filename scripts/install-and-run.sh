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

echo "→ Installing to $INSTALL_PATH"
mkdir -p "$INSTALL_DIR"
ditto "$BUILD_PATH" "$INSTALL_PATH"

echo "→ Launching"
open "$INSTALL_PATH"
