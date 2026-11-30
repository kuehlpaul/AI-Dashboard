#!/bin/sh
# Builds the download: a universal Odo.app, zipped as "build/Odo-<version>.zip".
# The version comes from CFBundleShortVersionString in Resources/Info.plist.
#
# The app is signed ad hoc only (no Developer ID), so macOS asks downloaders to
# allow it once under System Settings → Privacy & Security. The README says how.
set -e
cd "$(dirname "$0")/.."

version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
./scripts/bundle.sh --universal

zip="build/Odo-$version.zip"
rm -f "$zip"
# ditto keeps the bundle's signature and attributes intact, unlike zip.
ditto -c -k --keepParent build/Odo.app "$zip"
rm -rf build/Odo.app
echo "Done: $zip"
shasum -a 256 "$zip"
