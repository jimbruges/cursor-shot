#!/bin/bash
set -euo pipefail

APP_NAME="CursorShot"
BUILD_DIR=".build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
DMG_NAME="$APP_NAME-1.0.0.dmg"
DMG_PATH="$BUILD_DIR/$DMG_NAME"
VOLUME_NAME="$APP_NAME"

echo "Building $APP_NAME..."

# Run the app build
./build.sh

echo ""
echo "Creating DMG..."

# Clean previous DMG
rm -f "$DMG_PATH"

# Create a temporary directory for DMG contents
DMG_TEMP="$BUILD_DIR/dmg-temp"
rm -rf "$DMG_TEMP"
mkdir -p "$DMG_TEMP"

# Copy app bundle to temp
cp -R "$APP_BUNDLE" "$DMG_TEMP/"

# Create symlink to Applications for drag-to-install
ln -s /Applications "$DMG_TEMP/Applications"

# Create DMG
hdiutil create -volname "$VOLUME_NAME" \
    -srcfolder "$DMG_TEMP" \
    -ov -format UDZO \
    "$DMG_PATH"

# Clean up temp
rm -rf "$DMG_TEMP"

echo ""
echo "DMG created: $DMG_PATH"

# Remove quarantine from DMG
xattr -cr "$DMG_PATH"
echo ""
echo "To publish a GitHub release:"
echo "  1. Create a new tag: git tag v1.0.0"
echo "  2. Push the tag: git push origin v1.0.0"
echo "  3. Create a release on GitHub and attach: $DMG_PATH"
