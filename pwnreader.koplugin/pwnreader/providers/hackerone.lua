-- HackerOne provider (public, unauthenticated access only).
--
-- Listing: POST https://hackerone.com/graphql, `search(index: CompleteHacktivityReportIndex)`,
--          the undocumented query used by h1grep (Apache-2.0); filters/sorting are evaluated
--          server-side through `query_string` (see domain/query.lua, docs/REFERENCES.md).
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
local Query = require("pwnreader/domain/query")
local Taxonomy = require("pwnreader/domain/taxonomy")

local K = Errors.KIND
local HackerOne = Provider.extend("hackerone")

function HackerOne.new(http, cfg)
    local self = setmetatable({}, HackerOne)
    self.http = http
    self.cfg = cfg or Config.HACKERONE
    return self
end

function HackerOne:getCapabilities()
    return {
        getLatestReports = true, getReport = true, searchReports = true,
        getCategories = true, getReportsByCategory = true, getReportsByProgram = true,
        lookupProgram = true,
    }
end

local function gqlEscape(s)
    return (s:gsub('[\\"]', "\\%0"))
end

function HackerOne.validCursor(c)
    return type(c) == "string" and #c <= 64 and c:match("^[%w%-_=+/]+$") ~= nil
end

local FIELDS = "id severity_rating total_awarded_amount currency cwe votes disclosed_at "
    .. "team { handle name } reporter { username } report { _id title url disclosed_at }"

-- Inline query (no GraphQL variables): HackerOne's server has crashed on variable + filter
-- combinations (see h1grep notes). Every interpolated piece is either produced by
-- domain/query.lua from validated input, or checked against a strict charset (cursor).
-- Returns the query string, or nil + error.
function HackerOne.buildSearchQuery(spec, page_size, cursor)
    local lucene, why = Query.toLucene(spec)
    if not lucene then return nil, Errors.new(K.INVALID_INPUT, "invalid search: " .. tostring(why)) end
    if cursor ~= nil and not HackerOne.validCursor(cursor) then
        return nil, Errors.new(K.INVALID_INPUT, "invalid page cursor")
    end
    local sort = Query.sortOf(spec)
    local after = cursor and string.format(', after: "%s"', gqlEscape(cursor)) or ""
    return string.format(
        '{ search(index: CompleteHacktivityReportIndex, query: {bool: {}}, query_string: "%s", '
        .. 'first: %d%s, sort: {field: "%s", direction: %s}) '
        .. '{ total_count pageInfo { endCursor hasNextPage } nodes { ... on HacktivityDocument { %s } } } }',
        gqlEscape(lucene), page_size, after, sort.field, sort.direction, FIELDS)
end

-- spec: domain/query.lua table. opts: { cursor = string|nil, page_size = number|nil }
-- Returns { reports, next_cursor, total, total_exact, raw_count } or nil, err.
-- `total_exact` is false when HackerOne's 10,000-hit window is hit: the real count is then unknown.
function HackerOne:searchReports(spec, opts)
    opts = opts or {}
    local page_size = math.max(1, math.min(opts.page_size or self.cfg.PAGE_SIZE, 50))
    local query, qerr = HackerOne.buildSearchQuery(spec or Query.new(), page_size, opts.cursor)
    if not query then return nil, qerr end

    local body = Json.encode({ query = query })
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
        -- Rows without a public `report` are dropped; offset paging can also repeat rows.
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

    local total = type(search.total_count) == "number" and search.total_count or nil
    return {
        reports = reports,
        next_cursor = next_cursor,
        total = total,
        total_exact = total ~= nil and total < self.cfg.MAX_RESULTS,
        raw_count = #search.nodes,
    }
end

-- Newest public disclosures, no filters (the v0.1.0 "Latest Reports" feed, now over all
-- disclosed reports rather than only `resolved` ones).
function HackerOne:getLatestReports(opts)
    return self:searchReports(Query.new(), opts)
end

function HackerOne:getCategories()
    return Taxonomy.categories
end

function HackerOne:getReportsByCategory(category_id, opts)
    local spec = Query.new()
    spec.categories = { category_id }
    return self:searchReports(spec, opts)
end

function HackerOne:getReportsByProgram(handle, opts)
    local spec = Query.new()
    spec.programs = { handle }
    return self:searchReports(spec, opts)
end

-- Resolve a program handle to its public name. Returns { handle, name } or nil, err
-- (not_found when the program does not exist or is not public).
function HackerOne:lookupProgram(handle)
    if not Query.validHandle(handle) then
        return nil, Errors.new(K.INVALID_INPUT, "invalid program handle")
    end
    local body = Json.encode({ query = string.format('{ team(handle: "%s") { handle name } }', handle) })
    local resp, err = self.http:post(self.cfg.GRAPHQL_URL, body, {
        ["content-type"] = "application/json", ["accept"] = "application/json",
    }, Config.HTTP.MAX_LIST_BYTES)
    if not resp then return nil, err end
    local doc, jerr = Json.decode(resp.body)
    if not doc then return nil, jerr end
    local team = type(doc.data) == "table" and doc.data.team or nil
    if type(team) == "table" and type(team.handle) == "string" then
        return { handle = team.handle, name = Report.cleanText(team.name, 120) }
    end
    local e1 = type(doc.errors) == "table" and doc.errors[1] or nil
    if type(e1) == "table" and (e1.type == "NOT_FOUND" or tostring(e1.message):find("does not exist", 1, true)) then
        return nil, Errors.new(K.NOT_FOUND, "program not found")
    end
    return nil, Errors.new(K.API_CHANGED, "unexpected team lookup response")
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
