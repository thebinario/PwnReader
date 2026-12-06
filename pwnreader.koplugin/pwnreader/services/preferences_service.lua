-- UI preferences (list density, what the list shows, auto-mark-as-read) in one small JSON file in the
-- data directory, outside the plugin code so updates never touch it. Unknown or invalid values fall back
-- to the defaults; the file is never trusted.
local Json = require("pwnreader/core/json")
local Errors = require("pwnreader/core/errors")

local FILE = "preferences.json"
local MAX_BYTES = 16 * 1024

local Prefs = {}
Prefs.__index = Prefs

Prefs.DEFAULTS = { density = "comfortable", show_date = true, show_progress = true, auto_mark_read = false,
    -- Smart Code Reader
    smart_code = true, code_numbers = true, code_wrap = true, code_json = true, code_http = true, code_listing = true,
    code_highlight = false } -- off by default: the HTML view uses MuPDF's thin Courier, less legible than the plain view
local DENSITIES = { comfortable = true, compact = true }

function Prefs.new(storage)
    return setmetatable({ storage = storage, doc = nil }, Prefs)
end

local function sanitize(raw)
    local out = {}
    for k, v in pairs(Prefs.DEFAULTS) do out[k] = v end
    if type(raw) ~= "table" then return out end
    if DENSITIES[raw.density] then out.density = raw.density end
    for k, default in pairs(Prefs.DEFAULTS) do
        if type(default) == "boolean" and type(raw[k]) == "boolean" then out[k] = raw[k] end
    end
    return out
end

function Prefs:get()
    if self.doc then return self.doc end
    local raw = self.storage:read(FILE, MAX_BYTES)
    self.doc = sanitize(raw and Json.decode(raw) or nil)
    return self.doc
end

function Prefs:set(key, value)
    if Prefs.DEFAULTS[key] == nil then return nil, Errors.new(Errors.KIND.INVALID_INPUT, "unknown preference") end
    local doc = self:get()
    local candidate = {}
    for k, v in pairs(doc) do candidate[k] = v end
    candidate[key] = value
    candidate = sanitize(candidate)
    if candidate[key] ~= value then return nil, Errors.new(Errors.KIND.INVALID_INPUT, "invalid value for " .. key) end
    local data, err = Json.encode(candidate)
    if not data then return nil, err end
    local ok, werr = self.storage:writeAtomic(FILE, data)
    if not ok then return nil, werr end
    self.doc = candidate
    return true
end

function Prefs:toggle(key)
    local cur = self:get()[key]
    if type(cur) ~= "boolean" then return nil, Errors.new(Errors.KIND.INVALID_INPUT, "not a toggle") end
    local ok, err = self:set(key, not cur)
    if not ok then return nil, err end
    return not cur
end

function Prefs:cycleDensity()
    local nxt = self:get().density == "comfortable" and "compact" or "comfortable"
    local ok, err = self:set("density", nxt)
    if not ok then return nil, err end
    return nxt
end

return Prefs
