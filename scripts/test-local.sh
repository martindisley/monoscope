#!/bin/bash
# Run the real Cocoa/WebKit unit and local OAuth integration tests without xcodebuild.
# Useful when Xcode's IDE plugins are unavailable; no installation or real sign-in needed.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEMP_ROOT="${TMPDIR:-/tmp/}"
if [[ -d "${TEMP_ROOT%/}/opencode" ]]; then
    TEMP_ROOT="${TEMP_ROOT%/}/opencode/"
fi
BUILD="$(mktemp -d "${TEMP_ROOT%/}/monoscope-tests.XXXXXX")"
DEVELOPER="$(xcode-select -p)"
FRAMEWORKS="$DEVELOPER/Platforms/MacOSX.platform/Developer/Library/Frameworks"
TEST_LIBRARIES="$DEVELOPER/Platforms/MacOSX.platform/Developer/usr/lib"
BUNDLE="$BUILD/MonoscopeTests.xctest"
RUNNER="$BUILD/MonoscopeLocalTests.app"
TARGET="$(uname -m)-apple-macosx13.0"
mkdir -p "$BUNDLE/Contents/MacOS" "$RUNNER/Contents/MacOS"

sources=()
while IFS= read -r -d '' source; do
    sources+=("$source")
done < <(find "$ROOT/Monoscope" -name '*.swift' ! -name main.swift -print0)

xcrun swiftc -swift-version 5 -target "$TARGET" -g -D DEBUG -enable-testing \
    -emit-library -emit-module -module-name Monoscope \
    -emit-module-path "$BUILD/Monoscope.swiftmodule" \
    "${sources[@]}" -o "$BUILD/libMonoscope.dylib"

xcrun swiftc -swift-version 5 -target "$TARGET" -g -emit-library -module-name MonoscopeTests \
    -I "$BUILD" -L "$BUILD" -lMonoscope -F "$FRAMEWORKS" -framework XCTest \
    -I "$TEST_LIBRARIES" -L "$TEST_LIBRARIES" -lXCTestSwiftSupport \
    -Xlinker -rpath -Xlinker "$BUILD" \
    -Xlinker -rpath -Xlinker "$FRAMEWORKS" \
    -Xlinker -rpath -Xlinker "$TEST_LIBRARIES" \
    "$ROOT"/MonoscopeTests/*.swift -o "$BUNDLE/Contents/MacOS/MonoscopeTests"

cat > "$BUNDLE/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>MonoscopeTests</string>
<key>CFBundleIdentifier</key><string>com.monoscope.LocalTests</string>
<key>CFBundlePackageType</key><string>BNDL</string>
</dict></plist>
PLIST

xcrun swiftc -swift-version 5 -target "$TARGET" -parse-as-library \
    -I "$TEST_LIBRARIES" -L "$TEST_LIBRARIES" -lXCTestSwiftSupport \
    -F "$FRAMEWORKS" -framework XCTest \
    -Xlinker -rpath -Xlinker "$FRAMEWORKS" \
    -Xlinker -rpath -Xlinker "$TEST_LIBRARIES" \
    "$ROOT/scripts/LocalTestRunner.swift" -o "$RUNNER/Contents/MacOS/MonoscopeLocalTests"

cat > "$RUNNER/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>MonoscopeLocalTests</string>
<key>CFBundleIdentifier</key><string>com.monoscope.LocalTestRunner</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsArbitraryLoads</key><true/></dict>
</dict></plist>
PLIST

echo "Test artifacts: $BUILD"
NSUnbufferedIO=YES "$RUNNER/Contents/MacOS/MonoscopeLocalTests" "$BUNDLE" "${1:-}"
