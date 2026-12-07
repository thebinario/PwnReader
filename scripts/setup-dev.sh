#!/usr/bin/env bash
# One-time setup of a local KOReader emulator on Linux / WSL2 (Ubuntu 24.04), plus tools for tests and screenshots.
#   scripts/setup-dev.sh            # installs apt packages (sudo/root) and downloads KOReader
#   KO_VERSION=v2026.07.1 KO_DIR=$HOME/koreader-emu scripts/setup-dev.sh
# KOReader is downloaded from its official GitHub release and verified against the SHA-256 digest GitHub
# publishes for the asset. Nothing from KOReader is modified. Needs WSLg (Windows 11) or an X11/Wayland display.
set -euo pipefail

KO_VERSION="${KO_VERSION:-v2026.07.1}"
KO_DIR="${KO_DIR:-$HOME/koreader-emu}"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/pwnreader"
asset="koreader-linux-x86_64-${KO_VERSION}.tar.xz"

SUDO=""; [ "$(id -u)" -eq 0 ] || SUDO="sudo"
echo "== apt packages"
$SUDO apt-get update -qq
$SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
  ca-certificates curl xz-utils unzip python3 python3-pip luajit git \
  libsdl2-2.0-0 libgl1 libglib2.0-0 fonts-dejavu-core x11-utils xdotool imagemagick \
  >/dev/null

mkdir -p "$CACHE" "$KO_DIR"
echo "== KOReader $KO_VERSION"
if [ ! -f "$CACHE/$asset" ]; then
  url="https://github.com/koreader/koreader/releases/download/${KO_VERSION}/${asset}"
  curl -fsSL --retry 3 -o "$CACHE/$asset.part" "$url"
  mv "$CACHE/$asset.part" "$CACHE/$asset"
fi
# Expected digest from the GitHub API (integrity of the download; not an authenticity proof).
want="$(curl -fsSL "https://api.github.com/repos/koreader/koreader/releases/tags/${KO_VERSION}" \
  | python3 -c "import json,sys; d=json.load(sys.stdin); print(next(a['digest'] for a in d['assets'] if a['name']=='$asset').split(':',1)[1])")"
got="$(sha256sum "$CACHE/$asset" | cut -d' ' -f1)"
[ "$want" = "$got" ] || { echo "checksum mismatch for $asset" >&2; exit 1; }
if [ ! -x "$KO_DIR/lib/koreader/koreader.sh" ]; then
  tar -xJf "$CACHE/$asset" -C "$KO_DIR"
fi
echo "KOReader ready in $KO_DIR/lib/koreader ($KO_VERSION, sha256 verified)"
echo "next: scripts/install-local.sh && scripts/run-emulator.sh"
