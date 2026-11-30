#!/bin/sh
# Builds a release binary and wraps it into "build/Odo.app".
# With --install: replaces ~/Applications/Odo.app with the new build and starts it.
set -e
cd "$(dirname "$0")/.."
swift build -c release
bin="$(swift build -c release --show-bin-path)/Odo"
app="build/Odo.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$bin" "$app/Contents/MacOS/Odo"
cp Resources/Info.plist "$app/Contents/Info.plist"
codesign --force --sign - "$app"

if [ "$1" != "--install" ]; then
  echo "Fertig: $app"
  exit 0
fi

installed="$HOME/Applications/Odo.app"
# Stop every running copy, so the menu bar never shows two.
pkill -x Odo 2>/dev/null || true
mkdir -p "$HOME/Applications"
rm -rf "$installed"
# Move instead of copy: a second bundle with the same id in build/ would be one too many.
mv "$app" "$installed"
open "$installed"
echo "Installiert und gestartet: $installed"
