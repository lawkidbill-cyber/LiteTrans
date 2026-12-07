#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="LiteTrans"
BUNDLE_ID="com.litetrans.macos"
VERSION="1.0.0"
MIN_MACOS="12.0"
BUILD_DIR="$ROOT_DIR/.build/universal"
DIST_DIR="$ROOT_DIR/dist"
APP_DIR="$DIST_DIR/${APP_NAME}.app"
DMG_STAGING="$BUILD_DIR/dmg_staging"
DMG_PATH="$DIST_DIR/${APP_NAME}-v${VERSION}-macOS-Universal.dmg"
ZIP_PATH="$DIST_DIR/${APP_NAME}-v${VERSION}-macOS-Universal.zip"
SDK_PATH="$(xcrun --show-sdk-path)"

cd "$ROOT_DIR"
mkdir -p "$BUILD_DIR" "$DIST_DIR"

SWIFT_FILES=()
while IFS= read -r file; do
  SWIFT_FILES+=("$file")
done < <(find "$ROOT_DIR/Sources/LiteTrans" -name '*.swift' | sort)

COMMON_FLAGS=(
  -Osize
  -whole-module-optimization
  -swift-version 5
  -parse-as-library
  -sdk "$SDK_PATH"
  -Xlinker -dead_strip
  -framework AppKit
  -framework SwiftUI
  -framework Vision
  -framework AVFoundation
  -framework NaturalLanguage
  -framework Carbon
  -framework ServiceManagement
)

X64_BIN="$BUILD_DIR/${APP_NAME}-x86_64"
ARM_BIN="$BUILD_DIR/${APP_NAME}-arm64"

echo "🔨 Compiling Intel (x86_64) [macOS ${MIN_MACOS}+, -Osize]..."
swiftc "${COMMON_FLAGS[@]}" -target "x86_64-apple-macosx${MIN_MACOS}" "${SWIFT_FILES[@]}" -o "$X64_BIN"
strip -x "$X64_BIN"

echo "🔨 Compiling Apple Silicon (arm64) [macOS ${MIN_MACOS}+, -Osize]..."
swiftc "${COMMON_FLAGS[@]}" -target "arm64-apple-macosx${MIN_MACOS}" "${SWIFT_FILES[@]}" -o "$ARM_BIN"
strip -x "$ARM_BIN"

echo "📦 Packaging Universal ${APP_NAME}.app..."
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

lipo -create "$X64_BIN" "$ARM_BIN" -output "$APP_DIR/Contents/MacOS/$APP_NAME"
chmod +x "$APP_DIR/Contents/MacOS/$APP_NAME"

if [[ -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
  cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
fi

cat > "$APP_DIR/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>轻译</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>${MIN_MACOS}</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>轻译需要辅助功能权限以读取选中文本并执行替换或插入操作。</string>
</dict>
</plist>
EOF

echo "🔏 Ad-hoc code signing..."
codesign --force --deep --sign - "$APP_DIR"

echo "💿 Creating DMG installer..."
rm -rf "$DMG_STAGING" "$DMG_PATH" "$ZIP_PATH"
mkdir -p "$DMG_STAGING"
cp -R "$APP_DIR" "$DMG_STAGING/"
ln -s /Applications "$DMG_STAGING/Applications"
hdiutil create \
  -volname "LiteTrans 轻译 ${VERSION}" \
  -srcfolder "$DMG_STAGING" \
  -ov \
  -format UDZO \
  -imagekey zlib-level=9 \
  "$DMG_PATH" >/dev/null

echo "🗜️ Creating ZIP archive..."
(cd "$DIST_DIR" && ditto -c -k --sequesterRsrc --keepParent "${APP_NAME}.app" "$(basename "$ZIP_PATH")")

rm -rf "$ROOT_DIR/.build"

echo "✅ Build succeeded!"
echo "📍 App: $APP_DIR"
echo "💿 DMG: $DMG_PATH"
echo "🗜️ ZIP: $ZIP_PATH"
lipo -info "$APP_DIR/Contents/MacOS/$APP_NAME"
du -sh "$APP_DIR" "$DMG_PATH" "$ZIP_PATH"
