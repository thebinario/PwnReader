#!/usr/bin/env bash
# Reinstall the plugin and restart the emulator in the background (log: $KO_DIR/emulator.log).
set -euo pipefail
cd "$(dirname "$0")/.."
export KO_DIR="${KO_DIR:-$HOME/koreader-emu}"
pkill -f "koreader/luajit" 2>/dev/null || true; pkill -f reader.lua 2>/dev/null || true; sleep 2
bash scripts/install-local.sh "$KO_DIR"
export SDL_VIDEODRIVER="${SDL_VIDEODRIVER:-x11}" DISPLAY="${DISPLAY:-:0}"
nohup bash scripts/run-emulator.sh >/dev/null 2>&1 &
for _ in $(seq 1 60); do xdotool search --name KOReader >/dev/null 2>&1 && break; sleep 1; done
sleep 6
echo "emulator up"
