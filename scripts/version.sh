#!/bin/bash
# project.yml is the version source; ensure the checked-in Xcode project agrees.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="$(sed -nE 's/^  MARKETING_VERSION: "([0-9]+\.[0-9]+\.[0-9]+)"$/\1/p' "$ROOT/project.yml")"
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Expected a stable X.Y.Z MARKETING_VERSION in project.yml" >&2
    exit 1
fi
PROJECT_VERSIONS="$(awk '/MARKETING_VERSION =/ { gsub(/[;\"]/, "", $3); print $3 }' "$ROOT/Monoscope.xcodeproj/project.pbxproj")"
if [[ -z "$PROJECT_VERSIONS" ]]; then
    echo "No Xcode project version found" >&2
    exit 1
fi
while IFS= read -r version; do
    if [[ "$version" != "$VERSION" ]]; then
        echo "Xcode version $version does not match project.yml ($VERSION)" >&2
        exit 1
    fi
done <<< "$PROJECT_VERSIONS"
echo "$VERSION"
