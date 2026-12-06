local Memfs = require("helpers.memfs")
local Pkg = require("helpers.releasepkg")
local Json = require("helpers.json")
local Fs = require("pwnreader/core/fs")
local GitHub = require("pwnreader/providers/github")
local UpdateState = require("pwnreader/services/update_state")
local Backup = require("pwnreader/services/backup_service")
local Installer = require("pwnreader/services/installer_service")
local Update = require("pwnreader/services/update_service")

-- assert() that shows PwnReader error messages
local function assert(v, err)
    if v then return v end
    error(type(err) == "table" and (tostring(err.kind) .. ": " .. tostring(err.message)) or tostring(err), 2)
end

local DATA, PLUGINS = "/kr/data/pwnreader", "/kr/plugins"
local PLUGIN = PLUGINS .. "/pwnreader.koplugin"
local DEFAULTS = { check_on_startup = false, include_prereleases = false, keep_backup = true }

-- Builds a device: installed plugin `installed`, personal data on disk, a fake GitHub serving `releases`.
local function world(installed, releases, opts)
    opts = opts or {}
    local fs = Memfs.new()
    for rel, content in pairs(Pkg.pluginFiles(installed, { data_schema = opts.schema })) do
        fs.put(PLUGIN .. "/" .. rel, content)
    end
    Fs.mkdirs(fs, DATA)
    -- Personal data that must survive every operation.
    fs.put(DATA .. "/library.json", '{"reports":{"1":{"favorite":true,"read_at":1700000000}}}')
    fs.put(DATA .. "/reports/1.epub", "EPUB-BYTES")
    fs.put(DATA .. "/history.json", '{"opened":[1]}')
    local routes = {}
    for _, r in ipairs(releases or {}) do
        for url, body in pairs(r.assets) do routes[url] = body end
    end
    if releases and releases[1] then routes[Pkg.apiUrl("/latest")] = Json.encode(releases[1].api) end
    if opts.list then routes[Pkg.apiUrl("?per_page=20")] = Json.encode(opts.list) end
    local http = Pkg.http(routes)
    local state = UpdateState.new(fs, DATA, DEFAULTS)
    local clock = 1800000000
    local w = { fs = fs, routes = routes, http = http, state = state }
    w.now = function() return clock end
    w.tick = function(s) clock = clock + s end
    w.update = Update.new({
        github = GitHub.new(http, { repo = Pkg.REPO }), fs = fs, state = state, settings = function() return state:settings() end,
        version = installed, data_schema = opts.schema or 1, data_dir = DATA, now = w.now,
    })
    w.backups = Backup.new({ fs = fs, root = DATA .. "/backup", now = w.now })
    w.installer = Installer.new({
        fs = fs, plugin_dir = PLUGIN, data_dir = DATA, state = state, backups = w.backups,
        version = installed, data_schema = opts.schema or 1, now = w.now,
    })
    w.personal = function() return fs.snapshot(DATA) end
    w.personalOnly = function()
        local s = {}
        for k, v in pairs(fs.snapshot(DATA)) do
            if k == "library.json" or k == "history.json" or k:match("^reports/") then s[k] = v end
        end
        return s
    end
    return w
end

local function eqTables(a, b, msg)
    for k, v in pairs(a) do eq(b[k], v, (msg or "") .. " " .. k) end
    for k in pairs(b) do truthy(a[k] ~= nil, (msg or "") .. " extra " .. k) end
end

describe("Update check", function()
    it("reports available / current / older and caches the result", function()
        local w = world("0.3.0", { Pkg.release("0.4.0") })
        local r = assert(w.update:check())
        eq(r.status, "available"); eq(r.release.version, "0.4.0"); eq(r.release.size, #Pkg.release("0.4.0").zip)
        eq(w.state:get().last_checked, 1800000000); eq(w.state:get().latest.version, "0.4.0")
        eq(assert(world("0.4.0", { Pkg.release("0.4.0") }).update:check()).status, "current")
        eq(assert(world("0.5.0", { Pkg.release("0.4.0") }).update:check()).status, "older")
        eq(assert(world("0.9.0", { Pkg.release("0.10.0") }).update:check()).status, "available")
        eq(assert(world("0.4.0-beta.1", { Pkg.release("0.4.0") }).update:check()).status, "available")
    end)
    it("reports not_installable and none", function()
        eq(assert(world("0.3.0", { Pkg.release("0.4.0", { no_manifest = true }) }).update:check()).status, "not_installable")
        eq(assert(world("0.3.0", {}).update:check()).status, "none")
    end)
    it("honours the pre-release setting", function()
        local rc = Pkg.release("0.3.1-rc.1", { prerelease = true })
        local w = world("0.3.0", { Pkg.release("0.3.0") }, { list = { rc.api, Pkg.release("0.3.0").api } })
        for url, body in pairs(rc.assets) do w.routes[url] = body end
        eq(assert(w.update:check()).status, "current")
        w.state:setSetting("include_prereleases", true)
        local r = assert(w.update:check())
        eq(r.status, "available"); truthy(r.release.prerelease)
    end)
    it("propagates network failures without touching state", function()
        local w = world("0.3.0", {})
        w.routes[Pkg.apiUrl("/latest")] = { err = { kind = "network", message = "down", is_pwnreader_error = true } }
        local r, err = w.update:check()
        eq(r, nil); eq(err.kind, "network"); eq(w.state:get().last_checked, nil)
    end)
    it("limits automatic checks to the configured interval", function()
        local w = world("0.3.0", { Pkg.release("0.4.0") })
        truthy(w.update:checkDue(86400))
        assert(w.update:check())
        falsy(w.update:checkDue(86400)); w.tick(86399); falsy(w.update:checkDue(86400))
        w.tick(2); truthy(w.update:checkDue(86400))
    end)
    it("keeps settings defaults and ignores corrupt or foreign values", function()
        local w = world("0.3.0", {})
        eq(w.state:settings().check_on_startup, false); eq(w.state:settings().include_prereleases, false)
        eq(w.state:settings().keep_backup, true)
        assert(w.state:setSetting("check_on_startup", true))
        eq(w.state:settings().check_on_startup, true)
        eq(w.state:setSetting("evil", true), nil)
        eq(w.state:setSetting("keep_backup", "yes"), nil)
        w.fs.put(DATA .. "/update_settings.json", "{{{ corrupt")
        eq(w.state:settings().check_on_startup, false)
    end)
end)

describe("Update download and verification", function()
    local function ready(opts, installed)
        local rel = Pkg.release("0.4.0", opts)
        local w = world(installed or "0.3.0", { rel })
        local c = assert(w.update:check())
        return w, rel, c
    end

    it("downloads, verifies and stages the official package", function()
        local w, rel = ready()
        local steps = {}
        local st = assert(w.update:download(function(s) steps[#steps + 1] = s end))
        eq(st.version, "0.4.0")
        eq(table.concat(steps, ","), "manifest,checksum,package,verify,extract")
        eq(w.fs.read(st.code_dir .. "/main.lua"), "-- main 0.4.0\nreturn {}\n")
        truthy(w.fs.read(DATA .. "/update/download/PwnReader-v0.4.0.zip") == rel.zip)
        eq(w.fs.mode(PLUGIN .. ".new"), nil)   -- nothing outside staging touched
        eq(w.fs.read(PLUGIN .. "/main.lua"), "-- main 0.3.0\nreturn {}\n")
    end)

    local function rejects(opts, pattern, kind)
        local w = ready(opts)
        local st, err = w.update:download()
        eq(st, nil)
        truthy(err, "expected an error")
        if kind then eq(err.kind, kind) end
        if pattern then contains(err.message, pattern) end
        eq(w.fs.read(PLUGIN .. "/main.lua"), "-- main 0.3.0\nreturn {}\n")
        return w
    end

    it("rejects a wrong checksum", function()
        rejects({ sha = string.rep("0", 64) }, "SHA-256 mismatch")   -- manifest and checksum agree, bytes do not
        local rel = Pkg.release("0.4.0")
        local w = world("0.3.0", { rel })
        w.routes[rel.api.assets[1].browser_download_url] = rel.zip:sub(1, -2) .. "X" -- same length, altered
        assert(w.update:check())
        local _, err = w.update:download()
        contains(err.message, "SHA-256 mismatch")
    end)
    it("rejects a manifest/checksum disagreement and a malformed checksum file", function()
        rejects({ checksum = string.rep("a", 64) .. "  PwnReader-v0.4.0.zip\n" }, "disagree")
        rejects({ checksum = "garbage" }, "malformed")
        rejects({ checksum = string.rep("a", 64) .. "  other.zip\n" }, "malformed")
    end)
    it("rejects GitHub's recorded digest disagreeing", function()
        rejects({ digest = "sha256:" .. string.rep("b", 64) }, "digest")
    end)
    it("rejects bad manifests", function()
        local base = Pkg.release("0.4.0").manifest
        local function mod(k, v) local m = {}; for a, b in pairs(base) do m[a] = b end; m[k] = v; return m end
        rejects({ manifest = mod("version", "0.4.1") }, "manifest")
        rejects({ manifest = mod("plugin", "other") }, "manifest")
        rejects({ manifest = mod("size", 5) }, "manifest")
        rejects({ manifest = mod("sha256", "xyz") }, "manifest")
        rejects({ manifest = mod("schema", 2) }, "manifest")
        rejects({ manifest = mod("data_schema", 0) }, "manifest")
        rejects({ manifest_json = "not json" }, nil, "invalid_response")
    end)
    it("rejects corrupt or malicious archives (valid checksum, bad content)", function()
        rejects({ zip = "PK-this is not a zip" }, nil, "invalid_response")
        rejects({ files = Pkg.pluginFiles("0.4.0", { extra = { ["run.sh"] = "evil" } }) }, "unexpected file")
        rejects({ files = Pkg.pluginFiles("0.4.0", { remove = { "main.lua" } }) }, "missing required")
        local slip = Pkg.zip(Pkg.pluginFiles("0.4.0", { extra = { ["xx/xx/evil.lua"] = "x" } })):gsub("xx/xx/evil", "../../evil")
        rejects({ zip = slip }, "unsafe")
        rejects({ files = Pkg.pluginFiles("0.4.0", { extra = { ["tests/a.lua"] = "x" } }) }, "development")
        rejects({ root = "other.koplugin" }, "outside")
    end)
    it("rejects metadata that does not match the release", function()
        rejects({ files = Pkg.pluginFiles("0.5.0") }, "own version")
        rejects({ files = Pkg.pluginFiles("0.4.0", { data_schema = 2 }) }, "data format")
    end)
    it("rejects a data-format downgrade", function()
        local rel = Pkg.release("0.4.0", { data_schema = 1 })
        local w = world("0.3.0", { rel }, { schema = 2 })
        assert(w.update:check())
        local _, err = w.update:download()
        contains(err.message, "downgrade")
    end)
    it("refuses installable=false and downgrades and unchecked state", function()
        local w = world("0.3.0", { Pkg.release("0.4.0", { no_checksum = true }) })
        assert(w.update:check())
        eq(select(2, w.update:download()).kind, "unsupported")
        eq(select(2, world("0.3.0", {}).update:download()).kind, "invalid_input")
        local w2 = world("0.5.0", { Pkg.release("0.4.0") })
        assert(w2.update:check())
        eq(select(2, w2.update:download()).kind, "invalid_input")
    end)
    it("handles interrupted and oversized downloads", function()
        local rel = Pkg.release("0.4.0")
        local w = world("0.3.0", { rel })
        assert(w.update:check())
        w.routes[rel.api.assets[1].browser_download_url] = rel.zip:sub(1, 100) -- truncated
        local _, err = w.update:download()
        contains(err.message, "incomplete")
        w.routes[rel.api.assets[1].browser_download_url] = { err = { kind = "timeout", message = "t", is_pwnreader_error = true } }
        eq(select(2, w.update:download()).kind, "timeout")
    end)
    it("checks free space before downloading", function()
        local rel = Pkg.release("0.4.0")
        local w = world("0.3.0", { rel })
        assert(w.update:check())
        w.fs.free_bytes = 1000
        local _, err = w.update:download()
        eq(err.kind, "storage"); contains(err.message, "free space")
        eq(w.fs.mode(DATA .. "/update/download/PwnReader-v0.4.0.zip"), nil)
    end)
    it("cleans staging when writing fails", function()
        local w = ready()
        w.fs.fail.write = function(p) return p:find("/staging/", 1, true) and p:find("config", 1, true) end
        local _, err = w.update:download()
        eq(err.kind, "storage")
        eq(w.fs.mode(DATA .. "/update/staging"), nil)
    end)
end)

describe("Install, rollback and data preservation", function()
    local function staged(installed, version)
        local rel = Pkg.release(version or "0.4.0")
        local w = world(installed or "0.3.0", { rel })
        assert(w.update:check())
        local st = assert(w.update:download())
        return w, st
    end

    it("installs with backup and keeps every personal file untouched", function()
        local w, st = staged()
        local before = w.personalOnly()
        local r = assert(w.installer:install(st.code_dir, st))
        eq(r.from, "0.3.0"); eq(r.to, "0.4.0")
        eq(w.fs.read(PLUGIN .. "/main.lua"), "-- main 0.4.0\nreturn {}\n")
        eq(w.fs.read(PLUGIN .. "/pwnreader/config.lua"):match('VERSION = "([^"]+)"'), "0.4.0")
        eqTables(w.personalOnly(), before, "personal data")
        eq(w.backups:list()[1].version, "0.3.0")
        eq(w.fs.read(w.backups:codePath("0.3.0") .. "/main.lua"), "-- main 0.3.0\nreturn {}\n")
        eq(w.state:get().phase, "restart_pending")
        eq(w.fs.mode(PLUGIN .. ".new"), nil)
    end)

    it("does not mix files of the old and new versions", function()
        local rel = Pkg.release("0.4.0", { files = Pkg.pluginFiles("0.4.0", { remove = { "pwnreader/core/http.lua" } }) })
        local w = world("0.3.0", { rel })
        assert(w.update:check())
        local st = assert(w.update:download())
        assert(w.installer:install(st.code_dir, st))
        eq(w.fs.mode(PLUGIN .. "/pwnreader/core/http.lua"), nil)   -- removed in 0.4.0, must be gone
    end)

    it("restores the previous version when the swap fails", function()
        local w, st = staged()
        local before = w.fs.snapshot(PLUGIN)
        local first = true
        w.fs.fail.rename = function(a, b)       -- only the first attempt to move the new folder in fails
            if b == PLUGIN and first then first = false; return true end
        end
        local r, err = w.installer:install(st.code_dir, st)
        eq(r, nil); contains(err.message, "previous version was restored")
        eqTables(w.fs.snapshot(PLUGIN), before, "plugin")
        eq(w.fs.mode(PLUGIN .. ".new"), nil)
        eq(w.state:get().phase, "failed")
    end)

    it("reports a critical state (with recovery pointer) only if the restore itself fails", function()
        local w, st = staged()
        w.fs.fail.rename = function(a, b) return b == PLUGIN end
        local _, err = w.installer:install(st.code_dir, st)
        contains(err.message, "CRITICAL"); contains(err.message, "OTA_UPDATES")
    end)

    it("leaves everything unchanged when the first rename fails or copying fails", function()
        local w, st = staged()
        local before = w.fs.snapshot(PLUGIN)
        w.fs.fail.rename = function(a) return a == PLUGIN end
        eq((w.installer:install(st.code_dir, st)), nil)
        eqTables(w.fs.snapshot(PLUGIN), before, "plugin")
        w.fs.fail.rename = nil
        w.fs.fail.write = function(p) return p:find(".new/", 1, true) ~= nil end
        local r, err = w.installer:install(st.code_dir, st)
        eq(r, nil); eq(err.kind, "storage")
        eqTables(w.fs.snapshot(PLUGIN), before, "plugin")
        eq(w.fs.mode(PLUGIN .. ".new"), nil)
    end)

    it("refuses on insufficient space, incomplete staging, odd install dir and schema downgrade", function()
        local w, st = staged()
        w.fs.free_bytes = 100
        eq(select(2, w.installer:install(st.code_dir, st)).kind, "storage")
        w.fs.free_bytes = nil
        w.fs.remove(st.code_dir .. "/main.lua")
        eq(select(2, w.installer:install(st.code_dir, st)).kind, "invalid_response")
        local w2, st2 = staged()
        w2.installer.plugin_dir = "/kr/plugins/renamed.koplugin"
        eq(select(2, w2.installer:install(st2.code_dir, st2)).kind, "unsupported")
        local w3, st3 = staged()
        w3.installer.data_schema = 2
        eq(select(2, w3.installer:install(st3.code_dir, st3)).kind, "unsupported")
    end)

    it("refuses to back up an incomplete installation", function()
        local w, st = staged()
        w.fs.remove(PLUGIN .. "/pwnreader/app.lua")
        local r, err = w.installer:install(st.code_dir, st)
        eq(r, nil); contains(err.message, "incomplete")
    end)

    it("rolls back to the previous version, backs up the displaced one, keeps data", function()
        local w, st = staged()
        assert(w.installer:install(st.code_dir, st))
        w.tick(60)
        -- simulate the restart: now version 0.4.0 is running
        w.installer.version = "0.4.0"
        local before = w.personalOnly()
        local r = assert(w.installer:rollback())
        eq(r.to, "0.3.0")
        eq(w.fs.read(PLUGIN .. "/main.lua"), "-- main 0.3.0\nreturn {}\n")
        eqTables(w.personalOnly(), before, "personal data")
        local list = w.backups:list()
        eq(list[1].version, "0.4.0")      -- can go forward again
        eq(#list <= 2, true)
        eq(w.state:get().action, "rollback")
    end)

    it("reports nothing to roll back and refuses incompatible or damaged backups", function()
        local w = world("0.3.0", {})
        eq(select(2, w.installer:rollback()).kind, "not_found")
        local w2, st = staged()
        assert(w2.installer:install(st.code_dir, st))
        w2.installer.version = "0.4.0"
        -- backup records a newer data schema than the installation understands
        w2.fs.put(w2.backups.root .. "/0.3.0/backup.json", Json.encode({ version = "0.3.0", created = 1, data_schema = 5 }))
        eq(select(2, w2.installer:rollback()).kind, "unsupported")
        -- damaged backup (missing file) is not offered at all
        local w3, st3 = staged()
        assert(w3.installer:install(st3.code_dir, st3))
        w3.installer.version = "0.4.0"
        w3.fs.remove(w3.backups:codePath("0.3.0") .. "/main.lua")
        eq(select(2, w3.installer:rollback()).kind, "not_found")
    end)

    it("confirms an install only after the new version runs, then cleans up", function()
        local w, st = staged()
        assert(w.installer:install(st.code_dir, st))
        -- same code still running (no restart yet): nothing is confirmed, backup kept
        eq(w.installer:recover(true), nil)
        eq(w.state:get().phase, "restart_pending")
        w.fs.put(PLUGIN .. ".old/leftover.lua", "x")
        w.installer.version = "0.4.0"       -- after restart
        local r = assert(w.installer:recover(true))
        eq(r.confirmed, "0.4.0")
        eq(w.state:get().phase, "confirmed")
        eq(w.fs.mode(PLUGIN .. ".old"), nil); eq(w.fs.mode(DATA .. "/update"), nil)
        eq(#w.backups:list(), 1)             -- previous version stays available
    end)

    it("drops backups after confirmation when the user disabled keeping them", function()
        local w, st = staged()
        assert(w.installer:install(st.code_dir, st))
        w.installer.version = "0.4.0"
        assert(w.installer:recover(false))
        eq(#w.backups:list(), 0)
    end)

    it("cleans up an interrupted install on startup", function()
        local w = world("0.3.0", {})
        w.fs.put(PLUGIN .. ".new/main.lua", "partial")
        w.state:update({ phase = "swapping", from = "0.3.0", to = "0.4.0" })
        local r = w.installer:recover(true)
        truthy(r.interrupted)
        eq(w.fs.mode(PLUGIN .. ".new"), nil)
        eq(w.fs.read(PLUGIN .. "/main.lua"), "-- main 0.3.0\nreturn {}\n")
    end)

    it("keeps personal data outside the plugin folder and outside staging", function()
        local w, st = staged()
        for path in pairs(w.fs.nodes) do
            if path:find("library.json", 1, true) or path:find("history.json", 1, true) or path:find(".epub", 1, true) then
                eq(path:sub(1, #DATA + 1), DATA .. "/")
                falsy(path:find("/update/", 1, true))
                falsy(path:find("/backup/", 1, true))
            end
        end
        local _ = st
    end)

    it("upgrades through two real consecutive versions and back", function()
        local w = world("0.3.0", { Pkg.release("0.3.1") })
        assert(w.update:check()); local st = assert(w.update:download())
        assert(w.installer:install(st.code_dir, st))
        w.installer.version = "0.3.1"; w.update.version = "0.3.1"
        assert(w.installer:recover(true))
        eq(w.fs.read(PLUGIN .. "/main.lua"), "-- main 0.3.1\nreturn {}\n")
        assert(w.installer:rollback())
        eq(w.fs.read(PLUGIN .. "/main.lua"), "-- main 0.3.0\nreturn {}\n")
        eqTables(w.personalOnly(), { ["library.json"] = '{"reports":{"1":{"favorite":true,"read_at":1700000000}}}',
            ["history.json"] = '{"opened":[1]}', ["reports/1.epub"] = "EPUB-BYTES" }, "data")
    end)
end)
