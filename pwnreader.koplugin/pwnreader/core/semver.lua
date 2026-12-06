-- Semantic Versioning 2.0.0 parsing and precedence. Pure; never evaluates anything.
local Semver = {}

local function validIdent(id)
    return id ~= "" and id:match("^[0-9A-Za-z-]+$") ~= nil
end

local function numeric(id) return id:match("^%d+$") ~= nil end

-- Accepts "1.2.3", "v1.2.3", "1.2.3-rc.1". Build metadata is rejected: it never appears in our tags.
function Semver.parse(text)
    if type(text) ~= "string" or #text > 64 then return nil end
    local s = text:gsub("^v", "")
    local core, pre = s:match("^([^-]+)%-(.+)$")
    core = core or s
    local a, b, c = core:match("^(%d+)%.(%d+)%.(%d+)$")
    if not a then return nil end
    for _, part in ipairs({ a, b, c }) do
        if #part > 9 or (#part > 1 and part:sub(1, 1) == "0") then return nil end
    end
    local ids
    if pre then
        ids = {}
        for id in (pre .. "."):gmatch("([^.]*)%.") do
            if not validIdent(id) then return nil end
            if numeric(id) and #id > 1 and id:sub(1, 1) == "0" then return nil end
            ids[#ids + 1] = id
        end
    end
    return {
        major = tonumber(a), minor = tonumber(b), patch = tonumber(c),
        pre = ids, text = core .. (pre and ("-" .. pre) or ""),
    }
end

function Semver.isPrerelease(v) return v.pre ~= nil end

-- Returns -1, 0 or 1 (a < b, a == b, a > b) following SemVer 2.0.0 section 11.
function Semver.compare(a, b)
    if type(a) == "string" then a = Semver.parse(a) end
    if type(b) == "string" then b = Semver.parse(b) end
    assert(a and b, "invalid version")
    for _, k in ipairs({ "major", "minor", "patch" }) do
        if a[k] ~= b[k] then return a[k] < b[k] and -1 or 1 end
    end
    if not a.pre and not b.pre then return 0 end
    if not a.pre then return 1 end   -- a release outranks its own pre-releases
    if not b.pre then return -1 end
    for i = 1, math.max(#a.pre, #b.pre) do
        local x, y = a.pre[i], b.pre[i]
        if x == nil then return -1 end
        if y == nil then return 1 end
        if x ~= y then
            local nx, ny = numeric(x), numeric(y)
            if nx and ny then return tonumber(x) < tonumber(y) and -1 or 1 end
            if nx then return -1 end
            if ny then return 1 end
            return x < y and -1 or 1
        end
    end
    return 0
end

return Semver
