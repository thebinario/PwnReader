-- Filesystem helpers: safe names, path-traversal protection and atomic writes.
-- All filesystem access goes through an injectable `fs` so tests can run off-device.
local Errors = require("pwnreader/core/errors")
local K = Errors.KIND

local Storage = {}
Storage.__index = Storage

-- Default fs backed by KOReader's lfs binding.
local function defaultFs()
    local lfs = require("libs/libkoreader-lfs")
    return {
        mode = function(p) return lfs.attributes(p, "mode") end,
        size = function(p) return lfs.attributes(p, "size") end,
        mkdir = function(p) return lfs.mkdir(p) end,
        remove = function(p) return os.remove(p) end,
        rename = function(a, b) return os.rename(a, b) end,
    }
end

function Storage.new(base_dir, fs)
    assert(type(base_dir) == "string" and base_dir ~= "", "base_dir required")
    local self = setmetatable({}, Storage)
    self.base_dir = base_dir:gsub("/+$", "")
    self.fs = fs or defaultFs()
    return self
end

-- Reduce arbitrary text to a safe filename component.
function Storage.sanitizeFilename(name, limit)
    limit = limit or 80
    name = tostring(name or ""):gsub("[^%w%._%-]", "_"):gsub("%.%.+", "_"):gsub("^[%._]+", "")
    name = name:sub(1, limit)
    if name == "" then name = "unnamed" end
    return name
end

-- Report ids: numeric on HackerOne, or "<source>-<token>" (lowercase letters, digits, hyphens) for the other
-- sources, e.g. "ghsa-9239-v992-p74f", "pz-0123456789abcdef". They become file names, so nothing else
-- (dots, slashes, uppercase, spaces) is ever accepted.
function Storage.validReportId(id)
    id = tostring(id or "")
    if id:match("^%d+$") then return #id <= 12 end
    return #id <= 64 and id:match("^[a-z][a-z0-9]*%-[a-z0-9][a-z0-9%-]*$") ~= nil and not id:find("%-%-")
        and id:sub(-1) ~= "-"
end

-- Join a base directory and a single relative component, refusing traversal.
function Storage.safeJoin(base, component)
    if type(component) ~= "string" or component == "" then
        return nil, Errors.new(K.INVALID_INPUT, "empty path component")
    end
    if component:find("[/\\%z]") or component:find("%.%.") or component:sub(1, 1) == "." then
        return nil, Errors.new(K.INVALID_INPUT, "unsafe path component")
    end
    return (base:gsub("/+$", "")) .. "/" .. component
end

function Storage:ensureDir()
    for pos in (self.base_dir .. "/"):gmatch("()/") do
        if pos > 1 then
            local prefix = self.base_dir:sub(1, pos - 1)
            if not self.fs.mode(prefix) then self.fs.mkdir(prefix) end
        end
    end
    if self.fs.mode(self.base_dir) ~= "directory" then
        return nil, Errors.new(K.STORAGE, "cannot create data directory")
    end
    return true
end

function Storage:path(component)
    return Storage.safeJoin(self.base_dir, component)
end

-- Write `data` to `component` atomically: temp file in the same directory, then rename.
function Storage:writeAtomic(component, data)
    local path, perr = self:path(component)
    if not path then return nil, perr end
    local ok, derr = self:ensureDir()
    if not ok then return nil, derr end
    local tmp = path .. ".tmp"
    local f, oerr = io.open(tmp, "wb")
    if not f then return nil, Errors.new(K.STORAGE, "cannot write file: " .. tostring(oerr)) end
    local wok, werr = f:write(data)
    if wok then f:flush() end
    f:close()
    if not wok then
        self.fs.remove(tmp)
        return nil, Errors.new(K.STORAGE, "write failed: " .. tostring(werr))
    end
    if not self.fs.rename(tmp, path) then
        -- Some platforms refuse to rename over an existing file.
        self.fs.remove(path)
        if not self.fs.rename(tmp, path) then
            self.fs.remove(tmp)
            return nil, Errors.new(K.STORAGE, "cannot move file into place")
        end
    end
    return path
end

function Storage:read(component, max_bytes)
    local path, perr = self:path(component)
    if not path then return nil, perr end
    local f = io.open(path, "rb")
    if not f then return nil, Errors.new(K.NOT_FOUND, "file not found") end
    local data = f:read(max_bytes and (max_bytes + 1) or "*a")
    f:close()
    if max_bytes and data and #data > max_bytes then
        return nil, Errors.new(K.TOO_LARGE, "file too large")
    end
    return data or ""
end

function Storage:exists(component)
    local path = self:path(component)
    return path ~= nil and self.fs.mode(path) == "file"
end

function Storage:remove(component)
    local path, perr = self:path(component)
    if not path then return nil, perr end
    if self.fs.mode(path) == "file" then os.remove(path) end
    return true
end

function Storage:size(component)
    local path = self:path(component)
    return path and self.fs.size(path) or nil
end

return Storage
