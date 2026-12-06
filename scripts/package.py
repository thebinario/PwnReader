"""Build dist/PwnReader-v<version>.zip containing the pwnreader.koplugin/ folder.

Dev-only helper (stdlib only). The version is read from pwnreader.koplugin/pwnreader/config.lua.
    python scripts/package.py
"""
import os, re, sys, zipfile

root = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
plugin = os.path.join(root, "pwnreader.koplugin")
cfg = open(os.path.join(plugin, "pwnreader", "config.lua"), encoding="utf-8").read()
version = re.search(r'VERSION = "([^"]+)"', cfg).group(1)

out_dir = os.path.join(root, "dist")
os.makedirs(out_dir, exist_ok=True)
out = os.path.join(out_dir, f"PwnReader-v{version}.zip")

FIXED_TIME = (2026, 1, 1, 0, 0, 0)  # reproducible archives
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for base, dirs, files in os.walk(plugin):
        dirs.sort()
        for name in sorted(files):
            if name.endswith((".tmp", ".bak", ".swp")):
                continue
            path = os.path.join(base, name)
            arc = os.path.relpath(path, root).replace(os.sep, "/")
            info = zipfile.ZipInfo(arc, FIXED_TIME)
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o644 << 16
            with open(path, "rb") as f:
                z.writestr(info, f.read())
print(out)
