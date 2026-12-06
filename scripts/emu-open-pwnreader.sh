#!/usr/bin/env bash
# From KOReader's file manager (fresh emulator), open PwnReader > Open PwnReader by tapping through the menus.
# Assumes a freshly started emulator showing the file manager with no menu open (Escape there asks to exit).
# Coordinates are for the 600x800 emulator with the stock Linux build (Tools > page 2 > More tools > PwnReader).
set -euo pipefail
cd "$(dirname "$0")/.."
T() { bash scripts/emu-tap.sh tap "$1" "$2"; sleep "${3:-1.5}"; }
T 300 8; T 183 27; T 372 583; T 100 181; T 100 537; T 120 78 8
