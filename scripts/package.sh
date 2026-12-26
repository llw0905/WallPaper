#!/bin/bash
#
# Packages WallPaper into a distributable DMG.
#
#   ./scripts/package.sh
#
# Produces:
#   dist/WallPaper.app     — the application bundle
#   dist/WallPaper-1.0.dmg — drag-to-Applications installer image
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="WallPaper"
VERSION="1.0"
DIST="$ROOT/dist"
APP="$DIST/$APP_NAME.app"
DMG="$DIST/$APP_NAME-$VERSION.dmg"
STAGE="$DIST/dmg-stage"

cd "$ROOT"

echo "==> Building release binary"
swift build -c release

BINARY="$ROOT/.build/release/$APP_NAME"
if [[ ! -f "$BINARY" ]]; then
  echo "error: missing binary at $BINARY" >&2
  exit 1
fi

echo "==> Assembling $APP_NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BINARY" "$APP/Contents/MacOS/$APP_NAME"

# App icon (generated if absent, so the bundle never ships icon-less).
if [[ -f "$ROOT/Resources/AppIcon.icns" ]]; then
  cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIdentifier</key>
    <string>com.wallpaper.app</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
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
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP"
echo "    signature verified"

echo "==> Building DMG"
rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

# A short readme so the install step is obvious without a custom background.
cat > "$STAGE/使用说明.txt" <<'TXT'
WallPaper — macOS 壁纸程序

安装
1. 将 WallPaper 拖到右侧的 Applications 文件夹
2. 首次打开若提示"无法验证开发者"，请右键点击图标 → 打开
   （本程序为本地 ad-hoc 签名，未做 Apple 公证）

API Key（可选，用于成人内容与更高配额）
设置（⌘,） → 账号 → 粘贴 Key → 保存
Key 存在：~/Library/Application Support/WallPaper/config.json

说明
- 仅支持 Apple Silicon（arm64）
- 需要 macOS 14 或更高
TXT

hdiutil create -volname "$APP_NAME" \
  -srcfolder "$STAGE" \
  -ov -format UDZO \
  "$DMG" >/dev/null

rm -rf "$STAGE"

echo
echo "==> Done"
echo "    App: $APP"
echo "    DMG: $DMG"
ls -lh "$DMG" | awk '{print "    Size: " $5}'
