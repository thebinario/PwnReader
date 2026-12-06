-- TEST-ONLY in-memory filesystem implementing the interface of core/fs.lua, with fault injection.
local M = {}

function M.new()
    local fs = { nodes = { ["/"] = "dir" }, free_bytes = nil, fail = {}, writes = 0 }
    local function norm(p) return (p:gsub("/+$", "")) end
    local function parent(p) return p:match("^(.*)/[^/]+$") or "/" end
    local function ensureParent(p)
        local par = parent(p)
        return par == "" or par == "/" or fs.nodes[par] == "dir"
    end
    function fs.mode(p)
        p = norm(p)
        local n = fs.nodes[p]
        if n == "dir" then return "directory" elseif n == "link" then return "link" elseif n then return "file" end
    end
    function fs.size(p) local n = fs.nodes[norm(p)]; return type(n) == "string" and n ~= "dir" and n ~= "link" and #n or nil end
    function fs.mkdir(p)
        p = norm(p)
        if fs.fail.mkdir or fs.nodes[p] or not ensureParent(p) then return nil end
        fs.nodes[p] = "dir"; return true
    end
    local function hasChildren(p)
        for k in pairs(fs.nodes) do if k ~= p and k:sub(1, #p + 1) == p .. "/" then return true end end
    end
    function fs.rmdir(p)
        p = norm(p)
        if fs.nodes[p] ~= "dir" or hasChildren(p) then return nil end
        fs.nodes[p] = nil; return true
    end
    function fs.remove(p)
        p = norm(p)
        if not fs.nodes[p] or fs.nodes[p] == "dir" then return nil end
        fs.nodes[p] = nil; return true
    end
    function fs.rename(a, b)
        a, b = norm(a), norm(b)
        if fs.fail.rename and fs.fail.rename(a, b) then return nil end
        if not fs.nodes[a] or not ensureParent(b) or fs.nodes[b] then return nil end
        local moves = {}
        for k, v in pairs(fs.nodes) do
            if k == a or k:sub(1, #a + 1) == a .. "/" then moves[#moves + 1] = { k, v } end
        end
        for _, m in ipairs(moves) do fs.nodes[m[1]] = nil end
        for _, m in ipairs(moves) do fs.nodes[b .. m[1]:sub(#a + 1)] = m[2] end
        return true
    end
    function fs.list(p)
        p = norm(p)
        if fs.nodes[p] ~= "dir" then return nil end
        local out = {}
        for k in pairs(fs.nodes) do
            if k:sub(1, #p + 1) == p .. "/" and not k:sub(#p + 2):find("/") then out[#out + 1] = k:sub(#p + 2) end
        end
        table.sort(out)
        return out
    end
    function fs.read(p) local n = fs.nodes[norm(p)]; if type(n) == "string" and n ~= "dir" and n ~= "link" then return n end end
    function fs.write(p, data)
        p = norm(p)
        if fs.fail.write and fs.fail.write(p) then return nil, "disk full" end
        if not ensureParent(p) or fs.nodes[p] == "dir" then return nil, "no such directory" end
        fs.nodes[p] = data
        fs.writes = fs.writes + 1
        return true
    end
    function fs.free() return fs.free_bytes end
    -- helpers for tests
    function fs.put(p, data)
        local acc = ""
        for seg in parent(p):gmatch("[^/]+") do acc = acc .. "/" .. seg; fs.nodes[acc] = fs.nodes[acc] or "dir" end
        fs.nodes[norm(p)] = data
    end
    function fs.symlink(p) fs.put(p, "link"); fs.nodes[norm(p)] = "link" end
    function fs.snapshot(root)
        local out = {}
        for k, v in pairs(fs.nodes) do
            if k:sub(1, #root + 1) == root .. "/" and v ~= "dir" then out[k:sub(#root + 2)] = v end
        end
        return out
    end
    return fs
end

return M
