-- Display-only formatting of code blocks. Nothing here ever changes the stored original: every function
-- takes the original text and returns a NEW string/list for viewing. Visual line wrapping is always marked
-- ("» " continuation rows, no line number), so it can never be mistaken for a real line break.
local Json = require("pwnreader/core/json")

local F = {}

F.MAX_JSON_BYTES = 512 * 1024
F.MAX_DEPTH = 64
F.WRAP_MARK = "» "

-- Terminal control sequences (ESC...), NULs and other C0/C1 controls are shown as "?", never emitted raw
-- (tabs and newlines are kept). Applies to the VIEW only.
function F.safeText(s)
    s = s:gsub("\r\n?", "\n")
    s = s:gsub("\27%[[%d;?]*[%a]", "?")                    -- ANSI CSI sequences
    s = s:gsub("[%z\1-\8\11\12\14-\31\127]", "?")
    s = s:gsub("\194[\128-\159]", "?")                      -- C1 controls (UTF-8)
    return s
end

-- Re-indent JSON without touching any token: only whitespace outside strings changes, key order, escapes
-- and numbers stay byte for byte. Returns nil when the text is not valid JSON, too big or too deep.
function F.prettyJson(text, indent)
    if type(text) ~= "string" or #text > F.MAX_JSON_BYTES or not text:match("^%s*[%[{]") then return nil end
    if Json.decode(text) == nil then return nil end
    indent = indent or "  "
    local out, n = {}, 0
    local depth, i, len = 0, 1, #text
    local function put(s) n = n + 1; out[n] = s end
    local function nl() put("\n" .. indent:rep(depth)) end
    while i <= len do
        local c = text:sub(i, i)
        if c == '"' then
            local j = i + 1
            while j <= len do
                local d = text:sub(j, j)
                if d == "\\" then j = j + 2 elseif d == '"' then break else j = j + 1 end
            end
            put(text:sub(i, j))
            i = j
        elseif c == "{" or c == "[" then
            local close = c == "{" and "}" or "]"
            local k = text:find("%S", i + 1)
            if k and text:sub(k, k) == close then
                put(c .. close)
                i = k
            else
                depth = depth + 1
                if depth > F.MAX_DEPTH then return nil end
                put(c); nl()
            end
        elseif c == "}" or c == "]" then
            depth = depth - 1
            if depth < 0 then return nil end
            nl(); put(c)
        elseif c == "," then
            put(","); nl()
        elseif c == ":" then
            put(": ")
        elseif c:match("%s") then
            -- dropped outside strings
        else
            put(c)
        end
        i = i + 1
    end
    if depth ~= 0 then return nil end
    return table.concat(out)
end

-- HTTP message: start line, headers (order and values untouched) and body. A JSON body is re-indented
-- for display when `pretty_json`. Returns the display text and parts, or the safe original when it is
-- not an HTTP message.
function F.http(text, pretty_json)
    local head, body = text:match("^(.-)\r?\n\r?\n(.*)$")
    if not head then head, body = text, nil end
    local first = head:match("^[^\r\n]*") or ""
    if not (first:match("^%u+%s+%S+%s+HTTP/[%d%.]+%s*$") or first:match("^HTTP/[%d%.]+%s+%d%d%d")) then
        return text, nil
    end
    local parts = { start = first, headers = head:sub(#first + 1):gsub("^\r?\n", ""), body = body }
    local shown = head
    if body then
        local pretty = pretty_json and F.prettyJson(body) or nil
        shown = head .. "\n\n" .. (pretty or body)
        parts.pretty_body = pretty ~= nil
    end
    return shown, parts
end

local UTF8_CHAR = "[%z\1-\127\194-\244][\128-\191]*"

-- Split a line into chunks of at most `width` characters (UTF-8 aware).
local function chunks(line, width)
    local out, cur, count = {}, {}, 0
    for ch in line:gmatch(UTF8_CHAR) do
        if count >= width then out[#out + 1] = table.concat(cur); cur, count = {}, 0 end
        cur[#cur + 1] = ch
        count = count + 1
    end
    out[#out + 1] = table.concat(cur)
    return out
end
F._chunks = chunks

-- opts: numbers (bool), wrap (bool), width (columns, default 40), tab (spaces per tab, default 4).
-- Returns { rows = { {n = <number of the line in the ORIGINAL text, or nil for continuation rows>, text} },
--           text = single display string, original_lines = N }
function F.render(text, opts)
    opts = opts or {}
    local width = math.max(12, math.min(opts.width or 40, 200))
    local tab = (" "):rep(opts.tab or 4)
    local safe = F.safeText(text)
    local src = {}
    for l in (safe .. "\n"):gmatch("(.-)\n") do src[#src + 1] = l end
    if #src > 1 and src[#src] == "" then src[#src] = nil end -- trailing newline is not an extra line
    local gutter = opts.numbers and (#tostring(#src) + 2) or 0
    local avail = width - gutter
    local rows = {}
    for idx, line in ipairs(src) do
        line = line:gsub("\t", tab)
        local pieces = opts.wrap and #line > avail and chunks(line, math.max(avail - #F.WRAP_MARK, 8)) or { line }
        for p, piece in ipairs(pieces) do
            rows[#rows + 1] = { n = p == 1 and idx or nil, text = (p > 1 and F.WRAP_MARK or "") .. piece }
        end
    end
    local out = {}
    for _, r in ipairs(rows) do
        if opts.numbers then
            out[#out + 1] = (r.n and string.format("%" .. (gutter - 2) .. "d", r.n) or (" "):rep(gutter - 2)) .. "  " .. r.text
        else
            out[#out + 1] = r.text
        end
    end
    return { rows = rows, text = table.concat(out, "\n"), original_lines = #src }
end

return F
