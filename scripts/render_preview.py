"""Dev-only: render the four screens of the Minimalist Security Library as SVG, using the plugin's own
layout code with the mockups' illustrative data (tests/fixtures/mockup_models.lua). The output is the
implementation's display list, NOT a screenshot from KOReader or a Kindle.

    python scripts/render_preview.py [OUT_DIR]      (needs lupa; default OUT_DIR = dist/preview)
"""
import os, sys
import lupa.luajit21 as lj

root = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(root, "dist", "preview")
os.makedirs(out, exist_ok=True)
lua = lj.LuaRuntime(unpack_returned_tuples=True)
lua.globals().PWN_ROOT = root.replace(chr(92), "/")
lua.globals().OUT = out.replace(chr(92), "/")
lua.execute('''
package.path = PWN_ROOT .. "/pwnreader.koplugin/?.lua;" .. PWN_ROOT .. "/tests/?.lua;" .. package.path
local Fx = require("fixtures.mockup_models")
local Export = require("helpers.svgexport")
local screens = {
  discover = require("pwnreader/ui/screens/discover").build(Fx.discover()),
  library = require("pwnreader/ui/screens/mylibrary").build(Fx.library()),
  updates = require("pwnreader/ui/screens/updates").build(Fx.updates()),
  settings = require("pwnreader/ui/screens/settings").build(Fx.settings()),
}
for name, model in pairs(screens) do
  local f = assert(io.open(OUT .. "/" .. name .. ".svg", "wb"))
  f:write(Export.render(model)); f:close()
end
''')
print("wrote", ", ".join(sorted(os.listdir(out))), "->", out)
