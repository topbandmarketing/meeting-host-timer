#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

echo "Building 主持计时.app (release v2.3.0)..."
APP_DIR="$ROOT_DIR/主持计时.app"
BUILD_DIR="$ROOT_DIR/.build"
CACHE_DIR="/tmp/mht-swift-module-cache"
mkdir -p "$BUILD_DIR" "$CACHE_DIR" "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

SWIFT_SOURCES=("$ROOT_DIR"/Sources/MeetingHostTimer/*.swift)

COMMON_FLAGS=(
  -O
  -parse-as-library
  -module-cache-path "$CACHE_DIR"
  -framework AppKit
  -framework SwiftUI
  -framework Combine
  -framework UniformTypeIdentifiers
)

# Build arm64 binary
CLANG_MODULE_CACHE_PATH="$CACHE_DIR" swiftc \
  "${COMMON_FLAGS[@]}" \
  -target arm64-apple-macosx13.0 \
  "${SWIFT_SOURCES[@]}" \
  -o "$BUILD_DIR/MeetingHostTimer-arm64"

# Attempt x86_64 binary for a Universal shareable app bundle
if CLANG_MODULE_CACHE_PATH="$CACHE_DIR" swiftc \
  "${COMMON_FLAGS[@]}" \
  -target x86_64-apple-macosx13.0 \
  "${SWIFT_SOURCES[@]}" \
  -o "$BUILD_DIR/MeetingHostTimer-x86_64" 2>/dev/null; then
  echo "Creating Universal Binary (arm64 + x86_64)..."
  lipo -create \
    "$BUILD_DIR/MeetingHostTimer-arm64" \
    "$BUILD_DIR/MeetingHostTimer-x86_64" \
    -output "$APP_DIR/Contents/MacOS/MeetingHostTimer"
else
  echo "Using arm64 binary..."
  cp "$BUILD_DIR/MeetingHostTimer-arm64" "$APP_DIR/Contents/MacOS/MeetingHostTimer"
fi

chmod +x "$APP_DIR/Contents/MacOS/MeetingHostTimer"

if [ ! -f "$BUILD_DIR/AppIcon.icns" ]; then
  python3 "$ROOT_DIR/scripts/make_icon.py" || true
fi
if [ -f "$BUILD_DIR/AppIcon.icns" ]; then
  cp "$BUILD_DIR/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
fi

cat > "$APP_DIR/Contents/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>MeetingHostTimer</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.junwei.MeetingHostTimer</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>主持计时</string>
    <key>CFBundleDisplayName</key>
    <string>主持计时</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>2.3.0</string>
    <key>CFBundleVersion</key>
    <string>5</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <false/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key>
            <string>com.junwei.MeetingHostTimer.url</string>
            <key>CFBundleURLSchemes</key>
            <array>
                <string>mht</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
EOF

# Ad-hoc codesign so macOS lets it run cleanly locally & when shared
codesign --force --deep --sign - "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"

echo "Built successfully: $APP_DIR"
file "$APP_DIR/Contents/MacOS/MeetingHostTimer"
