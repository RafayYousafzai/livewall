#!/bin/zsh
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$PROJECT_DIR/build"
APP_BUNDLE="$BUILD_DIR/LiveWall.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

echo "==> Building LiveWall (release)..."
cd "$PROJECT_DIR"
swift build -c release --disable-sandbox

BIN_PATH="$(swift build -c release --show-bin-path)/LiveWall"

echo "==> Assembling LiveWall.app bundle..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/LiveWall"
chmod +x "$MACOS_DIR/LiveWall"
cp "$PROJECT_DIR/Info.plist" "$CONTENTS_DIR/Info.plist"
printf "APPL????" > "$CONTENTS_DIR/PkgInfo"

# Build AppIcon.icns from Resources/AppIcon.png (1024 px, generated once and committed)
ICONSET_DIR="$BUILD_DIR/AppIcon.iconset"
rm -rf "$ICONSET_DIR"
mkdir -p "$ICONSET_DIR"
for size in 16 32 128 256 512; do
    sips -z $size $size "$PROJECT_DIR/Resources/AppIcon.png" --out "$ICONSET_DIR/icon_${size}x${size}.png" >/dev/null
    sips -z $((size * 2)) $((size * 2)) "$PROJECT_DIR/Resources/AppIcon.png" --out "$ICONSET_DIR/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"
rm -rf "$ICONSET_DIR"

echo "==> Signing LiveWall.app..."
# A fixed identifier keeps the ad-hoc signature's identity stable between builds,
# which helps macOS keep the launch-at-login item working.
codesign --force --deep --sign - --identifier com.rafay.livewall "$APP_BUNDLE"
codesign --verify --deep --strict "$APP_BUNDLE"

echo "==> Built successfully at: $APP_BUNDLE"
