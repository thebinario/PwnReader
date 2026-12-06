-- Filesystem abstraction for the updater: a device implementation (KOReader's lfs) plus tree
-- helpers that only use the injected `fs` table, so every step is unit-testable in memory.
--
-- fs interface: mode(p) -> "file"|"directory"|"link"|nil (links are NOT followed), size(p),
-- mkdir(p), rmdir(p), remove(p), rename(a, b), list(p) -> {names}|nil, read(p) -> data|nil,
-- write(p, data) -> true|nil,err, free(p) -> bytes|nil
local Errors = require("pwnreader/core/errors")
local K = Errors.KIND

local Fs = {}

function Fs.device()
    local lfs = require("libs/libkoreader-lfs")
    local fs = {}
    -- LuaFileSystem's symlinkattributes (does not follow links) is used when the binding has it;
    -- its presence in KOReader's build could not be confirmed from source, so fall back safely.
    local lattr = type(lfs.symlinkattributes) == "function" and lfs.symlinkattributes or lfs.attributes
    function fs.mode(p) return lattr(p, "mode") end
    function fs.size(p) return lfs.attributes(p, "size") end
    function fs.mkdir(p) return lfs.mkdir(p) end
    function fs.rmdir(p) return lfs.rmdir(p) end
    function fs.remove(p) return os.remove(p) end
    function fs.rename(a, b) return os.rename(a, b) end
    function fs.list(p)
        if lfs.attributes(p, "mode") ~= "directory" then return nil end
        local out = {}
        for name in lfs.dir(p) do
            if name ~= "." and name ~= ".." then out[#out + 1] = name end
        end
        table.sort(out)
        return out
    end
    function fs.read(p)
        local f = io.open(p, "rb")
        if not f then return nil end
        local d = f:read("*a")
        f:close()
        return d
    end
    function fs.write(p, data)
        local f, err = io.open(p, "wb")
        if not f then return nil, err end
        local ok, werr = f:write(data)
        if ok then f:flush() end
        f:close()
        if not ok then return nil, werr end
        return true
    end
    function fs.free(p)
        local ok, util = pcall(require, "util")
        if not ok then return nil end
        local u = util.diskUsage(p)
        return u and u.available
    end
    return fs
end

local function storageErr(msg) return Errors.new(K.STORAGE, msg) end

function Fs.mkdirs(fs, path)
    local acc = path:sub(1, 1) == "/" and "" or nil
    for seg in path:gmatch("[^/]+") do
        acc = (acc == nil) and seg or (acc .. "/" .. seg)
        if not fs.mode(acc) then fs.mkdir(acc) end
    end
    if fs.mode(path) ~= "directory" then return nil, storageErr("cannot create directory") end
    return true
end

-- Remove a file or directory tree. Symbolic links are removed, never followed.
function Fs.removeTree(fs, path)
    local m = fs.mode(path)
    if not m then return true end
    if m ~= "directory" then
        if not fs.remove(path) then return nil, storageErr("cannot remove " .. path) end
        return true
    end
    for _, name in ipairs(fs.list(path) or {}) do
        local ok, err = Fs.removeTree(fs, path .. "/" .. name)
        if not ok then return nil, err end
    end
    if not fs.rmdir(path) then return nil, storageErr("cannot remove directory " .. path) end
    return true
end

-- Relative file paths under `root` (directories excluded), sorted. Fails on links.
function Fs.listFiles(fs, root, prefix, out)
    out = out or {}
    prefix = prefix or ""
    local names = fs.list(root)
    if not names then return nil, storageErr("cannot read directory " .. root) end
    for _, name in ipairs(names) do
        local p = root .. "/" .. name
        local m = fs.mode(p)
        if m == "directory" then
            local ok, err = Fs.listFiles(fs, p, prefix .. name .. "/", out)
            if not ok then return nil, err end
        elseif m == "file" then
            out[#out + 1] = prefix .. name
        else
            return nil, storageErr("unexpected file type at " .. p)
        end
    end
    return out
end

function Fs.totalSize(fs, root)
    local files, err = Fs.listFiles(fs, root)
    if not files then return nil, err end
    local total = 0
    for _, rel in ipairs(files) do total = total + (fs.size(root .. "/" .. rel) or 0) end
    return total
end

-- Copy a directory tree (files only; links are refused). Verifies every copied file's size.
function Fs.copyTree(fs, src, dst)
    local files, err = Fs.listFiles(fs, src)
    if not files then return nil, err end
    local ok, merr = Fs.mkdirs(fs, dst)
    if not ok then return nil, merr end
    for _, rel in ipairs(files) do
        local dir = rel:match("^(.*)/[^/]+$")
        if dir then
            local dok, derr = Fs.mkdirs(fs, dst .. "/" .. dir)
            if not dok then return nil, derr end
        end
        local data = fs.read(src .. "/" .. rel)
        if not data then return nil, storageErr("cannot read " .. rel) end
        local wok, werr = fs.write(dst .. "/" .. rel, data)
        if not wok then return nil, storageErr("cannot write " .. rel .. ": " .. tostring(werr)) end
        if fs.size(dst .. "/" .. rel) ~= #data then return nil, storageErr("short write: " .. rel) end
    end
    return true
end

return Fs
