"""Compatibility shim: build dist/PwnReader-v<version>.zip for the current checkout.
Prefer scripts/build-release.sh; this keeps `python scripts/package.py` working.
"""
import os, subprocess, sys
here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
import release_tools as rt  # noqa: E402

root = rt.ROOT
version = rt.config_version(root)
env = dict(os.environ)
if "SOURCE_DATE_EPOCH" not in env:
    try:
        env["SOURCE_DATE_EPOCH"] = subprocess.check_output(
            ["git", "-C", root, "log", "-1", "--format=%ct"], text=True).strip()
    except Exception:
        pass
os.environ.update({k: v for k, v in env.items() if k == "SOURCE_DATE_EPOCH"})
try:
    zip_path, sha_path, digest = rt.build(root, version, os.path.join(root, "dist"))
except rt.ToolError as e:
    print(f"ERROR: {e}", file=sys.stderr); sys.exit(1)
print(zip_path)
print(f"sha256={digest}")
