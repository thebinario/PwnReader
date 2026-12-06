-- Native updater: check GitHub Releases, then download and verify a package into staging.
-- Installing (swapping the code folder) is installer_service's job. Nothing here executes
-- downloaded content; metadata is parsed as JSON / plain text only.
local Errors = require("pwnreader/core/errors")
local Fs = require("pwnreader/core/fs")
local Json = require("pwnreader/core/json")
local Semver = require("pwnreader/core/semver")
local Sha256 = require("pwnreader/core/sha256")
local Archive = require("pwnreader/core/archive")
local K = Errors.KIND

local Update = {}
Update.__index = Update

-- o: github, fs, state, settings(fn -> table), version, data_schema, data_dir, now, limits
function Update.new(o)
    local self = setmetatable({}, Update)
    for k, v in pairs(o) do self[k] = v end
    self.now = o.now or os.time
    self.installed = assert(Semver.parse(o.version), "installed version is not SemVer")
    self.stage_root = o.data_dir .. "/update"
    self.dl_dir = self.stage_root .. "/download"
    self.stage_dir = self.stage_root .. "/staging"
    return self
end

local function fail(kind, msg) return nil, Errors.new(kind, msg) end

-- Compare an installed version with a release: "available", "current", "older".
function Update.classify(installed, release)
    local c = Semver.compare(release, installed)
    if c > 0 then return "available" elseif c == 0 then return "current" else return "older" end
end

local function summary(rel)
    return {
        tag = rel.tag, version = rel.version, prerelease = rel.prerelease, name = rel.name,
        published_at = rel.published_at, notes = rel.notes, installable = rel.installable, reason = rel.reason,
        size = rel.assets.zip and rel.assets.zip.size or nil,
    }
end

-- Ask GitHub for the newest eligible release. Returns { status, release } or nil, err.
-- status: "available" | "current" | "older" | "none" | "not_installable"
function Update:check()
    local cfg = self.settings()
    local rel, err = self.github:latest(cfg.include_prereleases)
    if err then return nil, err end
    self.state:update({ last_checked = self.now() })
    if not rel then
        self.release = nil
        self.state:update({ latest = false })
        return { status = "none" }
    end
    self.release = rel
    local status = Update.classify(self.installed, rel.semver)
    if status == "available" and not rel.installable then status = "not_installable" end
    self.state:update({ latest = summary(rel), status = status })
    return { status = status, release = summary(rel) }
end

-- Whether an automatic check is due (interval since the last one).
function Update:checkDue(interval)
    local last = tonumber(self.state:get().last_checked)
    return last == nil or self.now() - last >= interval or self.now() < last
end

function Update.parseChecksum(text, zip_name)
    if type(text) ~= "string" or #text > 512 then return nil end
    local hash, name = text:match("^(%x+)%s+%*?([%w%._%-]+)%s*$")
    if not hash or #hash ~= 64 or name ~= zip_name then return nil end
    return hash:lower()
end

function Update.validateManifest(m, rel)
    if type(m) ~= "table" then return nil, "manifest is not an object" end
    if m.schema ~= 1 then return nil, "unsupported manifest schema" end
    if m.plugin ~= "pwnreader" then return nil, "manifest is for another plugin" end
    if m.version ~= rel.version then return nil, "manifest version does not match the release" end
    if m.zip ~= rel.assets.zip.name then return nil, "manifest names a different package" end
    if type(m.sha256) ~= "string" or #m.sha256 ~= 64 or not m.sha256:match("^%x+$") then
        return nil, "manifest checksum is malformed"
    end
    if m.size ~= rel.assets.zip.size then return nil, "manifest size does not match the release asset" end
    if type(m.data_schema) ~= "number" or m.data_schema < 1 or m.data_schema ~= math.floor(m.data_schema) then
        return nil, "manifest data_schema is invalid"
    end
    return true
end

local function parseField(content, pattern) return (string.char(10) .. content):match(pattern) end
-- Version fields of a package's config.lua / _meta.lua, read as plain text (never executed).
function Update.packageVersions(config, meta)
    return parseField(config, string.char(10) .. '%s*local%s+VERSION%s*=%s*"([^"]+)"'),
        parseField(meta, string.char(10) .. '%s*version%s*=%s*"([^"]+)"'),
        tonumber(parseField(config, string.char(10) .. '%s*DATA_SCHEMA%s*=%s*(%d+)'))
end


-- Download + verify + stage the release found by check(). Returns { version, code_dir, data_schema }.
function Update:download(progress)
    progress = progress or function() end
    local rel = self.release
    if not rel then return fail(K.INVALID_INPUT, "check for updates first") end
    if not rel.installable then return fail(K.UNSUPPORTED, rel.reason or "release is not installable") end
    if Update.classify(self.installed, rel.semver) ~= "available" then
        return fail(K.INVALID_INPUT, "no newer version to install (downgrades are never offered)")
    end
    local fs = self.fs

    local needed = rel.assets.zip.size * 4 + 512 * 1024
    local free = fs.free(self.data_dir)
    if free and free < needed then
        return fail(K.STORAGE, string.format("not enough free space (need about %d KB)", math.ceil(needed / 1024)))
    end

    local ok, derr = Fs.removeTree(fs, self.stage_root)
    if not ok then return nil, derr end
    ok, derr = Fs.mkdirs(fs, self.dl_dir)
    if not ok then return nil, derr end

    progress("manifest")
    local mtext, merr = self.github:download(rel.assets.manifest)
    if not mtext then return nil, merr end
    local manifest, jerr = Json.decode(mtext)
    if not manifest then return nil, jerr end
    local mok, mmsg = Update.validateManifest(manifest, rel)
    if not mok then return fail(K.INVALID_RESPONSE, "release manifest rejected: " .. mmsg) end
    if manifest.data_schema < self.data_schema then
        return fail(K.UNSUPPORTED, "this release would downgrade the data format; refusing")
    end

    progress("checksum")
    local ctext, cerr = self.github:download(rel.assets.sha256)
    if not ctext then return nil, cerr end
    local expected = Update.parseChecksum(ctext, rel.assets.zip.name)
    if not expected then return fail(K.INVALID_RESPONSE, "checksum file is malformed") end
    if expected ~= manifest.sha256:lower() then
        return fail(K.INVALID_RESPONSE, "checksum file and manifest disagree; refusing")
    end
    if rel.assets.zip.digest and rel.assets.zip.digest ~= expected then
        return fail(K.INVALID_RESPONSE, "GitHub's recorded digest disagrees with the checksum file; refusing")
    end

    progress("package")
    local zip, zerr = self.github:download(rel.assets.zip)
    if not zip then return nil, zerr end
    if #zip ~= manifest.size then
        return fail(K.INVALID_RESPONSE, "download is incomplete or has the wrong size")
    end
    progress("verify")
    if Sha256.hex(zip) ~= expected then
        return fail(K.INVALID_RESPONSE, "SHA-256 mismatch: the download is corrupt or was altered; nothing was installed")
    end
    local wok, werr = fs.write(self.dl_dir .. "/" .. rel.assets.zip.name, zip)
    if not wok then return fail(K.STORAGE, "cannot save the download: " .. tostring(werr)) end

    local entries, aerr = Archive.parse(zip, { max_zip_bytes = self.max_zip_bytes })
    if not entries then return nil, aerr end
    local lok, lerr = Archive.validateLayout(entries, { root = "pwnreader.koplugin", required = {
        "main.lua", "_meta.lua", "pwnreader/config.lua", "pwnreader/app.lua", "LICENSE" } })
    if not lok then return nil, lerr end

    local by_name = {}
    for _, e in ipairs(entries) do by_name[e.name] = e end
    local config = Archive.read(zip, by_name["pwnreader.koplugin/pwnreader/config.lua"])
    local meta = Archive.read(zip, by_name["pwnreader.koplugin/_meta.lua"])
    if not config or not meta then return fail(K.INVALID_RESPONSE, "package metadata unreadable") end
    -- Parsed as text with patterns; the Lua files are never loaded or run.
    local cfg_version, meta_version, cfg_schema = Update.packageVersions(config, meta)
    if cfg_version ~= rel.version or meta_version ~= rel.version then
        return fail(K.INVALID_RESPONSE, "the package's own version does not match the release; refusing")
    end
    if cfg_schema ~= manifest.data_schema then
        return fail(K.INVALID_RESPONSE, "the package's data format does not match the manifest; refusing")
    end

    progress("extract")
    local code_dir = self.stage_dir .. "/pwnreader.koplugin"
    ok, derr = Fs.mkdirs(fs, code_dir)
    if not ok then return nil, derr end
    for _, e in ipairs(entries) do
        if not e.is_dir then
            local content, rerr = Archive.read(zip, e)
            if not content then Fs.removeTree(fs, self.stage_root); return nil, rerr end
            local rel_path = e.name:sub(#"pwnreader.koplugin/" + 1)
            local dir = rel_path:match("^(.*)/[^/]+$")
            if dir then
                ok, derr = Fs.mkdirs(fs, code_dir .. "/" .. dir)
                if not ok then Fs.removeTree(fs, self.stage_root); return nil, derr end
            end
            local fok, ferr = fs.write(code_dir .. "/" .. rel_path, content)
            if not fok or fs.size(code_dir .. "/" .. rel_path) ~= #content then
                Fs.removeTree(fs, self.stage_root)
                return fail(K.STORAGE, "cannot stage " .. rel_path .. ": " .. tostring(ferr))
            end
        end
    end
    self.state:update({ staged = { version = rel.version, sha256 = expected } })
    self.staged = { version = rel.version, code_dir = code_dir, data_schema = manifest.data_schema }
    return self.staged
end

function Update:cleanup()
    Fs.removeTree(self.fs, self.stage_root)
    self.state:update({ staged = false })
    self.staged = nil
end

return Update
