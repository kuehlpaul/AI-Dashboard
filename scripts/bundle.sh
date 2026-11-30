#!/bin/sh
# Builds a release binary and wraps it into "build/Odo.app".
# With --universal: one binary for Apple Silicon and Intel (for downloads).
# With --install: replaces ~/Applications/Odo.app with the new build and starts it.
set -e
cd "$(dirname "$0")/.."

universal=no
install=no
for arg in "$@"; do
  case "$arg" in
    --universal) universal=yes ;;
    --install) install=yes ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done

if [ "$universal" = yes ]; then
  set -- -c release --arch arm64 --arch x86_64
else
  set -- -c release
fi
swift build "$@"
bin="$(swift build "$@" --show-bin-path)/Odo"

app="build/Odo.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/Odo"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$app"

if [ "$install" != yes ]; then
  echo "Done: $app"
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
echo "Installed and started: $installed"
