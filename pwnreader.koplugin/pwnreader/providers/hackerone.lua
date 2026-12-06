-- HackerOne provider (public, unauthenticated access only).
--
-- Listing: POST https://hackerone.com/graphql, `search(index: CompleteHacktivityReportIndex)`,
--          the same undocumented query used by h1grep (Apache-2.0), see docs/REFERENCES.md.
-- Detail:  GET  https://hackerone.com/reports/<id>.json  (full Markdown body for disclosed reports)
--
-- Both are undocumented and may change; every response is validated and shape drift is
-- reported as an `api_changed` error rather than crashing.
local Provider = require("pwnreader/providers/provider")
local Errors = require("pwnreader/core/errors")
local Json = require("pwnreader/core/json")
local Report = require("pwnreader/domain/report")
local Storage = require("pwnreader/core/storage")
local Config = require("pwnreader/config")

local K = Errors.KIND
local HackerOne = Provider.extend("hackerone")

function HackerOne.new(http, cfg)
    local self = setmetatable({}, HackerOne)
    self.http = http
    self.cfg = cfg or Config.HACKERONE
    return self
end

function HackerOne:getCapabilities()
    return { getLatestReports = true, getReport = true }
end

local function gqlEscape(s)
    return (s:gsub('[\\"]', "\\%0"))
end

function HackerOne.validCursor(c)
    return type(c) == "string" and #c <= 64 and c:match("^[%w%-_=+/]+$") ~= nil
end

-- Inline query (no variables): HackerOne's server has crashed on variable + filter combos
-- (see h1grep notes). The cursor is validated against a strict charset before interpolation.
function HackerOne.buildLatestQuery(page_size, cursor)
    local after = ""
    if cursor then
        assert(HackerOne.validCursor(cursor), "invalid cursor")
        after = string.format(', after: "%s"', gqlEscape(cursor))
    end
    return string.format(
        '{ search(index: CompleteHacktivityReportIndex, '
        .. 'query: {bool: {filter: [{terms: {substate: ["resolved"]}}]}}, '
        .. 'first: %d%s, sort: {field: "disclosed_at", direction: DESC}) '
        .. '{ total_count pageInfo { endCursor hasNextPage } nodes { ... on HacktivityDocument { '
        .. 'id severity_rating total_awarded_amount currency cwe votes disclosed_at '
        .. 'team { handle name } reporter { username } report { _id title url disclosed_at } } } } }',
        page_size, after)
end

-- opts: { cursor = string|nil, page_size = number|nil }
-- Returns { reports = {...}, next_cursor = string|nil, total = number|nil } or nil, err.
function HackerOne:getLatestReports(opts)
    opts = opts or {}
    local page_size = math.max(1, math.min(opts.page_size or self.cfg.PAGE_SIZE, 50))
    if opts.cursor ~= nil and not HackerOne.validCursor(opts.cursor) then
        return nil, Errors.new(K.INVALID_INPUT, "invalid page cursor")
    end

    local body = Json.encode({ query = HackerOne.buildLatestQuery(page_size, opts.cursor) })
    if not body then return nil, Errors.new(K.INVALID_INPUT, "cannot build query") end

    local resp, err = self.http:post(self.cfg.GRAPHQL_URL, body, {
        ["content-type"] = "application/json",
        ["accept"] = "application/json",
    }, Config.HTTP.MAX_LIST_BYTES)
    if not resp then return nil, err end

    local doc, jerr = Json.decode(resp.body)
    if not doc then return nil, jerr end

    if type(doc.errors) == "table" and #doc.errors > 0 then
        local first = type(doc.errors[1]) == "table" and doc.errors[1].message or nil
        return nil, Errors.new(K.API_CHANGED, "GraphQL error: " .. tostring(first):sub(1, 120))
    end
    local search = type(doc.data) == "table" and doc.data.search or nil
    if type(search) ~= "table" or type(search.nodes) ~= "table" then
        return nil, Errors.new(K.API_CHANGED, "missing data.search.nodes")
    end

    local reports, seen = {}, {}
    for _, node in ipairs(search.nodes) do
        local r = Report.fromHacktivityNode(node, "hackerone")
        -- Undisclosed rows have no `report`; paging offsets can also repeat rows.
        if r and not seen[r.id] then
            seen[r.id] = true
            reports[#reports + 1] = r
        end
    end

    local next_cursor
    local info = search.pageInfo
    if type(info) == "table" and info.hasNextPage == true and HackerOne.validCursor(info.endCursor) then
        next_cursor = info.endCursor
    end
    if #search.nodes == 0 then next_cursor = nil end

    return {
        reports = reports,
        next_cursor = next_cursor,
        total = type(search.total_count) == "number" and search.total_count or nil,
        raw_count = #search.nodes,
    }
end

function HackerOne:getReport(id)
    if not Storage.validReportId(id) then
        return nil, Errors.new(K.INVALID_INPUT, "invalid report id")
    end
    local resp, err = self.http:get(string.format(self.cfg.REPORT_URL, id),
        { accept = "application/json" }, Config.HTTP.MAX_REPORT_BYTES)
    if not resp then return nil, err end

    local doc, jerr = Json.decode(resp.body)
    if not doc then return nil, jerr end
    local report = Report.fromReportJson(doc, "hackerone")
    if not report or report.id ~= tostring(id) then
        return nil, Errors.new(K.API_CHANGED, "report document has unexpected shape")
    end
    return report
end

return HackerOne
