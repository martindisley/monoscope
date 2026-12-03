#!/bin/bash
set -euo pipefail

# Builds Monoscope with Apple's Command Line Tools; full Xcode is not required.

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="$REPO_DIR/.build"
APP_PATH="$BUILD_DIR/Release/Monoscope.app"
CONTENTS_PATH="$APP_PATH/Contents"
RESOURCES_PATH="$CONTENTS_PATH/Resources"
EXECUTABLE_PATH="$CONTENTS_PATH/MacOS/Monoscope"
SDK_PATH="$(xcrun --show-sdk-path)"
ARCH="$(uname -m)"
INSTALL=false
UNIVERSAL=false
VERSION="$(bash "$REPO_DIR/scripts/version.sh")"
BUILD_NUMBER="${MONOSCOPE_BUILD_NUMBER:-1}"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --install) INSTALL=true ;;
        --universal) UNIVERSAL=true ;;
        *) echo "Usage: $0 [--install] [--universal]" >&2; exit 2 ;;
    esac
    shift
done

if [[ ! "$BUILD_NUMBER" =~ ^[1-9][0-9]*$ ]]; then
    echo "MONOSCOPE_BUILD_NUMBER must be a positive integer" >&2
    exit 2
fi

SOURCES=(
    "$REPO_DIR"/Monoscope/App/*.swift
    "$REPO_DIR"/Monoscope/Core/*.swift
    "$REPO_DIR"/Monoscope/Settings/*.swift
    "$REPO_DIR"/Monoscope/UI/*.swift
    "$REPO_DIR"/Monoscope/Utilities/*.swift
)

if ! xcrun swiftc -target "$ARCH-apple-macosx13.0" -sdk "$SDK_PATH" -framework Cocoa -typecheck -e "import Cocoa"; then
    echo "The active Command Line Tools cannot compile macOS frameworks." >&2
    echo "Reinstall the Command Line Tools that match this macOS version, then run this script again." >&2
    exit 1
fi

echo "Building Monoscope with Command Line Tools..."
/bin/rm -rf "$APP_PATH"
/bin/mkdir -p "$RESOURCES_PATH" "$CONTENTS_PATH/MacOS"

/bin/cp "$REPO_DIR/Monoscope/App/Info.plist" "$CONTENTS_PATH/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleExecutable Monoscope" "$CONTENTS_PATH/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.monoscope.Monoscope" "$CONTENTS_PATH/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleName Monoscope" "$CONTENTS_PATH/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleDevelopmentRegion en" "$CONTENTS_PATH/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$CONTENTS_PATH/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$CONTENTS_PATH/Info.plist"

/bin/cp "$REPO_DIR/Monoscope/Resources/filter-rules.json" "$RESOURCES_PATH/"
/bin/cp "$REPO_DIR/Monoscope/Resources/filter-rules-strict.json" "$RESOURCES_PATH/"
/bin/cp "$REPO_DIR/Monoscope/Resources/Assets.xcassets/MonoscopeLogo.imageset/logo_256.png" "$RESOURCES_PATH/MonoscopeLogo.png"

ICONSET_PATH="$BUILD_DIR/AppIcon.iconset"
/bin/rm -rf "$ICONSET_PATH"
/bin/mkdir -p "$ICONSET_PATH"
/bin/cp "$REPO_DIR/Monoscope/Resources/Assets.xcassets/AppIcon.appiconset/appicon_16.png" "$ICONSET_PATH/icon_16x16.png"
/bin/cp "$REPO_DIR/Monoscope/Resources/Assets.xcassets/AppIcon.appiconset/appicon_16@2x.png" "$ICONSET_PATH/icon_16x16@2x.png"
/bin/cp "$REPO_DIR/Monoscope/Resources/Assets.xcassets/AppIcon.appiconset/appicon_32.png" "$ICONSET_PATH/icon_32x32.png"
/bin/cp "$REPO_DIR/Monoscope/Resources/Assets.xcassets/AppIcon.appiconset/appicon_32@2x.png" "$ICONSET_PATH/icon_32x32@2x.png"
/bin/cp "$REPO_DIR/Monoscope/Resources/Assets.xcassets/AppIcon.appiconset/appicon_128.png" "$ICONSET_PATH/icon_128x128.png"
/bin/cp "$REPO_DIR/Monoscope/Resources/Assets.xcassets/AppIcon.appiconset/appicon_128@2x.png" "$ICONSET_PATH/icon_128x128@2x.png"
/bin/cp "$REPO_DIR/Monoscope/Resources/Assets.xcassets/AppIcon.appiconset/appicon_256.png" "$ICONSET_PATH/icon_256x256.png"
/bin/cp "$REPO_DIR/Monoscope/Resources/Assets.xcassets/AppIcon.appiconset/appicon_256@2x.png" "$ICONSET_PATH/icon_256x256@2x.png"
/bin/cp "$REPO_DIR/Monoscope/Resources/Assets.xcassets/AppIcon.appiconset/appicon_512.png" "$ICONSET_PATH/icon_512x512.png"
/bin/cp "$REPO_DIR/Monoscope/Resources/Assets.xcassets/AppIcon.appiconset/appicon_512@2x.png" "$ICONSET_PATH/icon_512x512@2x.png"
/usr/bin/iconutil -c icns "$ICONSET_PATH" -o "$RESOURCES_PATH/AppIcon.icns"

ARCHITECTURES=("$ARCH")
if [[ "$UNIVERSAL" == true ]]; then
    ARCHITECTURES=(arm64 x86_64)
fi
BINARIES=()
for arch in "${ARCHITECTURES[@]}"; do
    binary="$BUILD_DIR/Release/Monoscope-$arch"
    xcrun swiftc \
        -swift-version 5 -O \
        -target "$arch-apple-macosx13.0" \
        -sdk "$SDK_PATH" \
        -framework Cocoa \
        -framework SwiftUI \
        -framework WebKit \
        -framework Combine \
        -o "$binary" \
        "${SOURCES[@]}"
    BINARIES+=("$binary")
done
xcrun lipo -create "${BINARIES[@]}" -output "$EXECUTABLE_PATH"

/usr/bin/codesign --force --options runtime --sign - "$APP_PATH"
/usr/bin/codesign --verify --strict "$APP_PATH"
echo "Built $APP_PATH"

if [[ "$INSTALL" == true ]]; then
    echo "Installing to /Applications..."
    /bin/rm -rf "/Applications/Monoscope.app"
    /usr/bin/ditto "$APP_PATH" "/Applications/Monoscope.app"
    /usr/bin/codesign --force --sign - "/Applications/Monoscope.app"
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "/Applications/Monoscope.app"
    echo "Installed /Applications/Monoscope.app"
fi
