#!/bin/bash
set -euo pipefail

APP_NAME="TrackingScreenRecorder"
BUILD_DIR=".build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RESOURCES_DIR="$CONTENTS/Resources"

echo "Building $APP_NAME..."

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

# Copy app icon
if [ -d "Resources/AppIcon.appiconset" ]; then
    cp -R Resources/AppIcon.appiconset "$RESOURCES_DIR/"
    echo "App icon copied."
fi

# Ad-hoc codesign
echo "Codesigning..."
codesign --force --sign - \
    --entitlements Resources/entitlements.plist \
    "$APP_BUNDLE"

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
