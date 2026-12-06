-- Normalized, provider-independent report model.
-- Absent source fields stay nil; nothing is ever invented or defaulted to a fake value.
local Report = {}

local SEVERITIES = { critical = true, high = true, medium = true, low = true, none = true }
Report.SEVERITY_ORDER = { critical = 5, high = 4, medium = 3, low = 2, none = 1 }

-- Strip control characters (keeps \n and \t) and bound the length. Report text is untrusted.
local function cleanText(v, max)
    if type(v) ~= "string" then return nil end
    v = v:gsub("[%z\1-\8\11\12\14-\31\127]", "")
    if max and #v > max then v = v:sub(1, max) end
    if v == "" then return nil end
    return v
end
Report.cleanText = cleanText

local function oneLine(v, max)
    v = cleanText(v, max)
    return v and (v:gsub("%s+", " ")) or nil
end

local function toNumber(v)
    if type(v) == "number" then return v end
    if type(v) == "string" then return tonumber(v) end
    return nil
end

local function toSeverity(v)
    if type(v) ~= "string" then return nil end
    v = v:lower()
    return SEVERITIES[v] and v or nil
end

local function toId(v)
    if type(v) == "number" then v = string.format("%d", v) end
    if type(v) == "string" and v:match("^%d+$") and #v <= 12 then return v end
    return nil
end

local function cweFrom(name)
    return type(name) == "string" and name:match("CWE%-%d+") or nil
end

-- Build from a HacktivityDocument node (list view). Returns nil if it has no public report.
function Report.fromHacktivityNode(node, provider)
    if type(node) ~= "table" or type(node.report) ~= "table" then return nil end
    local rep = node.report
    local id = toId(rep._id)
    local title = oneLine(rep.title, 300)
    if not id or not title then return nil end
    local team = type(node.team) == "table" and node.team or {}
    local reporter = type(node.reporter) == "table" and node.reporter or {}
    local weakness = oneLine(node.cwe, 200)
    local disclosed = oneLine(rep.disclosed_at, 40) or oneLine(node.disclosed_at, 40)
    return {
        id = id,
        provider = provider or "hackerone",
        title = title,
        url = "https://hackerone.com/reports/" .. id,
        program = oneLine(team.name, 120),
        program_handle = oneLine(team.handle, 120),
        author = oneLine(reporter.username, 80),
        severity = toSeverity(node.severity_rating),
        category = weakness,
        cwe = cweFrom(weakness),
        bounty = toNumber(node.total_awarded_amount),
        currency = oneLine(node.currency, 8),
        disclosed_at = disclosed,
        votes = toNumber(node.votes),
    }
end

local function attachmentsFrom(list)
    local out = {}
    if type(list) ~= "table" then return out end
    for i, a in ipairs(list) do
        if i > 50 then break end
        if type(a) == "table" then
            local name = oneLine(a.file_name, 160)
            if name then
                -- `expiring_url` is deliberately dropped: it is a short-lived signed S3 link.
                out[#out + 1] = { name = name, size = toNumber(a.file_size), type = oneLine(a.type, 80) }
            end
        end
    end
    return out
end

-- Build from the full /reports/<id>.json document.
function Report.fromReportJson(doc, provider)
    if type(doc) ~= "table" then return nil end
    local id = toId(doc.id)
    local title = oneLine(doc.title, 300)
    if not id or not title then return nil end
    local team = type(doc.team) == "table" and doc.team or {}
    local reporter = type(doc.reporter) == "table" and doc.reporter or {}
    local weakness = type(doc.weakness) == "table" and oneLine(doc.weakness.name, 200) or nil
    local sev = type(doc.severity) == "table" and doc.severity or {}

    -- Public team/researcher summaries, when HackerOne exposes their text.
    local summary
    if type(doc.summaries) == "table" then
        for _, s in ipairs(doc.summaries) do
            if type(s) == "table" and type(s.content) == "string" then
                summary = cleanText(s.content, 4000)
                if summary then break end
            end
        end
    end

    local cves = {}
    if type(doc.cve_ids) == "table" then
        for i, c in ipairs(doc.cve_ids) do
            if i > 20 then break end
            if type(c) == "string" and c:match("^CVE%-%d+%-%d+$") then cves[#cves + 1] = c end
        end
    end

    return {
        id = id,
        provider = provider or "hackerone",
        title = title,
        url = "https://hackerone.com/reports/" .. id,
        program = oneLine(team.name, 120), -- may be absent here; the list view carries it
        program_handle = oneLine(team.handle, 120),
        author = oneLine(reporter.username, 80),
        severity = toSeverity(sev.rating) or toSeverity(doc.severity_rating),
        severity_score = toNumber(sev.score),
        category = weakness,
        cwe = cweFrom(weakness),
        bounty = toNumber(doc.bounty_amount),
        currency = nil,
        disclosed_at = oneLine(doc.disclosed_at, 40),
        created_at = oneLine(doc.created_at, 40),
        summary = summary,
        content = (doc.visibility == "full") and cleanText(doc.vulnerability_information, 1024 * 1024) or nil,
        cve_ids = cves,
        attachments = attachmentsFrom(doc.attachments),
        votes = toNumber(doc.vote_count),
    }
end

-- Overlay detail fields onto a list-view report without losing list-only data (currency etc.).
function Report.merge(base, detail)
    local out = {}
    for k, v in pairs(base or {}) do out[k] = v end
    for k, v in pairs(detail or {}) do
        if v ~= nil then out[k] = v end
    end
    return out
end

function Report.shortDate(s)
    return type(s) == "string" and s:match("^(%d%d%d%d%-%d%d%-%d%d)") or nil
end

function Report.formatBounty(r)
    if not r.bounty then return nil end
    local cur = r.currency or "USD"
    local sym = (cur == "USD") and "$" or (cur .. " ")
    local n = string.format("%.0f", r.bounty)
    n = n:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return sym .. n
end

return Report
