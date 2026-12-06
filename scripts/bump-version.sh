#!/usr/bin/env bash
# Set the plugin version (config.lua = source of truth, _meta.lua = copy) and check consistency.
#   scripts/bump-version.sh 0.2.0
# Does NOT edit CHANGELOG.md, create commits or tags: tagging requires explicit owner approval.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ $# -ne 1 ]; then echo "usage: $0 <version>   e.g. 0.2.0 or 0.2.0-rc.1" >&2; exit 2; fi
PY="${PYTHON:-python3}"; command -v "$PY" >/dev/null 2>&1 || PY=python
"$PY" scripts/release_tools.py bump "$1"
if ! grep -q "^## \[$1\]" CHANGELOG.md; then
  echo "NOTE: CHANGELOG.md has no '## [$1]' entry yet; add it before tagging (see docs/RELEASING.md)." >&2
fi
echo "Next: review 'git diff', run the tests, commit with 'chore: bump version to $1'."
