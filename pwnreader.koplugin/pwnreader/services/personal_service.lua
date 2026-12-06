-- Personal data: favorites and reading history, in one small JSON file in the data directory
-- (outside the plugin code, so it survives updates). Entries keep a snapshot of the list-level
-- metadata so they can be shown offline; nothing else is stored about a report.
local Errors = require("pwnreader/core/errors")
local Json = require("pwnreader/core/json")
local Storage = require("pwnreader/core/storage")
local K = Errors.KIND

local FILE = "personal.json"
local MAX_BYTES = 2 * 1024 * 1024
local MAX_HISTORY = 500

local Personal = {}
Personal.__index = Personal

function Personal.new(storage, now)
    return setmetatable({ storage = storage, now = now or os.time, doc = nil }, Personal)
end

local SNAPSHOT_FIELDS = { "provider", "title", "program", "program_handle", "severity", "category", "bounty",
    "currency", "disclosed_at", "url" }

local function snapshot(report)
    local s = {}
    for _, k in ipairs(SNAPSHOT_FIELDS) do s[k] = report[k] end
    s.program = s.program or report.program_handle
    return s
end

function Personal:_load()
    if self.doc then return end
    self.doc = { version = 1, favorites = {}, history = {} }
    local raw, err = self.storage:read(FILE, MAX_BYTES)
    if not raw then
        if err and err.kind ~= K.NOT_FOUND then self.storage:writeAtomic(FILE .. ".corrupt", "") end
        return
    end
    local doc = Json.decode(raw)
    if not doc then
        self.storage:writeAtomic(FILE .. ".corrupt", raw) -- keep evidence, start clean
        return
    end
    for _, section in ipairs({ "favorites", "history" }) do
        if type(doc[section]) == "table" then
            for id, e in pairs(doc[section]) do
                if Storage.validReportId(id) and type(e) == "table" then self.doc[section][id] = e end
            end
        end
    end
end

function Personal:_save()
    local data, err = Json.encode(self.doc)
    if not data then return nil, err end
    return self.storage:writeAtomic(FILE, data)
end

local function checkId(id)
    id = tostring(id or "")
    if not Storage.validReportId(id) then return nil, Errors.new(K.INVALID_INPUT, "invalid report id") end
    return id
end

function Personal:isFavorite(id)
    self:_load()
    return self.doc.favorites[tostring(id)] ~= nil
end

-- Toggle; returns the new state (true = now a favorite).
function Personal:toggleFavorite(report)
    self:_load()
    local id, err = checkId(report.id)
    if not id then return nil, err end
    local now_fav
    if self.doc.favorites[id] then
        self.doc.favorites[id] = nil
        now_fav = false
    else
        local e = snapshot(report)
        e.id, e.favorited_at = id, self.now()
        self.doc.favorites[id] = e
        now_fav = true
    end
    local ok, serr = self:_save()
    if not ok then return nil, serr end
    return now_fav
end

-- Newest favorite first.
function Personal:favorites()
    self:_load()
    local out = {}
    for _, e in pairs(self.doc.favorites) do out[#out + 1] = e end
    table.sort(out, function(a, b)
        if (a.favorited_at or 0) ~= (b.favorited_at or 0) then return (a.favorited_at or 0) > (b.favorited_at or 0) end
        return a.id > b.id
    end)
    return out
end

-- Record that a report was opened for reading.
function Personal:recordOpened(report)
    self:_load()
    local id, err = checkId(report.id)
    if not id then return nil, err end
    local e = self.doc.history[id] or { opens = 0 }
    for k, v in pairs(snapshot(report)) do e[k] = v end
    e.id, e.opens, e.last_opened = id, (e.opens or 0) + 1, self.now()
    e.first_opened = e.first_opened or e.last_opened
    self.doc.history[id] = e
    -- Bound the file: drop the least recently opened beyond the cap.
    local n = 0
    for _ in pairs(self.doc.history) do n = n + 1 end
    if n > MAX_HISTORY then
        local all = self:history()
        for i = MAX_HISTORY + 1, #all do self.doc.history[all[i].id] = nil end
    end
    return self:_save()
end

function Personal:markFinished(report, finished)
    self:_load()
    local id, err = checkId(report.id)
    if not id then return nil, err end
    local e = self.doc.history[id]
    if not e then
        local ok, rerr = self:recordOpened(report)
        if not ok then return nil, rerr end
        e = self.doc.history[id]
    end
    e.finished_at = finished and self.now() or nil
    local ok, serr = self:_save()
    if not ok then return nil, serr end
    return finished and true or false
end

-- The reading-history entry of a report (nil = never opened).
function Personal:entry(id)
    self:_load()
    return self.doc.history[tostring(id)]
end

function Personal:isFinished(id)
    self:_load()
    local e = self.doc.history[tostring(id)]
    return e ~= nil and e.finished_at ~= nil
end

-- Most recently opened first.
function Personal:history()
    self:_load()
    local out = {}
    for _, e in pairs(self.doc.history) do out[#out + 1] = e end
    table.sort(out, function(a, b)
        if (a.last_opened or 0) ~= (b.last_opened or 0) then return (a.last_opened or 0) > (b.last_opened or 0) end
        return a.id > b.id
    end)
    return out
end

function Personal:clearHistory()
    self:_load()
    self.doc.history = {}
    return self:_save()
end

-- Simple reading statistics for the history screen.
function Personal:stats()
    self:_load()
    local opened, finished, opens = 0, 0, 0
    for _, e in pairs(self.doc.history) do
        opened, opens = opened + 1, opens + (e.opens or 0)
        if e.finished_at then finished = finished + 1 end
    end
    local favs = 0
    for _ in pairs(self.doc.favorites) do favs = favs + 1 end
    return { opened = opened, finished = finished, opens = opens, favorites = favs }
end

return Personal
