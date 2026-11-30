#!/bin/sh
# Odo bridge: Claude Code runs this as its status line command and passes the status
# line JSON on stdin. The script stores it so the menu bar app can read rate_limits,
# and prints nothing.
#
# Input without rate_limits (a session before its first answer) is ignored, so it
# cannot replace the last known values.
dir="$HOME/Library/Application Support/Odo"
input=$(cat)
case "$input" in
  *'"rate_limits"'*) ;;
  *) exit 0 ;;
esac
mkdir -p "$dir" 2>/dev/null
tmp="$dir/statusline.json.tmp.$$"
printf '%s' "$input" > "$tmp" && mv -f "$tmp" "$dir/statusline.json"
exit 0
