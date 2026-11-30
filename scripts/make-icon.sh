#!/bin/sh
# Regenerates Resources/AppIcon.icns from scripts/make-icon.swift.
set -e
cd "$(dirname "$0")/.."

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/AppIcon.iconset"
swift scripts/make-icon.swift "$tmp/AppIcon.iconset"
iconutil -c icns "$tmp/AppIcon.iconset" -o Resources/AppIcon.icns
echo "Done: Resources/AppIcon.icns"
