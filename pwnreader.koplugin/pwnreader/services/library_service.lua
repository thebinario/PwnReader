-- Offline library: tracks downloaded reports in an index file next to the EPUBs.
-- Paths are always derived from the validated numeric id, never from stored index values.
local Errors = require("pwnreader/core/errors")
local Json = require("pwnreader/core/json")
local Storage = require("pwnreader/core/storage")

local K = Errors.KIND
local INDEX = "index.json"
local MAX_INDEX_BYTES = 4 * 1024 * 1024

local Library = {}
Library.__index = Library

function Library.new(storage, now)
    return setmetatable({ storage = storage, now = now or os.time, entries = nil }, Library)
end

local function fileFor(id) return id .. ".epub" end

function Library:_load()
    if self.entries then return end
    self.entries = {}
    local raw, err = self.storage:read(INDEX, MAX_INDEX_BYTES)
    if not raw then
        -- A missing index is normal on first run; anything else is treated as corruption.
        if err and err.kind ~= K.NOT_FOUND then
            self.storage:writeAtomic(INDEX .. ".corrupt", "")
        end
        return
    end
    local doc = Json.decode(raw)
    if not doc or type(doc.reports) ~= "table" then
        self.storage:writeAtomic(INDEX .. ".corrupt", raw) -- keep evidence, start clean
        return
    end
    for id, e in pairs(doc.reports) do
        if Storage.validReportId(id) and type(e) == "table" then
            e.id = id
            self.entries[id] = e
        end
    end
end

function Library:_save()
    local reports = {}
    for id, e in pairs(self.entries) do reports[id] = e end
    local data, err = Json.encode({ version = 1, reports = reports })
    if not data then return nil, err end
    return self.storage:writeAtomic(INDEX, data)
end

function Library:isDownloaded(id)
    self:_load()
    local e = self.entries[tostring(id)]
    return e ~= nil and self.storage:exists(fileFor(e.id))
end

function Library:get(id)
    self:_load()
    local e = self.entries[tostring(id)]
    if e and self.storage:exists(fileFor(e.id)) then return e end
    return nil
end

function Library:epubPath(id)
    if not Storage.validReportId(id) then return nil end
    return (self.storage:path(fileFor(tostring(id))))
end

-- Newest download first.
function Library:list()
    self:_load()
    local out = {}
    for _, e in pairs(self.entries) do
        if self.storage:exists(fileFor(e.id)) then out[#out + 1] = e end
    end
    table.sort(out, function(a, b)
        if (a.downloaded_at or 0) ~= (b.downloaded_at or 0) then
            return (a.downloaded_at or 0) > (b.downloaded_at or 0)
        end
        return a.id > b.id
    end)
    return out
end

function Library:add(report, size)
    self:_load()
    if not Storage.validReportId(report.id) then
        return nil, Errors.new(K.INVALID_INPUT, "invalid report id")
    end
    self.entries[report.id] = {
        id = report.id, provider = report.provider, title = report.title,
        program = report.program or report.program_handle, severity = report.severity, category = report.category,
        bounty = report.bounty, currency = report.currency, disclosed_at = report.disclosed_at,
        url = report.url, size = size, downloaded_at = self.now(),
    }
    return self:_save()
end

function Library:remove(id)
    self:_load()
    id = tostring(id)
    if not Storage.validReportId(id) then
        return nil, Errors.new(K.INVALID_INPUT, "invalid report id")
    end
    local ok, err = self.storage:remove(fileFor(id))
    if not ok then return nil, err end
    self.entries[id] = nil
    return self:_save()
end

return Library
