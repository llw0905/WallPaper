#!/bin/bash
#
# Builds WallPaper.app from the SwiftPM product.
#
# Usage:
#   ./scripts/build-app.sh            # debug build
#   ./scripts/build-app.sh release    # release build
#
set -euo pipefail

CONFIG="${1:-debug}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="WallPaper"
BUILD_DIR="$ROOT/.build/$CONFIG"
APP_BUNDLE="$ROOT/dist/$APP_NAME.app"

echo "==> Building ($CONFIG)"
cd "$ROOT"
swift build -c "$CONFIG"

BINARY="$BUILD_DIR/WallPaper"
if [[ ! -f "$BINARY" ]]; then
  echo "error: binary not found at $BINARY" >&2
  exit 1
fi

echo "==> Assembling bundle"
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$BINARY" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

cat > "$APP_BUNDLE/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>WallPaper</string>
    <key>CFBundleIdentifier</key>
    <string>com.wallpaper.app</string>
    <key>CFBundleName</key>
    <string>WallPaper</string>
    <key>CFBundleDisplayName</key>
    <string>WallPaper</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.photography</string>
    <key>NSHumanReadableCopyright</key>
    <string>Wallpaper browser for macOS</string>
</dict>
</plist>
PLIST

echo "==> Signing (ad-hoc)"
codesign --force --deep --sign - "$APP_BUNDLE" 2>/dev/null || \
  echo "warning: ad-hoc signing failed; the app may still run locally"

echo "==> Done: $APP_BUNDLE"
