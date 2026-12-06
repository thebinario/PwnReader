-- Test environment: module path, KOReader stubs, filesystem helpers.
local M = {}

local sep = package.config:sub(1, 1)
M.is_windows = sep == "\\"

function M.setup(root)
    M.root = root
    package.path = root .. "/pwnreader.koplugin/?.lua;" .. root .. "/tests/?.lua;" .. package.path
    package.loaded["json"] = require("helpers.json")
    package.loaded["logger"] = { dbg = function() end, info = function() end, warn = function() end, err = function() end }
end

function M.readFile(path)
    local f = assert(io.open(path, "rb"))
    local d = f:read("*a")
    f:close()
    return d
end

function M.fixture(name)
    return M.readFile(M.root .. "/tests/fixtures/" .. name)
end

local function q(p) return '"' .. p .. '"' end

-- Filesystem used by Storage in tests (real disk, under a throwaway dir).
function M.newFs()
    local host = rawget(_G, "PWN_HOST")
    local fs = {}
    if host then
        fs.mode = function(p) return host.mode(p) end
        fs.size = function(p) return host.size(p) end
        fs.mkdir = function(p) return host.mkdir(p) end
    else
        fs.mode = function(p)
            if os.execute("test -d " .. q(p)) == 0 or os.execute("test -d " .. q(p)) == true then return "directory" end
            local f = io.open(p, "rb")
            if f then f:close() return "file" end
        end
        fs.size = function(p)
            local f = io.open(p, "rb"); if not f then return nil end
            local n = f:seek("end"); f:close(); return n
        end
        fs.mkdir = function(p) return os.execute("mkdir " .. q(p)) end
    end
    fs.remove = function(p) return os.remove(p) end
    fs.rename = function(a, b) return os.rename(a, b) end
    return fs
end

local counter = 0
function M.tempDir()
    counter = counter + 1
    local base = rawget(_G, "PWN_TMP") or os.getenv("PWN_TMP") or "/tmp"
    return string.format("%s/t%d_%d", base, os.time() % 100000, counter)
end

return M
