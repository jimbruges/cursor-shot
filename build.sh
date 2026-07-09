#!/bin/bash
set -euo pipefail

APP_NAME="CursorShot"
BUILD_DIR=".build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RESOURCES_DIR="$CONTENTS/Resources"

echo "Building $APP_NAME..."

# Auto-increment build number in Info.plist and source
PLIST="Resources/Info.plist"
CURRENT=$(grep -A1 'CFBundleVersion' "$PLIST" | grep string | sed 's/.*<string>\(.*\)<\/string>.*/\1/')
NEXT=$((CURRENT + 1))
sed -i '' "s|<string>$CURRENT</string>|<string>$NEXT</string>|" "$PLIST"
sed -i '' "s|let buildVersion = \".*\"|let buildVersion = \"$NEXT\"|" Sources/TrackingScreenRecorder/TrackingScreenRecorder.swift
echo "Build $NEXT"

# Clean previous build
rm -rf "$APP_BUNDLE"

# Build with SwiftPM
swift build -c release 2>&1

# Get the built executable
EXECUTABLE="$BUILD_DIR/release/$APP_NAME"
if [ ! -f "$EXECUTABLE" ]; then
    echo "Error: Build failed. Executable not found at $EXECUTABLE"
    exit 1
fi

# Create app bundle structure
echo "Creating app bundle..."
mkdir -p "$MACOS_DIR"
mkdir -p "$RESOURCES_DIR"

# Copy executable
cp "$EXECUTABLE" "$MACOS_DIR/$APP_NAME"

# Copy Info.plist
cp Resources/Info.plist "$CONTENTS/"

# Copy entitlements (for codesigning)
cp Resources/entitlements.plist "$RESOURCES_DIR/"

# Build app icon (.icns)
echo "Building app icon..."
ICONSET_DIR="/tmp/CursorShot.iconset"
ICNS_FILE="/tmp/AppIcon.icns"

python3 -c "
from PIL import Image
import os

src = Image.open('Resources/AppIcon.appiconset/icon_512x512.png')
if src.mode != 'RGBA':
    src = src.convert('RGBA')
w, h = src.size
if w != h:
    side = max(w, h)
    sq = Image.new('RGBA', (side, side), (0, 0, 0, 0))
    sq.paste(src, ((side - w) // 2, (side - h) // 2))
    src = sq

os.makedirs('$ICONSET_DIR', exist_ok=True)
sizes = [
    ('icon_16x16.png', 16),
    ('[EMAIL]', 32),
    ('icon_32x32.png', 32),
    ('[EMAIL]', 64),
    ('icon_128x128.png', 128),
    ('[EMAIL]', 256),
    ('icon_256x256.png', 256),
    ('[EMAIL]', 512),
    ('icon_512x512.png', 512),
    ('[EMAIL]', 1024),
]
for filename, size in sizes:
    resized = src.resize((size, size), Image.LANCZOS)
    resized.save(os.path.join('$ICONSET_DIR', filename), 'PNG')
"

iconutil -c icns "$ICONSET_DIR" -o "$ICNS_FILE"
cp "$ICNS_FILE" "$RESOURCES_DIR/AppIcon.icns"
echo "App icon built."

# Ad-hoc codesign
echo "Codesigning..."
codesign --force --sign - \
    --entitlements Resources/entitlements.plist \
    "$APP_BUNDLE"

# Remove quarantine attribute
xattr -cr "$APP_BUNDLE"

echo ""
echo "Build complete!"
echo ""
echo "  $APP_BUNDLE"
echo ""
echo "To install:"
echo "  1. Drag '$APP_NAME.app' to your Applications folder"
echo "  2. On first launch, grant Screen Recording permission when prompted"
echo "  3. For global hotkeys, grant Accessibility permission in System Settings > Privacy & Security"
echo ""
echo "Usage:"
echo "  - Click the menu bar icon to start/stop recording"
echo "  - Fn+Click anywhere to start/stop recording"
echo "  - Plain click shows a zoom animation at the click point"
echo "  - Fn+Scroll to zoom in/out the recording area"
echo "  - Recordings are saved to ~/Desktop by default"
echo ""
