#!/usr/bin/env bash
# Build the installable release ZIP + SHA-256 for a version.
#   scripts/build-release.sh 0.2.0 [--source DIR] [--out DIR] [--legacy]
# Output: <out>/PwnReader-v<version>.zip and <out>/PwnReader-v<version>.zip.sha256 (default out: dist/)
# Deterministic: file order, timestamps (SOURCE_DATE_EPOCH, defaulting to the commit time) and line
# endings are normalised, so the same commit yields the same bytes (on the same zlib).
set -euo pipefail
cd "$(dirname "$0")/.."

if [ $# -lt 1 ] || [[ "$1" == -* ]]; then
  echo "usage: $0 <version> [--source DIR] [--out DIR] [--legacy]" >&2
  exit 2
fi
version="$1"; shift

source_dir="."
args=()
while [ $# -gt 0 ]; do
  case "$1" in
    --source) source_dir="$2"; args+=("--source" "$2"); shift 2 ;;
    --out|--legacy) args+=("$1"); [ "$1" = "--out" ] && { args+=("$2"); shift; }; shift ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

if [ -z "${SOURCE_DATE_EPOCH:-}" ] && git -C "$source_dir" rev-parse --git-dir >/dev/null 2>&1; then
  SOURCE_DATE_EPOCH="$(git -C "$source_dir" log -1 --format=%ct 2>/dev/null || true)"
  export SOURCE_DATE_EPOCH
fi

PY="${PYTHON:-python3}"
command -v "$PY" >/dev/null 2>&1 || PY=python
exec "$PY" scripts/release_tools.py build "$version" ${args[@]+"${args[@]}"}
