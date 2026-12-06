-- Versioned local data schema. Data lives in the data directory (never in the plugin folder), so
-- an update only needs a migration when the on-disk layout changes. Files are copied aside
-- before any migration step runs. A newer schema than this code understands is refused, never
-- "downgraded" silently.
local Errors = require("pwnreader/core/errors")
local Json = require("pwnreader/core/json")
local K = Errors.KIND

local Migration = {}

local FILE = "schema.json"
-- Files that carry personal data and must be copied before a migration.
Migration.DATA_FILES = { "index.json", "personal.json", "update_settings.json" }

-- migrations[n] upgrades data from schema n to n+1; empty because schema 1 is the first one.
Migration.steps = {}

function Migration.run(storage, supported, steps)
    steps = steps or Migration.steps
    local current = 1 -- data written by v0.1.0 - v0.2.0 predates schema.json and is schema 1
    local raw = storage:read(FILE, 4096)
    if raw then
        local doc = Json.decode(raw)
        if doc and tonumber(doc.schema) then current = tonumber(doc.schema) end
    end
    if current > supported then
        return nil, Errors.new(K.UNSUPPORTED,
            "your PwnReader data was created by a newer version (schema " .. current .. "); update PwnReader or restore it")
    end
    for from = current, supported - 1 do
        for _, name in ipairs(Migration.DATA_FILES) do
            local data = storage:read(name, 8 * 1024 * 1024)
            if data then
                local ok, err = storage:writeAtomic(name .. ".pre-schema" .. from, data)
                if not ok then return nil, err end
            end
        end
        local step = steps[from]
        if not step then
            return nil, Errors.new(K.UNSUPPORTED, "no migration from data schema " .. from)
        end
        local ok, err = step(storage)
        if not ok then return nil, err or Errors.new(K.STORAGE, "migration failed") end
        local wok, werr = storage:writeAtomic(FILE, Json.encode({ schema = from + 1 }))
        if not wok then return nil, werr end
    end
    if current == supported and not raw then
        local wok, werr = storage:writeAtomic(FILE, Json.encode({ schema = supported }))
        if not wok then return nil, werr end
    end
    return true
end

return Migration
