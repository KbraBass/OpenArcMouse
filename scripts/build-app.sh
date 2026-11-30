#!/bin/bash
set -e

DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )/.." && pwd )"
cd "$DIR"

VERSION="${VERSION:-0.2.0}"
BUILD_NUMBER="${BUILD_NUMBER:-5}"

echo "=== Building OpenArcMouse v${VERSION} (Release) ==="
swift build -c release

APP_NAME="OpenArcMouse.app"
BUILD_DIR="$DIR/build"
APP_DIR="$BUILD_DIR/$APP_NAME"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

echo "=== Creating App Bundle: $APP_DIR ==="
rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR"
mkdir -p "$RESOURCES_DIR"

# Copy binary
cp ".build/release/OpenArcMouse" "$MACOS_DIR/OpenArcMouse"

# Generate or copy App Icon
# Auto-generate .icns from the light mode PNG if the .icns is missing or stale
if [ -f "Resources/AppIconLight.png" ]; then
    if [ ! -f "Resources/AppIcon.icns" ] || [ "Resources/AppIconLight.png" -nt "Resources/AppIcon.icns" ]; then
        echo "=== Regenerating AppIcon.icns from AppIconLight.png ==="
        ICONSET_DIR="$DIR/.build/iconset.iconset"
        rm -rf "$ICONSET_DIR"
        mkdir -p "$ICONSET_DIR"
        sips -z 16 16 "Resources/AppIconLight.png" --out "$ICONSET_DIR/icon_16x16.png"
        sips -z 32 32 "Resources/AppIconLight.png" --out "$ICONSET_DIR/icon_16x16@2x.png"
        sips -z 32 32 "Resources/AppIconLight.png" --out "$ICONSET_DIR/icon_32x32.png"
        sips -z 64 64 "Resources/AppIconLight.png" --out "$ICONSET_DIR/icon_32x32@2x.png"
        sips -z 128 128 "Resources/AppIconLight.png" --out "$ICONSET_DIR/icon_128x128.png"
        sips -z 256 256 "Resources/AppIconLight.png" --out "$ICONSET_DIR/icon_128x128@2x.png"
        sips -z 256 256 "Resources/AppIconLight.png" --out "$ICONSET_DIR/icon_256x256.png"
        sips -z 512 512 "Resources/AppIconLight.png" --out "$ICONSET_DIR/icon_256x256@2x.png"
        sips -z 512 512 "Resources/AppIconLight.png" --out "$ICONSET_DIR/icon_512x512.png"
        sips -z 1024 1024 "Resources/AppIconLight.png" --out "$ICONSET_DIR/icon_512x512@2x.png"
        iconutil -c icns "$ICONSET_DIR" -o "Resources/AppIcon.icns"
        rm -rf "$ICONSET_DIR"
    fi
fi

# Copy App Icon into the bundle
if [ -f "Resources/AppIcon.icns" ]; then
    cp "Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi


# Generate Info.plist
cat <<EOF > "$CONTENTS_DIR/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>OpenArcMouse</string>
    <key>CFBundleIdentifier</key>
    <string>com.openarc.mouse</string>
    <key>CFBundleName</key>
    <string>OpenArcMouse</string>
    <key>CFBundleDisplayName</key>
    <string>OpenArcMouse</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSInputMonitoringUsageDescription</key>
    <string>OpenArcMouse uses Input Monitoring to read your Microsoft Arc Mouse directly, enabling 3-finger gestures and raw hardware diagnostics. Natural scrolling and Button-2 gestures do not require this permission.</string>
    <key>NSAccessibilityUsageDescription</key>
    <string>OpenArcMouse uses Accessibility to intercept and remap events from your Microsoft Arc Mouse (natural scrolling direction and swipe gestures) without affecting other input devices.</string>
</dict>
</plist>
EOF

# Code sign with stable designated requirement to preserve Accessibility TCC across rebuilds
echo "=== Signing OpenArcMouse.app ==="
codesign --force --deep --sign - -r='designated => identifier "com.openarc.mouse"' "$APP_DIR"

echo "=== OpenArcMouse.app successfully packaged and signed at: $APP_DIR ==="
