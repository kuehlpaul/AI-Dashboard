#!/bin/sh
# Wraps build/Odo.app into a DMG whose window shows Odo, an arrow and the
# Applications folder, plus how to get past the first-launch block.
# Usage: scripts/make-dmg.sh <out.dmg>
#
# Finder lays out the window via AppleScript, so the first run may ask to let
# the terminal control Finder.
set -e
cd "$(dirname "$0")/.."

out="$1"
[ -n "$out" ] || { echo "Usage: $0 <out.dmg>" >&2; exit 1; }
[ -d build/Odo.app ] || { echo "build/Odo.app is missing; run scripts/bundle.sh first" >&2; exit 1; }

volname="Odo"
tmp=$(mktemp -d)
mnt=""
cleanup() {
  [ -n "$mnt" ] && hdiutil detach "$mnt" -quiet -force 2>/dev/null
  rm -rf "$tmp"
}
trap cleanup EXIT

# Background: 1× and 2× in one TIFF, so it is sharp on Retina screens.
swift scripts/make-dmg-background.swift "$tmp/bg.png" 1
swift scripts/make-dmg-background.swift "$tmp/bg@2x.png" 2
tiffutil -cathidpicheck "$tmp/bg.png" "$tmp/bg@2x.png" -out "$tmp/background.tiff" 2>/dev/null

mkdir "$tmp/src"
ditto build/Odo.app "$tmp/src/Odo.app"
ln -s /Applications "$tmp/src/Applications"
mkdir "$tmp/src/.background"
cp "$tmp/background.tiff" "$tmp/src/.background/background.tiff"

# A volume of the same name may already be mounted (an older Odo.dmg).
if [ -d "/Volumes/$volname" ]; then
  echo "/Volumes/$volname is already mounted; eject it first" >&2
  exit 1
fi

hdiutil create -quiet -srcfolder "$tmp/src" -volname "$volname" -fs HFS+ \
  -format UDRW -size 60m "$tmp/rw.dmg"
mnt="/Volumes/$volname"
hdiutil attach -quiet -readwrite -noverify -noautoopen "$tmp/rw.dmg"
# The window is 640×420 points; the positions match make-dmg-background.swift.
osascript <<EOF
tell application "Finder"
  tell disk "$volname"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    -- 420 points of content plus the 28-point title bar.
    set bounds of container window to {200, 120, 840, 568}
    set opts to the icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 112
    set text size of opts to 13
    set background picture of opts to file ".background:background.tiff"
    set position of item "Odo.app" of container window to {170, 170}
    set position of item "Applications" of container window to {470, 170}
    -- Out of sight for anyone who has Finder show hidden files.
    repeat with n in {".background", ".fseventsd", ".VolumeIcon.icns"}
      if exists item n of container window then set position of item n of container window to {320, 700}
    end repeat
    update without registering applications
    delay 1
    close
  end tell
end tell
EOF

# Volume icon: the app icon. Only after the layout: Finder's pass removes it.
cp Resources/AppIcon.icns "$mnt/.VolumeIcon.icns"
SetFile -a C "$mnt" 2>/dev/null || xattr -wx com.apple.FinderInfo \
  "0000000000000000040000000000000000000000000000000000000000000000" "$mnt"

sync
hdiutil detach "$mnt" -quiet
mnt=""
rm -f "$out"
hdiutil convert -quiet "$tmp/rw.dmg" -format UDZO -imagekey zlib-level=9 -o "$out"
echo "Done: $out"
