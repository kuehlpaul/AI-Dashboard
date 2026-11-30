#!/bin/sh
# Builds the download: a universal Odo.app in a DMG, "build/Odo-<version>.dmg".
# The version comes from CFBundleShortVersionString in Resources/Info.plist.
#
# The app is signed ad hoc only (no Developer ID), so macOS asks downloaders to
# allow it once under System Settings → Privacy & Security. The DMG window and
# the README say how.
set -e
cd "$(dirname "$0")/.."

version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
./scripts/bundle.sh --universal

dmg="build/Odo-$version.dmg"
./scripts/make-dmg.sh "$dmg"
rm -rf build/Odo.app
sha=$(shasum -a 256 "$dmg" | cut -d' ' -f1)
echo
echo "Next:"
echo "  gh release create v$version $dmg --title \"Odo $version\""
echo "  then in kuehlpaul/homebrew-tap, Casks/odo.rb:"
echo "    version \"$version\""
echo "    sha256 \"$sha\""
