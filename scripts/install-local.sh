#!/usr/bin/env bash
# Copy the working-tree plugin into the local emulator's plugins folder (a plain copy; the repo is never modified).
#   scripts/install-local.sh [KO_DIR]
set -euo pipefail
cd "$(dirname "$0")/.."
KO_DIR="${1:-${KO_DIR:-$HOME/koreader-emu}}"
dest="$KO_DIR/lib/koreader/plugins/pwnreader.koplugin"
[ -d "$KO_DIR/lib/koreader/plugins" ] || { echo "KOReader not found in $KO_DIR (run scripts/setup-dev.sh)" >&2; exit 1; }
rm -rf "$dest.new"
cp -r pwnreader.koplugin "$dest.new"
find "$dest.new" -name '*.orig' -o -name '*.rej' | xargs -r rm -f
rm -rf "$dest"
mv "$dest.new" "$dest"
echo "installed $(grep -m1 'VERSION' pwnreader.koplugin/pwnreader/config.lua | tr -s ' ') -> $dest"
