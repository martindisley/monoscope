#!/bin/bash
# Package a previously built, ad-hoc-signed universal app without rebuilding it.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="$(bash "$ROOT/scripts/version.sh")"
APP="$ROOT/.build/Release/Monoscope.app"
OUTPUT="$ROOT/.build/dist"
NAME="Monoscope-$VERSION-universal.zip"

ACTUAL_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
[[ "$ACTUAL_VERSION" == "$VERSION" ]] || { echo "Built app has the wrong version" >&2; exit 1; }
ARCHITECTURES=" $(xcrun lipo -archs "$APP/Contents/MacOS/Monoscope") "
if [[ "$ARCHITECTURES" != *" arm64 "* || "$ARCHITECTURES" != *" x86_64 "* ]]; then
    echo "Expected a universal arm64/x86_64 app, got:$ARCHITECTURES" >&2
    exit 1
fi
codesign --verify --strict "$APP"
mkdir -p "$OUTPUT"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$OUTPUT/$NAME"
(
    cd "$OUTPUT"
    shasum -a 256 "$NAME" > "$NAME.sha256"
    shasum -a 256 -c "$NAME.sha256"
)
echo "Packaged $OUTPUT/$NAME"
