-- Persistent updater settings and install state, stored as JSON in the plugin's data directory
-- (outside the plugin code folder, so it survives replacement of the code).
local Errors = require("pwnreader/core/errors")
local Json = require("pwnreader/core/json")
local K = Errors.KIND

local UpdateState = {}
UpdateState.__index = UpdateState

local SETTINGS_FILE, STATE_FILE = "update_settings.json", "update_state.json"

-- fs: core/fs interface; dir: the plugin's data directory (already created by the caller).
function UpdateState.new(fs, dir, defaults)
    return setmetatable({ fs = fs, dir = dir, defaults = defaults }, UpdateState)
end

local function write(self, file, json)
    local path, tmp = self.dir .. "/" .. file, self.dir .. "/" .. file .. ".tmp"
    local ok, werr = self.fs.write(tmp, json)
    if not ok then return nil, Errors.new(K.STORAGE, "cannot save " .. file .. ": " .. tostring(werr)) end
    if not self.fs.rename(tmp, path) then
        self.fs.remove(path) -- some platforms refuse to rename over an existing file
        if not self.fs.rename(tmp, path) then
            self.fs.remove(tmp)
            return nil, Errors.new(K.STORAGE, "cannot save " .. file)
        end
    end
    return true
end

local function load(self, file)
    local raw = self.fs.read(self.dir .. "/" .. file)
    if not raw or #raw > 256 * 1024 then return {} end
    local obj = Json.decode(raw)
    return type(obj) == "table" and obj or {} -- corrupt file: start clean rather than fail
end

function UpdateState:settings()
    local stored = load(self, SETTINGS_FILE)
    local out = {}
    for k, default in pairs(self.defaults) do
        if type(stored[k]) == type(default) then out[k] = stored[k] else out[k] = default end
    end
    return out
end

function UpdateState:setSetting(key, value)
    if type(self.defaults[key]) ~= type(value) then
        return nil, Errors.new(K.INVALID_INPUT, "unknown setting: " .. tostring(key))
    end
    local s = self:settings()
    s[key] = value
    local json, err = Json.encode(s)
    if not json then return nil, err end
    return write(self, SETTINGS_FILE, json)
end

function UpdateState:get()
    return load(self, STATE_FILE)
end

-- Merge `fields` into the stored state (a nil value deletes the key).
function UpdateState:update(fields)
    local st = self:get()
    for k, v in pairs(fields) do st[k] = v end
    local json, err = Json.encode(st)
    if not json then return nil, err end
    local ok, werr = write(self, STATE_FILE, json)
    if not ok then return nil, werr end
    return st
end

return UpdateState
