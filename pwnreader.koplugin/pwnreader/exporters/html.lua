-- Renders a normalized report to a sanitized XHTML body.
local Markdown = require("pwnreader/exporters/markdown")
local Report = require("pwnreader/domain/report")

local Html = {}
local esc = Markdown.escape

local function row(label, value)
    if value == nil or value == "" then return nil end
    return "<tr><th>" .. esc(label) .. "</th><td>" .. esc(tostring(value)) .. "</td></tr>"
end

function Html.metadataTable(r)
    local rows = {
        row("Program", r.program or r.program_handle),
        row("Severity", r.severity and r.severity:upper() or nil),
        row("Weakness", r.category),
        row("CWE", r.cwe),
        row("CVE", r.cve_ids and #r.cve_ids > 0 and table.concat(r.cve_ids, ", ") or nil),
        row("Bounty", Report.formatBounty(r)),
        row("Reporter", r.author),
        row("Disclosed", Report.shortDate(r.disclosed_at)),
    }
    local out = {}
    for idx = 1, 8 do -- fixed slots: some entries may be nil
        if rows[idx] then out[#out + 1] = rows[idx] end
    end
    return "<table class=\"meta\">" .. table.concat(out) .. "</table>"
end

-- Returns the XHTML body fragment for the report.
function Html.renderBody(r, opts)
    local p = {}
    p[#p + 1] = "<h1>" .. esc(r.title) .. "</h1>"
    p[#p + 1] = Html.metadataTable(r)
    local url = Markdown.safeUrl(r.url)
    if url then
        p[#p + 1] = '<p>Original: <a href="' .. esc(url) .. '">' .. esc(url) .. "</a></p>"
    end
    if r.summary then
        p[#p + 1] = "<h2>Summary</h2>" .. Markdown.toHtml(r.summary)
    end
    p[#p + 1] = "<h2>Report</h2>"
    if r.content then
        p[#p + 1] = Markdown.toHtml(r.content, opts)
    else
        p[#p + 1] = "<p><em>No public report body is available.</em></p>"
    end
    if r.attachments and #r.attachments > 0 then
        p[#p + 1] = "<h2>Attachments (not downloaded)</h2><ul>"
        for _, a in ipairs(r.attachments) do
            local size = a.size and (" (" .. math.floor(a.size / 1024) .. " KB)") or ""
            p[#p + 1] = "<li>" .. esc(a.name) .. esc(size) .. "</li>"
        end
        p[#p + 1] = "</ul>"
    end
    p[#p + 1] = "<hr/><p><small>Source: HackerOne public disclosure. Saved with PwnReader.</small></p>"
    return table.concat(p, "\n")
end

return Html
