#!/usr/bin/env bash
# Screenshot of the running KOReader emulator window (X11 / XWayland under WSLg).
#   scripts/emu-shot.sh out.png
set -euo pipefail
export DISPLAY="${DISPLAY:-:0}"
win="$(xdotool search --name KOReader | head -1)"
[ -n "$win" ] || { echo "no KOReader window found" >&2; exit 1; }
import -window "$win" "$1"
identify -format '%wx%h\n' "$1"
