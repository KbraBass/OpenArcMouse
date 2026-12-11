#!/bin/bash
set -e

DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )/.." && pwd )"
cd "$DIR"

VERSION="${VERSION:-0.4.0}"
BUILD_NUMBER="${BUILD_NUMBER:-10}"

# Optional: build for specific architectures, e.g. ARCHS="arm64 x86_64" for a
# universal binary. Default (empty): the host architecture.
SWIFT_ARCH_ARGS=""
for ARCH in ${ARCHS:-}; do
    SWIFT_ARCH_ARGS="${SWIFT_ARCH_ARGS} --arch ${ARCH}"
done

echo "=== Building OpenArcMouse v${VERSION} (Release) ==="
swift build -c release ${SWIFT_ARCH_ARGS}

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

# Copy binary.
# Product location varies between SwiftPM backends and toolchain versions:
#   - legacy SwiftPM:            .build/release/            (single-arch) or
#                                .build/<triple>/release/  (cross-arch)
#   - XCBuild backend (Swift 6.2+/Xcode 26): .build/out/Products/Release/
# Resolve the location via --show-bin-path, with a tree search as fallback.
BIN_DIR="$(swift build -c release ${SWIFT_ARCH_ARGS} --show-bin-path 2>/dev/null | tail -1 || true)"
[ -n "$BIN_DIR" ] || BIN_DIR=".build/release"
BIN_PATH="$BIN_DIR/OpenArcMouse"

if [ ! -f "$BIN_PATH" ]; then
    echo "Binary not at $BIN_PATH — searching .build/ ..."
    # Ask for at least the host arch; ARCHS may be empty for host builds.
    WANTED_ARCHS="${ARCHS:-$(uname -m)}"
    WANTED_COUNT=$(echo $WANTED_ARCHS | wc -w | tr -d ' ')
    BEST_PATH=""
    BEST_SCORE=0
    BEST_RELEASE=0
    BEST_DEPTH=999999
    while IFS= read -r f; do
        [ -f "$f" ] || continue
        score=0
        archs_list="$(lipo -archs "$f" 2>/dev/null || true)"
        for a in $WANTED_ARCHS; do
            case "$archs_list" in *"$a"*) score=$((score + 1));; esac
        done
        release=0
        case "$f" in
            */Release/* | */release/*) release=1 ;;
        esac
        # Rank candidates: more of the wanted archs > release over debug >
        # shortest path (the real product dir over per-arch intermediates).
        if [ "$score" -gt "$BEST_SCORE" ] ||
           { [ "$score" -eq "$BEST_SCORE" ] && [ "$release" -gt "$BEST_RELEASE" ]; } ||
           { [ "$score" -eq "$BEST_SCORE" ] && [ "$release" -eq "$BEST_RELEASE" ] && [ -n "$BEST_PATH" ] && [ ${#f} -lt "$BEST_DEPTH" ]; }; then
            BEST_SCORE=$score
            BEST_RELEASE=$release
            BEST_PATH="$f"
            BEST_DEPTH=${#f}
        fi
    done <<EOF_CANDIDATES
$(find .build -type f -name OpenArcMouse -not -path "*dSYM*" 2>/dev/null)
EOF_CANDIDATES
    if [ "$BEST_SCORE" -eq "$WANTED_COUNT" ] && [ -n "$BEST_PATH" ]; then
        BIN_PATH="$BEST_PATH"
    else
        echo "ERROR: could not locate a built OpenArcMouse binary containing [$WANTED_ARCHS]." >&2
        echo "Candidates found under .build/:" >&2
        find .build -type f -name OpenArcMouse 2>/dev/null >&2 || true
        exit 1
    fi
fi

echo "Using built binary: $BIN_PATH ($(lipo -archs "$BIN_PATH"))"
cp "$BIN_PATH" "$MACOS_DIR/OpenArcMouse"

# App Icon — dual appearance (light + dark) via a compiled asset catalog,
# with a single-appearance (light) .icns fallback when actool is unavailable.
ICON_WORK="$DIR/.build/icon-work"
rm -rf "$ICON_WORK"
mkdir -p "$ICON_WORK"
ICON_ASSET_OK=0

if [ -f "Resources/AppIconLight.png" ] && [ -f "Resources/AppIconDark.png" ] && command -v actool >/dev/null 2>&1; then
    echo "=== Building dual-appearance AppIcon asset catalog (light + dark) ==="
    CATALOG_DIR="$ICON_WORK/Assets.xcassets"
    APPICONSET="$CATALOG_DIR/AppIcon.appiconset"
    mkdir -p "$APPICONSET"

    gen_icon_sizes() {  # gen_icon_sizes <source.png> <filename-suffix>
        local src="$1" suffix="$2"
        sips -z 16 16 "$src" --out "$APPICONSET/AppIcon16${suffix}.png" >/dev/null
        sips -z 32 32 "$src" --out "$APPICONSET/AppIcon16@2x${suffix}.png" >/dev/null
        sips -z 32 32 "$src" --out "$APPICONSET/AppIcon32${suffix}.png" >/dev/null
        sips -z 64 64 "$src" --out "$APPICONSET/AppIcon32@2x${suffix}.png" >/dev/null
        sips -z 128 128 "$src" --out "$APPICONSET/AppIcon128${suffix}.png" >/dev/null
        sips -z 256 256 "$src" --out "$APPICONSET/AppIcon128@2x${suffix}.png" >/dev/null
        sips -z 256 256 "$src" --out "$APPICONSET/AppIcon256${suffix}.png" >/dev/null
        sips -z 512 512 "$src" --out "$APPICONSET/AppIcon256@2x${suffix}.png" >/dev/null
        sips -z 512 512 "$src" --out "$APPICONSET/AppIcon512${suffix}.png" >/dev/null
        sips -z 1024 1024 "$src" --out "$APPICONSET/AppIcon512@2x${suffix}.png" >/dev/null
    }
    gen_icon_sizes "Resources/AppIconLight.png" ""
    gen_icon_sizes "Resources/AppIconDark.png" "Dark"

    cat > "$APPICONSET/Contents.json" <<'ICONJSON'
{
  "images" : [
    { "idiom" : "mac", "scale" : "1x", "size" : "16x16", "filename" : "AppIcon16.png" },
    { "idiom" : "mac", "scale" : "1x", "size" : "16x16", "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ], "filename" : "AppIcon16Dark.png" },
    { "idiom" : "mac", "scale" : "2x", "size" : "16x16", "filename" : "AppIcon16@2x.png" },
    { "idiom" : "mac", "scale" : "2x", "size" : "16x16", "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ], "filename" : "AppIcon16@2xDark.png" },
    { "idiom" : "mac", "scale" : "1x", "size" : "32x32", "filename" : "AppIcon32.png" },
    { "idiom" : "mac", "scale" : "1x", "size" : "32x32", "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ], "filename" : "AppIcon32Dark.png" },
    { "idiom" : "mac", "scale" : "2x", "size" : "32x32", "filename" : "AppIcon32@2x.png" },
    { "idiom" : "mac", "scale" : "2x", "size" : "32x32", "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ], "filename" : "AppIcon32@2xDark.png" },
    { "idiom" : "mac", "scale" : "1x", "size" : "128x128", "filename" : "AppIcon128.png" },
    { "idiom" : "mac", "scale" : "1x", "size" : "128x128", "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ], "filename" : "AppIcon128Dark.png" },
    { "idiom" : "mac", "scale" : "2x", "size" : "128x128", "filename" : "AppIcon128@2x.png" },
    { "idiom" : "mac", "scale" : "2x", "size" : "128x128", "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ], "filename" : "AppIcon128@2xDark.png" },
    { "idiom" : "mac", "scale" : "1x", "size" : "256x256", "filename" : "AppIcon256.png" },
    { "idiom" : "mac", "scale" : "1x", "size" : "256x256", "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ], "filename" : "AppIcon256Dark.png" },
    { "idiom" : "mac", "scale" : "2x", "size" : "256x256", "filename" : "AppIcon256@2x.png" },
    { "idiom" : "mac", "scale" : "2x", "size" : "256x256", "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ], "filename" : "AppIcon256@2xDark.png" },
    { "idiom" : "mac", "scale" : "1x", "size" : "512x512", "filename" : "AppIcon512.png" },
    { "idiom" : "mac", "scale" : "1x", "size" : "512x512", "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ], "filename" : "AppIcon512Dark.png" },
    { "idiom" : "mac", "scale" : "2x", "size" : "512x512", "filename" : "AppIcon512@2x.png" },
    { "idiom" : "mac", "scale" : "2x", "size" : "512x512", "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ], "filename" : "AppIcon512@2xDark.png" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
ICONJSON

    if actool --compile "$ICON_WORK" --platform macosx --minimum-deployment-target 13.0 \
        --app-icon AppIcon --output-partial-info-plist "$ICON_WORK/assetcatalog_info.plist" \
        "$CATALOG_DIR" > "$ICON_WORK/actool.log" 2>&1 \
        && [ -f "$ICON_WORK/Assets.car" ]; then
        cp "$ICON_WORK/Assets.car" "$RESOURCES_DIR/Assets.car"
        if [ -f "$ICON_WORK/AppIcon.icns" ]; then
            cp "$ICON_WORK/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
        elif [ -f "Resources/AppIcon.icns" ]; then
            cp "Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
        fi
        ICON_ASSET_OK=1
    else
        echo "WARNING: actool failed — falling back to single-appearance icns (see $ICON_WORK/actool.log)"
    fi
fi

# Fallback (also the source of the DMG volume icon): single-appearance icns
# from the light PNG. Only used when the asset catalog path is unavailable.
if [ -f "Resources/AppIconLight.png" ] && [ "$ICON_ASSET_OK" -eq 0 ]; then
    if [ ! -f "Resources/AppIcon.icns" ] || [ "Resources/AppIconLight.png" -nt "Resources/AppIcon.icns" ]; then
        echo "=== Regenerating AppIcon.icns from AppIconLight.png (single appearance) ==="
        ICONSET_DIR="$ICON_WORK/AppIcon.iconset"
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
    cp "Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi

# CFBundleIconName is only set when the asset catalog made it into the bundle
ICON_NAME_PLIST=""
if [ "$ICON_ASSET_OK" -eq 1 ]; then
    ICON_NAME_PLIST=$(printf '<key>CFBundleIconName</key>\n    <string>AppIcon</string>\n')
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
    ${ICON_NAME_PLIST}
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
    <key>NSAppleEventsUsageDescription</key>
    <string>OpenArcMouse uses the System Events helper to switch Spaces and Desktops on your behalf — this is more reliable on recent macOS than synthetic key events.</string>
</dict>
</plist>
EOF

# Code sign with stable designated requirement to preserve Accessibility TCC across rebuilds
echo "=== Signing OpenArcMouse.app ==="
codesign --force --deep --sign - -r='designated => identifier "com.openarc.mouse"' "$APP_DIR"

echo "=== OpenArcMouse.app successfully packaged and signed at: $APP_DIR ==="
