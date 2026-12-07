-- Orchestrates provider calls, EPUB export and the offline library.
local Errors = require("pwnreader/core/errors")
local Epub = require("pwnreader/exporters/epub")
local Report = require("pwnreader/domain/report")

local K = Errors.KIND

local ReportService = {}
ReportService.__index = ReportService

function ReportService.new(provider, library, storage)
    return setmetatable({ provider = provider, library = library, storage = storage }, ReportService)
end

function ReportService:latest(cursor)
    return self.provider:getLatestReports({ cursor = cursor })
end

-- Server-side search: all filters and ordering are evaluated by the provider's index.
function ReportService:search(spec, cursor)
    return self.provider:searchReports(spec, { cursor = cursor })
end

function ReportService:lookupProgram(handle)
    return self.provider:lookupProgram(handle)
end

function ReportService:details(id)
    return self.provider:getReport(id)
end

-- Download = fetch full content (if `report` lacks it), build EPUB, write atomically, index it.
-- Returns the stored EPUB path.
function ReportService:download(id, report)
    if not report or not report.content then
        local detail, err = self.provider:getReport(id)
        if not detail then return nil, err end
        report = Report.merge(report, detail)
    end
    if not report.content then
        return nil, Errors.new(K.NOT_FOUND, "this report has no public body to download")
    end

    local smart = not self.prefs or self.prefs:get().smart_code ~= false
    local ok, data = pcall(Epub.build, report, { smart_code = smart })
    if not ok then
        return nil, Errors.new(K.INVALID_RESPONSE, "could not build EPUB: " .. tostring(data))
    end
    local path, werr = self.storage:writeAtomic(report.id .. ".epub", data)
    if not path then return nil, werr end
    local _, ierr = self.library:add(report, #data)
    if ierr then return nil, ierr end
    -- Keep the original code blocks for the offline Code Viewer (best effort: the EPUB already holds the code).
    if self.code then self.code:saveBlocks(report.id, self.code.analyze(report.content)) end
    return path
end

function ReportService:remove(id)
    local ok, err = self.library:remove(id)
    if ok and self.code then self.code:removeBlocks(id) end
    return ok, err
end

-- Optional collaborators (set by App): prefs (Smart Code Reader switches) and the code block service.
function ReportService:setCode(code, prefs) self.code, self.prefs = code, prefs end

return ReportService
