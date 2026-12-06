-- GitHub Security Advisories provider (public REST API, no authentication).
-- https://docs.github.com/en/rest/security-advisories/global-advisories
-- Reviewed advisories, newest first. The API filters by severity (one value), ecosystem and CWE on the
-- server; it has no free-text search, so keyword search for this source is a LOCAL filter (the UI says so).
-- Unauthenticated limit: 60 requests/hour per IP, reported as a rate-limit error.
local Provider = require("pwnreader/providers/provider")
local Errors = require("pwnreader/core/errors")
local Json = require("pwnreader/core/json")
local Report = require("pwnreader/domain/report")
local K = Errors.KIND

local Ghsa = Provider.extend("ghsa")

local HEADERS = { ["Accept"] = "application/vnd.github+json", ["X-GitHub-Api-Version"] = "2022-11-28" }
local SEVERITIES = { critical = true, high = true, medium = true, low = true }

function Ghsa.new(http, cfg)
    cfg = cfg or {}
    return setmetatable({ http = http, base = cfg.base or "https://api.github.com/advisories",
        page_size = cfg.page_size or 25, max_bytes = cfg.max_bytes or 2 * 1024 * 1024 }, Ghsa)
end

function Ghsa:getCapabilities()
    return { getLatestReports = true, searchReports = true }
end

function Ghsa.validCursor(c)
    return type(c) == "string" and #c <= 300 and c:match("^[%w%-_=%%]+$") ~= nil
end

-- The next page is the `after` value of the Link header's rel="next" URL.
function Ghsa.nextCursor(link)
    if type(link) ~= "string" then return nil end
    for url, rel in link:gmatch('<([^>]+)>%s*;%s*rel="(%w+)"') do
        if rel == "next" then
            local after = url:match("[?&]after=([^&]+)")
            if after and Ghsa.validCursor(after) then return after end
        end
    end
end

local function apiError(err)
    if err and err.status == 403 then
        return Errors.new(K.RATE_LIMITED, "GitHub refused the request (unauthenticated limit: 60 requests per hour).",
            { service = "GitHub", status = 403 })
    elseif err and err.kind == K.RATE_LIMITED then
        err.service = "GitHub"
    end
    return err
end

function Ghsa:_page(severity, cursor)
    local url = string.format("%s?per_page=%d&type=reviewed&sort=published&direction=desc", self.base, self.page_size)
    if severity then
        if not SEVERITIES[severity] then return nil, Errors.new(K.INVALID_INPUT, "invalid severity") end
        url = url .. "&severity=" .. severity
    end
    if cursor ~= nil then
        if not Ghsa.validCursor(cursor) then return nil, Errors.new(K.INVALID_INPUT, "invalid page cursor") end
        url = url .. "&after=" .. cursor
    end
    local resp, err = self.http:get(url, HEADERS, self.max_bytes)
    if not resp then return nil, apiError(err) end
    local list, jerr = Json.decode(resp.body)
    if not list then return nil, jerr end
    local reports = {}
    for _, doc in ipairs(list) do
        local r = Report.fromAdvisory(doc, "ghsa")
        if r then reports[#reports + 1] = r end
    end
    if #list > 0 and #reports == 0 then
        return nil, Errors.new(K.API_CHANGED, "GitHub advisories response has an unexpected format")
    end
    local next_cursor = (#list > 0) and Ghsa.nextCursor(resp.headers and resp.headers["link"]) or nil
    return { reports = reports, next_cursor = next_cursor, total = nil, total_exact = false }
end

function Ghsa:getLatestReports(opts)
    opts = opts or {}
    return self:_page(opts.severity, opts.cursor)
end

-- spec.severities (HackerOne-style spec): exactly one value is evaluated by the server.
function Ghsa:searchReports(spec, opts)
    local sev = spec and spec.severities and #spec.severities == 1 and spec.severities[1] or nil
    return self:_page(sev, opts and opts.cursor)
end

return Ghsa
