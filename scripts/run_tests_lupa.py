"""Run the Lua test-suite inside an embedded LuaJIT (lupa) when no luajit binary is installed.

Dev-only convenience (Windows-friendly). PwnReader itself has no Python dependency.
    pip install lupa && python scripts/run_tests_lupa.py [filter]
"""
import os, shutil, sys, tempfile
import lupa.luajit21 as lj

root = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
tmp = tempfile.mkdtemp(prefix="pwnreader-tests-")
lua = lj.LuaRuntime(unpack_returned_tuples=True)
g = lua.globals()
g.PWN_ROOT = root.replace("\\", "/")
g.PWN_TMP = tmp.replace("\\", "/")
result = {}

def mode(p):
    if os.path.isdir(p): return "directory"
    if os.path.isfile(p): return "file"
    return None

def mkdir(p):
    try: os.mkdir(p); return True
    except OSError: return None

g.PWN_HOST = lua.table_from({
    "mode": mode,
    "size": lambda p: os.path.getsize(p) if os.path.isfile(p) else None,
    "mkdir": mkdir,
})
g.PWN_RESULT = lambda p, f: result.update(pass_=p, fail=f)
if len(sys.argv) > 1: g.PWN_FILTER = sys.argv[1]
try:
    lua.execute('arg = {[0] = PWN_ROOT .. "/tests/run.lua"}; dofile(PWN_ROOT .. "/tests/run.lua")')
finally:
    shutil.rmtree(tmp, ignore_errors=True)
sys.exit(1 if result.get("fail", 1) else 0)
