#!/bin/bash
set -euo pipefail

echo "🔨 Rebuilding Monoscope..."

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DERIVED_DATA_PATH="$REPO_DIR/.derivedData"
APP_PATH="$DERIVED_DATA_PATH/Build/Products/Release/Monoscope.app"

cd "$REPO_DIR"

xcodebuild -project Monoscope.xcodeproj -scheme Monoscope -configuration Release -derivedDataPath "$DERIVED_DATA_PATH" build

if [ -d "$APP_PATH" ]; then
    echo "✅ Build successful!"
    echo "📦 Installing to /Applications..."
    /bin/rm -rf "/Applications/Monoscope.app"
    /usr/bin/ditto "$APP_PATH" "/Applications/Monoscope.app"
    /usr/bin/xattr -cr "/Applications/Monoscope.app"
    /usr/bin/codesign --force --deep --sign - "/Applications/Monoscope.app"
    echo "✅ Installed /Applications/Monoscope.app"

    echo "🔄 Registering with LaunchServices..."
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/Monoscope.app
else
    echo "❌ Build failed: app not found at $APP_PATH"
    exit 1
fi
