-- Search specification ("filters") and its translation into HackerOne's Lucene `query_string`.
--
-- Every filter is evaluated by HackerOne's search index (verified live 2026-12-06), so result
-- totals and ordering describe the whole public base, never just the rows already downloaded.
-- All user-supplied pieces are validated or whitelisted BEFORE being placed in the query:
--   * free text   -> split into words, each word becomes a quoted phrase with quotes/backslashes removed
--   * severities  -> fixed vocabulary
--   * weaknesses  -> must be names from domain/taxonomy.lua
--   * programs    -> handle charset [a-z0-9._-]
--   * bounty      -> integers within bounds
local Taxonomy = require("pwnreader/domain/taxonomy")

local Query = {}

Query.SEVERITIES = { "critical", "high", "medium", "low", "none" }
local SEVERITY_SET = { critical = true, high = true, medium = true, low = true, none = true }

Query.SORTS = {
    newest = { field = "disclosed_at", direction = "DESC", label = "Newest first" },
    oldest = { field = "disclosed_at", direction = "ASC", label = "Oldest first" },
    bounty = { field = "total_awarded_amount", direction = "DESC", label = "Highest bounty first" },
}
Query.SORT_ORDER = { "newest", "oldest", "bounty" }

Query.MAX_BOUNTY = 100000000
Query.FIRST_YEAR = 2012 -- HackerOne launched in 2012; nothing can be disclosed earlier

function Query.lastYear() return tonumber(os.date("%Y")) + 1 end
local MAX_WORDS, MAX_WORD_LEN, MAX_TEXT_LEN = 8, 64, 200
local MAX_PROGRAMS, MAX_WEAKNESSES = 5, 40

function Query.new()
    return { text = nil, severities = {}, categories = {}, weaknesses = {}, programs = {},
        bounty_min = nil, bounty_max = nil, year = nil, sort = "newest" }
end

local function copyList(t)
    local out = {}
    for i, v in ipairs(t or {}) do out[i] = v end
    return out
end

function Query.copy(spec)
    local c = Query.new()
    c.text, c.bounty_min, c.bounty_max, c.sort = spec.text, spec.bounty_min, spec.bounty_max, spec.sort
    c.year = spec.year
    c.severities, c.categories = copyList(spec.severities), copyList(spec.categories)
    c.weaknesses, c.programs = copyList(spec.weaknesses), copyList(spec.programs)
    return c
end

function Query.validHandle(h)
    return type(h) == "string" and #h <= 64 and h:match("^[a-z0-9][a-z0-9._-]*$") ~= nil
end

-- Split free text into safe words. Drops control chars, quotes and backslashes; bounded.
function Query.textWords(text)
    local words = {}
    if type(text) ~= "string" then return words end
    text = text:sub(1, MAX_TEXT_LEN):gsub("[%c\"\\]", " ")
    for w in text:gmatch("%S+") do
        w = w:sub(1, MAX_WORD_LEN)
        if w:match("[%w\128-\255]") then -- needs at least one letter/digit/non-ASCII byte
            words[#words + 1] = w
            if #words >= MAX_WORDS then break end
        end
    end
    return words
end

-- Effective weakness list = explicit weaknesses plus those implied by selected categories.
function Query.effectiveWeaknesses(spec)
    local seen, out = {}, {}
    local function add(name)
        if Taxonomy.weakness_set[name] and not seen[name] then
            seen[name] = true
            out[#out + 1] = name
        end
    end
    for _, id in ipairs(spec.categories or {}) do
        local cat = Taxonomy.category_by_id[id]
        if cat then for _, n in ipairs(cat.weaknesses) do add(n) end end
    end
    for _, n in ipairs(spec.weaknesses or {}) do add(n) end
    return out
end

-- Returns true, or false + reason. Never throws.
function Query.validate(spec)
    if type(spec) ~= "table" then return false, "spec must be a table" end
    if not Query.SORTS[spec.sort or "newest"] then return false, "unknown sort" end
    for _, s in ipairs(spec.severities or {}) do
        if not SEVERITY_SET[s] then return false, "unknown severity" end
    end
    for _, id in ipairs(spec.categories or {}) do
        if not Taxonomy.category_by_id[id] then return false, "unknown category" end
    end
    for _, n in ipairs(spec.weaknesses or {}) do
        if not Taxonomy.weakness_set[n] then return false, "unknown weakness" end
    end
    if #Query.effectiveWeaknesses(spec) > MAX_WEAKNESSES then return false, "too many weaknesses" end
    if #(spec.programs or {}) > MAX_PROGRAMS then return false, "too many programs" end
    for _, h in ipairs(spec.programs or {}) do
        if not Query.validHandle(h) then return false, "invalid program handle" end
    end
    for _, k in ipairs({ "bounty_min", "bounty_max" }) do
        local v = spec[k]
        if v ~= nil and (type(v) ~= "number" or v ~= math.floor(v) or v < 0 or v > Query.MAX_BOUNTY) then
            return false, "invalid " .. k
        end
    end
    if spec.year ~= nil and (type(spec.year) ~= "number" or spec.year ~= math.floor(spec.year)
        or spec.year < Query.FIRST_YEAR or spec.year > Query.lastYear()) then
        return false, "invalid year"
    end
    if spec.bounty_min and spec.bounty_max and spec.bounty_min > spec.bounty_max then
        return false, "bounty minimum is above maximum"
    end
    return true
end

local function quoted(s) return '"' .. s .. '"' end

local function orGroup(field, values)
    local parts = {}
    for _, v in ipairs(values) do parts[#parts + 1] = quoted(v) end
    return field .. ":(" .. table.concat(parts, " OR ") .. ")"
end

-- Lucene query string. `disclosed:true` is always present: it limits results to publicly
-- disclosed reports without the `substate: resolved` restriction that hid informative/duplicate ones.
function Query.toLucene(spec)
    local ok, why = Query.validate(spec)
    if not ok then return nil, why end
    local clauses = { "disclosed:true" }
    for _, w in ipairs(Query.textWords(spec.text)) do clauses[#clauses + 1] = quoted(w) end
    if #(spec.severities or {}) > 0 then
        local sev = {}
        for _, s in ipairs(spec.severities) do sev[#sev + 1] = s end
        clauses[#clauses + 1] = "severity_rating:(" .. table.concat(sev, " OR ") .. ")"
    end
    local weaknesses = Query.effectiveWeaknesses(spec)
    if #weaknesses > 0 then clauses[#clauses + 1] = orGroup("cwe", weaknesses) end
    if #(spec.programs or {}) > 0 then clauses[#clauses + 1] = orGroup("team_handle", spec.programs) end
    if spec.bounty_min or spec.bounty_max then
        clauses[#clauses + 1] = string.format("total_awarded_amount:[%d TO %s]",
            spec.bounty_min or 0, spec.bounty_max and string.format("%d", spec.bounty_max) or "*")
    end
    if spec.year then
        clauses[#clauses + 1] = string.format("disclosed_at:[%04d-01-01 TO %04d-12-31]", spec.year, spec.year)
    end
    return table.concat(clauses, " AND ")
end

function Query.sortOf(spec)
    return Query.SORTS[spec.sort or "newest"]
end

function Query.hasFilters(spec)
    return (spec.text and #Query.textWords(spec.text) > 0) or #(spec.severities or {}) > 0
        or #(spec.categories or {}) > 0 or #(spec.weaknesses or {}) > 0 or #(spec.programs or {}) > 0
        or spec.bounty_min ~= nil or spec.bounty_max ~= nil or spec.year ~= nil
end

local function money(n) return "$" .. (string.format("%d", n):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")) end
Query.money = money

function Query.bountyLabel(spec)
    local lo, hi = spec.bounty_min, spec.bounty_max
    if not lo and not hi then return nil end
    if lo and hi then return money(lo) .. " - " .. money(hi) end
    if lo then return (lo <= 1) and "any bounty" or (money(lo) .. "+") end
    return "up to " .. money(hi)
end

-- Short human summary of active filters (one line per concern), for headers.
function Query.describe(spec)
    local parts = {}
    local words = Query.textWords(spec.text)
    if #words > 0 then parts[#parts + 1] = '"' .. table.concat(words, " ") .. '"' end
    if #(spec.severities or {}) > 0 then
        local up = {}
        for _, s in ipairs(spec.severities) do up[#up + 1] = s:upper() end
        parts[#parts + 1] = table.concat(up, "/")
    end
    for _, id in ipairs(spec.categories or {}) do
        parts[#parts + 1] = Taxonomy.category_by_id[id] and Taxonomy.category_by_id[id].label or nil
    end
    if #(spec.weaknesses or {}) > 0 then
        parts[#parts + 1] = (#spec.weaknesses == 1) and spec.weaknesses[1]
            or (#spec.weaknesses .. " weaknesses")
    end
    if #(spec.programs or {}) > 0 then parts[#parts + 1] = "program: " .. table.concat(spec.programs, ", ") end
    local b = Query.bountyLabel(spec)
    if b then parts[#parts + 1] = b end
    if spec.year then parts[#parts + 1] = tostring(spec.year) end
    local sort = Query.sortOf(spec)
    local summary = (#parts > 0) and table.concat(parts, " · ") or "all disclosed reports"
    return summary, sort.label
end

return Query
