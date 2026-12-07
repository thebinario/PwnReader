#!/usr/bin/env bash
# Run every automated test. Native LuaJIT on Linux/WSL; on Windows use scripts/run_tests_lupa.py instead.
set -euo pipefail
cd "$(dirname "$0")/.."
rc=0
if command -v luajit >/dev/null; then
  echo "== Lua suite (luajit)"; luajit tests/run.lua || rc=1
else
  echo "luajit not found: run scripts/setup-dev.sh or use scripts/run_tests_lupa.py" >&2; rc=1
fi
echo "== Release tooling (python)"; python3 -W ignore -m unittest discover -s tests/tools || rc=1
echo "== Security check"; python3 scripts/release_tools.py security-check || rc=1
exit $rc
