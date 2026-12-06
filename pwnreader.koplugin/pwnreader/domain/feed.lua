-- RSS 2.0 / Atom 1.0 parser (bounded, no external XML library, no entity expansion beyond the standard set).
-- Input is untrusted: sizes are capped and every value is cleaned. Returns { title, entries = { {...} } }.
local HtmlMarkdown = require("pwnreader/domain/html_markdown")
local Errors = require("pwnreader/core/errors")

local Feed = {}

local MONTHS = { jan = 1, feb = 2, mar = 3, apr = 4, may = 5, jun = 6, jul = 7, aug = 8, sep = 9, oct = 10, nov = 11, dec = 12 }

-- RFC 822 ("Wed, 02 Dec 2026 14:30:00 GMT") or ISO 8601 -> ISO 8601 UTC-ish string, or nil.
function Feed.normalizeDate(s)
    if type(s) ~= "string" then return nil end
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    local iso = s:match("^(%d%d%d%d%-%d%d%-%d%d[T ]%d%d:%d%d:%d%d[%.%d]*[Zz+%-%d:]*)$") or s:match("^(%d%d%d%d%-%d%d%-%d%d)$")
    if iso then return iso end
    local d, mon, y, hh, mm, ss = s:match("(%d%d?)%s+(%a%a%a)%a*%s+(%d%d%d%d)%s+(%d%d):(%d%d):?(%d?%d?)")
    mon = mon and MONTHS[mon:lower()]
    if d and mon then
        return string.format("%04d-%02d-%02dT%s:%s:%sZ", tonumber(y), mon, tonumber(d), hh, mm, (ss ~= "" and ss or "00"))
    end
    return nil
end

local function unwrap(raw)
    local cdata = raw:match("^%s*<!%[CDATA%[(.*)%]%]>%s*$")
    if cdata then return cdata, true end
    return HtmlMarkdown.decodeEntities(raw), false
end

-- Text of the first <name ...>...</name> inside `block`.
local function tagText(block, name)
    local pos = 1
    while true do
        local s, e = block:find("<" .. name, pos, true)
        if not s then return nil end
        local nextc = block:sub(e + 1, e + 1)
        if nextc == ">" or nextc == " " or nextc == "/" or nextc == "\t" or nextc == "\n" or nextc == "\r" then
            local gt = block:find(">", e + 1, true)
            if not gt then return nil end
            if block:sub(gt - 1, gt - 1) == "/" then return "", block:sub(s, gt) end
            local close = block:find("</" .. name .. ">", gt + 1, true)
            if not close then return nil end
            return unwrap(block:sub(gt + 1, close - 1)), block:sub(s, gt)
        end
        pos = e + 1
    end
end

local function plain(v, max)
    if type(v) ~= "string" then return nil end
    v = HtmlMarkdown.convert(v, max or 400)
    v = v:gsub("%s+", " ")
    return v ~= "" and v or nil
end

local function atomLink(block)
    local fallback
    for tag in block:gmatch("<link%s[^>]*>") do
        local href = tag:match('href%s*=%s*"([^"]*)"') or tag:match("href%s*=%s*'([^']*)'")
        local rel = tag:match('rel%s*=%s*"([^"]*)"') or "alternate"
        if href then
            href = HtmlMarkdown.decodeEntities(href)
            if rel == "alternate" then return href end
            fallback = fallback or href
        end
    end
    return fallback
end

local function safeLink(u)
    if type(u) ~= "string" then return nil end
    u = u:gsub("^%s+", ""):gsub("%s+$", "")
    if #u > 2000 or u:find("[%c%s<>\"]") then return nil end
    return u:match("^https?://[^/%s]") and u or nil
end

-- opts: { max_entries = 20, max_entry_bytes = 400000, max_content_chars = 150000 }
function Feed.parse(xml, opts)
    opts = opts or {}
    local max_entries = opts.max_entries or 20
    local max_entry_bytes = opts.max_entry_bytes or 400000
    if type(xml) ~= "string" or xml == "" then
        return nil, Errors.new(Errors.KIND.INVALID_RESPONSE, "empty feed")
    end
    local head = xml:sub(1, 4096):lower()
    local atom = head:find("<feed", 1, true) ~= nil
    local rss = head:find("<rss", 1, true) ~= nil or head:find("<rdf:rdf", 1, true) ~= nil
    if not atom and not rss then
        return nil, Errors.new(Errors.KIND.API_CHANGED or Errors.KIND.INVALID_RESPONSE, "response is not an RSS or Atom feed")
    end
    local item_tag = atom and "entry" or "item"
    local entries = {}
    local pos = 1
    local first_item = xml:find("<" .. item_tag, 1, true)
    local channel_title = tagText(first_item and xml:sub(1, first_item - 1) or xml:sub(1, 8192), "title")
    while #entries < max_entries do
        local s, e = xml:find("<" .. item_tag, pos, true)
        if not s then break end
        local c = xml:sub(e + 1, e + 1)
        if c == ">" or c == " " or c == "\n" or c == "\t" or c == "\r" then
            local close = xml:find("</" .. item_tag .. ">", e, true)
            if not close then break end
            local block = xml:sub(s, close + #item_tag + 2)
            pos = close + #item_tag + 3
            if #block <= max_entry_bytes then
                local title = plain((tagText(block, "title")), 300)
                local link = atom and atomLink(block) or (tagText(block, "link"))
                link = safeLink(link)
                local id = (tagText(block, atom and "id" or "guid")) or link
                local published = (tagText(block, atom and "published" or "pubDate")) or (tagText(block, "updated"))
                    or (tagText(block, "dc:date"))
                local summary_html = (tagText(block, atom and "summary" or "description"))
                local content_html = (tagText(block, atom and "content" or "content:encoded"))
                if title and link then
                    entries[#entries + 1] = {
                        title = title, link = link, id = (type(id) == "string" and #id <= 500) and id or link,
                        published = Feed.normalizeDate(published),
                        summary = plain(summary_html and HtmlMarkdown.convert(summary_html, 4000), 1500),
                        content = content_html and HtmlMarkdown.convert(content_html, opts.max_content_chars or 150000) or nil,
                        summary_markdown = summary_html and HtmlMarkdown.convert(summary_html, 6000) or nil,
                    }
                end
            end
        else
            pos = e + 1
        end
    end
    return { title = plain(channel_title, 200), entries = entries }
end

return Feed
