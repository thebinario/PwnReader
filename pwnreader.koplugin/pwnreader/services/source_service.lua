-- Report sources (providers): which are enabled, one uniform way to fetch a page from any of them, a small
-- per-source cache of the last good first page (so a source can still be browsed offline), search over
-- loaded reports for sources without server-side search, and cross-source de-duplication.
-- HackerOne keeps its own, richer path (ReportService:search); everything else goes through here.
local Errors = require("pwnreader/core/errors")
local Json = require("pwnreader/core/json")
local Storage = require("pwnreader/core/storage")
local Query = require("pwnreader/domain/query")
local K = Errors.KIND

local Sources = {}
Sources.__index = Sources

local SETTINGS = "sources.json"
local MAX_CACHE_BYTES = 512 * 1024
local CACHE_KEEP = { "id", "provider", "title", "url", "program", "severity", "severity_score", "category", "cwe",
    "disclosed_at", "summary", "cve_ids" }

-- catalog: array of { id, name, short, default_enabled }. providers: id -> provider object.
-- hackerone: the existing ReportService (search stays server-side there).
function Sources.new(o)
    local self = setmetatable({}, Sources)
    self.catalog, self.providers, self.storage, self.hackerone = o.catalog, o.providers, o.storage, o.hackerone
    self.now = o.now or os.time
    self.by_id = {}
    for _, c in ipairs(self.catalog) do self.by_id[c.id] = c end
    return self
end

function Sources:_loadSettings()
    if self.enabled then return end
    self.enabled = {}
    for _, c in ipairs(self.catalog) do self.enabled[c.id] = c.default_enabled and true or false end
    local raw = self.storage:read(SETTINGS, 16 * 1024)
    local doc = raw and Json.decode(raw)
    if type(doc) == "table" and type(doc.enabled) == "table" then
        for id in pairs(self.enabled) do
            if type(doc.enabled[id]) == "boolean" then self.enabled[id] = doc.enabled[id] end
        end
    end
    local any = false
    for _, v in pairs(self.enabled) do any = any or v end
    if not any then self.enabled.hackerone = true end
end

function Sources:isEnabled(id)
    self:_loadSettings()
    return self.enabled[id] == true
end

-- Enabled sources in catalog order.
function Sources:enabledList()
    self:_loadSettings()
    local out = {}
    for _, c in ipairs(self.catalog) do if self.enabled[c.id] then out[#out + 1] = c end end
    return out
end

function Sources:list()
    self:_loadSettings()
    local out = {}
    for _, c in ipairs(self.catalog) do
        out[#out + 1] = { id = c.id, name = c.name, short = c.short, enabled = self.enabled[c.id] == true,
            note = c.note }
    end
    return out
end

-- At least one source always stays enabled.
function Sources:setEnabled(id, value)
    self:_loadSettings()
    if not self.by_id[id] then return nil, Errors.new(K.INVALID_INPUT, "unknown source") end
    if type(value) ~= "boolean" then return nil, Errors.new(K.INVALID_INPUT, "invalid value") end
    local previous = self.enabled[id]
    self.enabled[id] = value
    local any = false
    for _, v in pairs(self.enabled) do any = any or v end
    if not any then
        self.enabled[id] = previous
        return nil, Errors.new(K.INVALID_INPUT, "at least one source must stay enabled")
    end
    local data, err = Json.encode({ version = 1, enabled = self.enabled })
    if not data then self.enabled[id] = previous; return nil, err end
    local ok, werr = self.storage:writeAtomic(SETTINGS, data)
    if not ok then self.enabled[id] = previous; return nil, werr end
    return true
end

local function cacheName(id) return "cache-" .. id .. ".json" end

function Sources:_writeCache(id, reports)
    local slim = {}
    for i, r in ipairs(reports) do
        if i > 50 then break end
        local s = {}
        for _, k in ipairs(CACHE_KEEP) do s[k] = r[k] end
        slim[#slim + 1] = s
    end
    local data = Json.encode({ version = 1, fetched_at = self.now(), reports = slim })
    if data and #data <= MAX_CACHE_BYTES then self.storage:writeAtomic(cacheName(id), data) end
end

-- Last good first page of a source (without article bodies): { reports, fetched_at } or nil.
function Sources:cached(id)
    if not self.by_id[id] then return nil end
    local raw = self.storage:read(cacheName(id), MAX_CACHE_BYTES)
    local doc = raw and Json.decode(raw)
    if type(doc) ~= "table" or type(doc.reports) ~= "table" then return nil end
    local out = {}
    for _, r in ipairs(doc.reports) do
        if type(r) == "table" and Storage.validReportId(r.id) and type(r.title) == "string" then out[#out + 1] = r end
    end
    return { reports = out, fetched_at = tonumber(doc.fetched_at) }
end

local OFFLINE_KINDS = { [K.OFFLINE] = true, [K.NETWORK] = true, [K.TIMEOUT] = true, [K.RATE_LIMITED] = true,
    [K.HTTP] = true, [K.TLS] = true }

-- One source. HackerOne: server-side spec search. Others: first page (GHSA also severity), cached.
-- Returns { reports, next_cursor, total, total_exact, from_cache = bool, cached_at } | nil, err
function Sources:fetch(id, spec, cursor) -- luacheck: ignore 212
    if not self.by_id[id] then return nil, Errors.new(K.INVALID_INPUT, "unknown source") end
    if id == "hackerone" then return self.hackerone:search(spec, cursor) end
    local provider = self.providers[id]
    if not provider then return nil, Errors.new(K.UNSUPPORTED, "source not available") end
    local page, err
    if provider.getCapabilities and provider:getCapabilities().searchReports then
        page, err = provider:searchReports(spec, { cursor = cursor })
    else
        page, err = provider:getLatestReports({ cursor = cursor })
    end
    -- Keyword search has no server side for these sources: it only filters the items that were loaded.
    local words = spec and Query.textWords(spec.text) or {}
    local function narrowed(p)
        if #words > 0 then
            p.reports = Sources.localFilter(p.reports, words)
            p.local_filtered = true
            if p.total_exact then p.total = #p.reports end
        end
        return p
    end
    if page then
        if cursor == nil and spec and #(spec.severities or {}) == 0 then self:_writeCache(id, page.reports) end
        return narrowed(page)
    end
    if cursor == nil and err and OFFLINE_KINDS[err.kind] then
        local c = self:cached(id)
        if c and #c.reports > 0 then
            return narrowed({ reports = c.reports, next_cursor = nil, total = #c.reports, total_exact = true,
                from_cache = true, cached_at = c.fetched_at, cache_error = err })
        end
    end
    return nil, err
end

-- Newest first by disclosure date (ISO strings sort correctly); undated last.
local function newer(a, b)
    local da, db = a.disclosed_at or "", b.disclosed_at or ""
    if da ~= db then return da > db end
    return a.id > b.id
end

local function dedupeKey(r)
    if type(r.cve_ids) == "table" and r.cve_ids[1] then return "cve:" .. r.cve_ids[1] end
    local u = tostring(r.url or ""):lower():gsub("#.*$", ""):gsub("/+$", "")
    return "url:" .. u
end

-- Removes reports that describe the same thing (same CVE, or same URL); the first occurrence wins, so
-- callers pass the preferred source first.
function Sources.dedupe(reports)
    local seen, out = {}, {}
    for _, r in ipairs(reports) do
        local key = dedupeKey(r)
        if not seen[key] then seen[key] = true; out[#out + 1] = r end
    end
    return out
end

-- Every enabled source's first page, merged. Failures of single sources are reported, not hidden.
-- Returns { reports, warnings = { {source, err} }, total = #reports } | nil, err (all sources failed)
function Sources:fetchAll(spec)
    local merged, warnings, ok_count = {}, {}, 0
    for _, c in ipairs(self:enabledList()) do
        local page, err = self:fetch(c.id, spec, nil)
        if page then
            ok_count = ok_count + 1
            for _, r in ipairs(page.reports) do merged[#merged + 1] = r end
            if page.from_cache then warnings[#warnings + 1] = { source = c.id, err = page.cache_error, cached = true } end
        else
            warnings[#warnings + 1] = { source = c.id, err = err }
        end
    end
    if ok_count == 0 then return nil, warnings[1] and warnings[1].err or Errors.new(K.UNSUPPORTED, "no source enabled") end
    table.sort(merged, newer)
    merged = Sources.dedupe(merged)
    return { reports = merged, next_cursor = nil, total = #merged, total_exact = true, warnings = warnings }
end

-- Full report (with body) for a non-HackerOne id: re-fetch the source's first page and pick it.
function Sources:details(report_id)
    local source = report_id:match("^(%a+)%-")
    local prefix = { ghsa = "ghsa", pz = "projectzero", ps = "portswigger" }
    local id = prefix[source or ""]
    if not id or not self.providers[id] then
        return nil, Errors.new(K.UNSUPPORTED, "this source cannot provide report details")
    end
    local page, err = self.providers[id]:getLatestReports({})
    if not page then return nil, err end
    for _, r in ipairs(page.reports) do if r.id == report_id then return r end end
    return nil, Errors.new(K.NOT_FOUND, "this report is no longer in the source's latest feed")
end

-- Keyword filter over already-loaded reports (all words must match). Used for sources without
-- server-side search; callers must say it only covers the loaded reports.
function Sources.localFilter(reports, words)
    if not words or #words == 0 then return reports end
    local out = {}
    for _, r in ipairs(reports) do
        local hay = table.concat({ r.title or "", r.program or "", r.summary or "", r.category or "", r.cwe or "",
            r.cve_ids and r.cve_ids[1] or "" }, " "):lower()
        local all = true
        for _, w in ipairs(words) do
            if not hay:find(w:lower(), 1, true) then all = false; break end
        end
        if all then out[#out + 1] = r end
    end
    return out
end

return Sources
