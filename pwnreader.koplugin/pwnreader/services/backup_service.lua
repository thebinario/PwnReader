-- Backups of the installed plugin code, kept in the data directory (never inside a plugins folder).
-- Layout: <root>/<version>/pwnreader.koplugin/... and <root>/<version>/backup.json
local Errors = require("pwnreader/core/errors")
local Fs = require("pwnreader/core/fs")
local Json = require("pwnreader/core/json")
local Semver = require("pwnreader/core/semver")
local K = Errors.KIND

local Backup = {}
Backup.__index = Backup

local CODE_DIR = "pwnreader.koplugin"
Backup.REQUIRED = { "main.lua", "_meta.lua", "pwnreader/config.lua", "pwnreader/app.lua" }

function Backup.new(o)
    return setmetatable({ fs = o.fs, root = o.root, now = o.now or os.time }, Backup)
end

function Backup:codePath(version) return self.root .. "/" .. version .. "/" .. CODE_DIR end

-- Check that a code directory looks like a complete PwnReader plugin.
function Backup.looksComplete(fs, dir)
    for _, rel in ipairs(Backup.REQUIRED) do
        if fs.mode(dir .. "/" .. rel) ~= "file" then return false, rel end
    end
    return true
end

-- Copy `plugin_dir` into a new backup for `version`, replacing an older backup of the same version.
function Backup:create(version, plugin_dir, data_schema)
    if not Semver.parse(version) then return nil, Errors.new(K.INVALID_INPUT, "invalid version") end
    local ok, missing = Backup.looksComplete(self.fs, plugin_dir)
    if not ok then return nil, Errors.new(K.STORAGE, "installed plugin is incomplete (" .. missing .. "); not backing up") end
    local dir = self.root .. "/" .. version
    local rok, rerr = Fs.removeTree(self.fs, dir)
    if not rok then return nil, rerr end
    local mok, merr = Fs.mkdirs(self.fs, dir)
    if not mok then return nil, merr end
    local cok, cerr = Fs.copyTree(self.fs, plugin_dir, self:codePath(version))
    if not cok then Fs.removeTree(self.fs, dir); return nil, cerr end
    local meta = Json.encode({ version = version, created = self.now(), data_schema = data_schema })
    local wok, werr = self.fs.write(dir .. "/backup.json", meta)
    if not wok then Fs.removeTree(self.fs, dir); return nil, Errors.new(K.STORAGE, "cannot write backup metadata: " .. tostring(werr)) end
    return dir
end

-- Complete backups, newest first.
function Backup:list()
    local out = {}
    for _, name in ipairs(self.fs.list(self.root) or {}) do
        if Semver.parse(name) and self.fs.mode(self.root .. "/" .. name) == "directory" then
            local raw = self.fs.read(self.root .. "/" .. name .. "/backup.json")
            local meta = raw and Json.decode(raw)
            local complete = Backup.looksComplete(self.fs, self:codePath(name))
            if type(meta) == "table" and meta.version == name and complete then
                out[#out + 1] = { version = name, created = tonumber(meta.created) or 0,
                    data_schema = tonumber(meta.data_schema) or 1, path = self:codePath(name) }
            end
        end
    end
    table.sort(out, function(a, b)
        if a.created ~= b.created then return a.created > b.created end
        return Semver.compare(a.version, b.version) > 0
    end)
    return out
end

-- Keep only the `keep` newest complete backups (and delete incomplete leftovers).
function Backup:prune(keep)
    local keepset, n = {}, 0
    for _, b in ipairs(self:list()) do
        n = n + 1
        if n <= keep then keepset[b.version] = true end
    end
    for _, name in ipairs(self.fs.list(self.root) or {}) do
        if not keepset[name] then Fs.removeTree(self.fs, self.root .. "/" .. name) end
    end
end

return Backup
