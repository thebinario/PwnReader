#!/usr/bin/env bash
# Tap/swipe/type in the running KOReader emulator window (window coordinates, 600x800).
#   scripts/emu-tap.sh tap X Y | swipe X1 Y1 X2 Y2 | key NAME | type TEXT
set -euo pipefail
export DISPLAY="${DISPLAY:-:0}"
win="$(xdotool search --name KOReader | head -1)"
case "$1" in
  tap) xdotool mousemove --window "$win" "$2" "$3"; sleep 0.15; xdotool click 1 ;;
  swipe) xdotool mousemove --window "$win" "$2" "$3"; xdotool mousedown 1; sleep 0.1
         xdotool mousemove --window "$win" "$4" "$5"; sleep 0.1; xdotool mouseup 1 ;;
  key) xdotool key --window "$win" "$2" ;;
  type) xdotool type --window "$win" --delay 60 "$2" ;;
  *) echo "usage: $0 tap|swipe|key|type ..." >&2; exit 2 ;;
esac
