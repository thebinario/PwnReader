#!/usr/bin/env bash
# Run the KOReader emulator with a Kindle-like screen (600x800, 167 dpi: the same preset as `kodev run -s kindle`).
#   scripts/run-emulator.sh [path-to-open]     env: KO_DIR, W, H, DPI, LOG
# Logs go to $LOG (default: $KO_DIR/emulator.log); crash.log is written by KOReader in its working directory.
set -euo pipefail
KO_DIR="${KO_DIR:-$HOME/koreader-emu}"
W="${W:-600}"; H="${H:-800}"; DPI="${DPI:-167}"
LOG="${LOG:-$KO_DIR/emulator.log}"
cd "$KO_DIR/lib/koreader"
export EMULATE_READER_W="$W" EMULATE_READER_H="$H" EMULATE_READER_DPI="$DPI"
export SDL_VIDEODRIVER="${SDL_VIDEODRIVER:-}"   # empty = SDL decides (WSLg: wayland/x11)
[ -z "$SDL_VIDEODRIVER" ] && unset SDL_VIDEODRIVER
echo "KOReader emulator ${W}x${H} @${DPI}dpi, log: $LOG"
exec ./koreader.sh "$@" 2>&1 | tee "$LOG"
