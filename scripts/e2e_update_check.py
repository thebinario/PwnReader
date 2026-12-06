"""Dev-only end-to-end check of the updater between two REAL plugin versions.

Installed: the real plugin tree of git tag v0.2.0. Offered: the real, freshly built release trio
(ZIP + .sha256 + release-manifest.json) of the current checkout, served by a fake GitHub. Runs the
real updater code (check -> download -> verify -> install -> confirm -> rollback) on an in-memory
filesystem and compares personal data byte for byte. Not a substitute for a Kindle test.

    python scripts/e2e_update_check.py [OLD_TAG]       (needs lupa; run scripts/build-release.sh first)
"""
import io, json, os, subprocess, sys, tarfile, tempfile
import lupa.luajit21 as lj

root = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
sys.path.insert(0, os.path.join(root, "scripts"))
import release_tools as rt  # noqa: E402

old_tag = sys.argv[1] if len(sys.argv) > 1 else "v0.2.0"
version = rt.config_version(root)
out = tempfile.mkdtemp(prefix="pwnreader-e2e-")
rt.build(root, version, out)
trio = {n: open(os.path.join(out, n), "rb").read().decode("latin-1") for n in os.listdir(out)}

tar = subprocess.check_output(["git", "-C", root, "archive", old_tag, "pwnreader.koplugin"])
old_files = {}
with tarfile.open(fileobj=io.BytesIO(tar)) as t:
    for m in t.getmembers():
        if m.isfile():
            old_files[m.name[len("pwnreader.koplugin/"):]] = t.extractfile(m).read().decode("latin-1")

lua = lj.LuaRuntime(unpack_returned_tuples=True, encoding=None)
lua.globals().PWN_ROOT = root.replace(chr(92), "/").encode()
lua.execute('''
package.path = PWN_ROOT .. "/pwnreader.koplugin/?.lua;" .. PWN_ROOT .. "/tests/?.lua;" .. package.path
package.loaded["json"] = require("helpers.json")
package.loaded["logger"] = { dbg = function() end, info = function() end, warn = function() end, err = function() end }
''')
lua.globals().OLD_FILES = lua.table_from({k.encode(): v.encode("latin-1") for k, v in old_files.items()})
lua.globals().TRIO = lua.table_from({k.encode(): v.encode("latin-1") for k, v in trio.items()})
import zipfile
with zipfile.ZipFile(os.path.join(out, "PwnReader-v%s.zip" % version)) as zf:
    new_files = {n[len("pwnreader.koplugin/"):]: zf.read(n).decode("latin-1")
                 for n in zf.namelist() if n.startswith("pwnreader.koplugin/") and not n.endswith("/")}
lua.globals().NEW_FILES = lua.table_from({k.encode(): v.encode("latin-1") for k, v in new_files.items()})
lua.globals().VERSION = version.encode()
lua.globals().OLD_TAG = old_tag.encode()

report = lua.execute(r'''
local Memfs = require("helpers.memfs")
local Json = require("helpers.json")
local Fs = require("pwnreader/core/fs")
local GitHub = require("pwnreader/providers/github")
local UpdateState = require("pwnreader/services/update_state")
local Backup = require("pwnreader/services/backup_service")
local Installer = require("pwnreader/services/installer_service")
local Update = require("pwnreader/services/update_service")
local Config = require("pwnreader/config")

local REPO = Config.UPDATE.REPO
local DATA, PLUGIN = "/kr/data/pwnreader", "/kr/plugins/pwnreader.koplugin"
local fs = Memfs.new()
for rel, content in pairs(OLD_FILES) do fs.put(PLUGIN .. "/" .. rel, content) end
Fs.mkdirs(fs, DATA)
local personal = {
  ["index.json"] = '{"version":1,"reports":{"1":{"id":"1","title":"x"}}}',
  ["personal.json"] = '{"version":1,"favorites":{"1":{"id":"1"}},"history":{"1":{"id":"1","opens":2,"finished_at":5}}}',
  ["1.epub"] = "EPUB",
}
for k, v in pairs(personal) do fs.put(DATA .. "/" .. k, v) end

local tag = "v" .. VERSION
local base = "https://github.com/" .. REPO .. "/releases/download/" .. tag .. "/"
local zipname = "PwnReader-" .. tag .. ".zip"
local assets, list = {}, {}
for name, body in pairs(TRIO) do
  assets[base .. name] = body
  list[#list + 1] = { name = name, size = #body, browser_download_url = base .. name, state = "uploaded" }
end
local api = { tag_name = tag, name = "PwnReader " .. tag, body = "real notes", prerelease = false, draft = false, assets = list }
local routes = { ["https://api.github.com/repos/" .. REPO .. "/releases/latest"] = Json.encode(api) }
routes["https://api.github.com/repos/" .. REPO .. "/releases?per_page=20"] = Json.encode({ api })
for u, b in pairs(assets) do routes[u] = b end
local http = { get = function(_, url, _, max)
  local r = routes[url]
  if not r then return nil, { kind = "not_found", message = "404", is_pwnreader_error = true } end
  if max and #r > max then return nil, { kind = "too_large", message = "big", is_pwnreader_error = true } end
  return { status = 200, headers = {}, body = r }
end }

local old_version = OLD_FILES["pwnreader/config.lua"]:match('VERSION = "([^"]+)"')
local state = UpdateState.new(fs, DATA, Config.UPDATE.DEFAULT_SETTINGS)
local backups = Backup.new({ fs = fs, root = DATA .. "/backup" })
if VERSION:find("-", 1, true) then assert(state:setSetting("include_prereleases", true)) end
local up = Update.new({ github = GitHub.new(http, { repo = REPO }), fs = fs, state = state,
  settings = function() return state:settings() end, version = old_version, data_schema = Config.DATA_SCHEMA, data_dir = DATA })
local inst = Installer.new({ fs = fs, plugin_dir = PLUGIN, data_dir = DATA, state = state, backups = backups,
  version = old_version, data_schema = Config.DATA_SCHEMA })

local function must(v, e) if not v then error(type(e) == "table" and (e.kind .. ": " .. e.message) or tostring(e)) end return v end
local out = {}
local function log(s) out[#out + 1] = s end
local function samePersonal()
  for k, v in pairs(personal) do if fs.read(DATA .. "/" .. k) ~= v then error("personal file changed: " .. k) end end
end

local c = must(up:check()); log("check: " .. c.status .. " -> v" .. c.release.version .. " (" .. c.release.size .. " bytes)")
if c.status ~= "available" then error("status=" .. tostring(c.status) .. " reason=" .. tostring(c.reason) .. " old=" .. tostring(old_version)) end
local st = must(up:download()); log("download+verify+stage OK: " .. st.version)
must(inst:install(st.code_dir, st)); log("install OK (backup of v" .. old_version .. ")")
local cfg = fs.read(PLUGIN .. "/pwnreader/config.lua")
assert(cfg:match('local VERSION = "([^"]+)"') == VERSION, "new version on disk")
assert(fs.mode(PLUGIN .. ".new") == nil)
for rel in pairs(NEW_FILES) do assert(fs.read(PLUGIN .. "/" .. rel) == NEW_FILES[rel], "installed file differs: " .. rel) end
samePersonal(); log("personal data identical after install")
inst.version = VERSION
local r = must(inst:recover(true)); log("confirmed on first start of v" .. r.confirmed)
assert(fs.mode(PLUGIN .. ".old") == nil and fs.mode(DATA .. "/update") == nil)
local rb = must(inst:rollback()); log("rollback OK -> v" .. rb.to)
assert(fs.read(PLUGIN .. "/pwnreader/config.lua"):match('VERSION = "([^"]+)"') == old_version)
for rel, content in pairs(OLD_FILES) do assert(fs.read(PLUGIN .. "/" .. rel) == content, "restored file differs: " .. rel) end
samePersonal(); log("personal data identical after rollback; every old file restored byte for byte")
return table.concat(out, "\n")
''')
print("E2E %s -> v%s\n%s\nPASS" % (old_tag, version, report.decode() if isinstance(report, bytes) else report))
