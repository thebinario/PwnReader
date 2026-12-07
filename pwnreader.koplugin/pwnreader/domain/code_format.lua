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
        elseif not c:match("%s") then -- whitespace outside strings is dropped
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

-- XML/HTML re-indent for display. Only whitespace between tags changes (tags, attributes and text are copied
-- as they are); returns nil unless the markup is balanced, small and shallow, so anything odd is shown as is.
-- HTML void elements (br, img, ...) are handled; raw-text elements (script/style/pre) make it give up.
F.MAX_XML_BYTES = 200 * 1024
local VOID = { br = true, hr = true, img = true, input = true, meta = true, link = true, area = true, base = true,
    col = true, embed = true, param = true, source = true, track = true, wbr = true }
function F.xml(text, indent)
    if type(text) ~= "string" or #text > F.MAX_XML_BYTES or not text:match("^%s*<") then return nil end
    indent = indent or "  "
    local tokens, pos, len = {}, 1, #text
    while pos <= len do
        local lt = text:find("<", pos, true)
        if not lt then
            local tail = text:sub(pos)
            if tail:match("%S") then tokens[#tokens + 1] = { kind = "text", s = (tail:gsub("^%s+", ""):gsub("%s+$", "")) } end
            break
        end
        if lt > pos then
            local between = text:sub(pos, lt - 1)
            if between:match("%S") then tokens[#tokens + 1] = { kind = "text", s = (between:gsub("^%s+", ""):gsub("%s+$", "")) } end
        end
        local e
        if text:sub(lt, lt + 3) == "<!--" then
            local _, ce = text:find("-->", lt + 4, true); if not ce then return nil end
            tokens[#tokens + 1] = { kind = "other", s = text:sub(lt, ce) }; pos = ce + 1
        elseif text:sub(lt, lt + 8) == "<![CDATA[" then
            local _, ce = text:find("]]>", lt + 9, true); if not ce then return nil end
            tokens[#tokens + 1] = { kind = "other", s = text:sub(lt, ce) }; pos = ce + 1
        else
            local j, quote = lt + 1, nil
            while j <= len do
                local c = text:sub(j, j)
                if quote then if c == quote then quote = nil end
                elseif c == '"' or c == "'" then quote = c
                elseif c == ">" then break end
                j = j + 1
            end
            if j > len then return nil end
            e = j
            local tag = text:sub(lt, e)
            local name = tag:match("^</?([%a][%w:%-%.]*)")
            if tag:match("^<[!?]") then tokens[#tokens + 1] = { kind = "other", s = tag }
            elseif not name then return nil
            elseif tag:sub(1, 2) == "</" then tokens[#tokens + 1] = { kind = "close", s = tag, name = name:lower() }
            elseif tag:sub(-2) == "/>" or VOID[name:lower()] then tokens[#tokens + 1] = { kind = "other", s = tag }
            else
                local lname = name:lower()
                if lname == "script" or lname == "style" or lname == "pre" or lname == "textarea" then return nil end
                tokens[#tokens + 1] = { kind = "open", s = tag, name = lname }
            end
            pos = e + 1
        end
        if #tokens > 20000 then return nil end
    end
    local out, stack = {}, {}
    local i = 1
    while i <= #tokens do
        local t = tokens[i]
        local pad = indent:rep(#stack)
        if t.kind == "open" then
            local nxt, nxt2 = tokens[i + 1], tokens[i + 2]
            if nxt and nxt.kind == "text" and nxt2 and nxt2.kind == "close" and nxt2.name == t.name then
                out[#out + 1] = pad .. t.s .. nxt.s .. nxt2.s; i = i + 3
            else
                out[#out + 1] = pad .. t.s
                stack[#stack + 1] = t.name
                if #stack > F.MAX_DEPTH then return nil end
                i = i + 1
            end
        elseif t.kind == "close" then
            if stack[#stack] ~= t.name then return nil end
            stack[#stack] = nil
            out[#out + 1] = indent:rep(#stack) .. t.s; i = i + 1
        else
            out[#out + 1] = pad .. t.s; i = i + 1
        end
    end
    if #stack ~= 0 then return nil end
    return table.concat(out, "\n")
end

-- "file:line   code" listings (grep -n, ripgrep, editor "copy with line numbers"): the location prefix pushes every
-- line right by a different amount, so indentation looks random and lines wrap badly. For display only, the prefix
-- moves into a right-aligned number column, the file name becomes a header when it changes, and the whitespace the
-- prefix added (the smallest indent among the listing lines) is removed. Returns the new text, or nil when the block
-- is not such a listing (needs >= 3 matching lines and >= 70% of the non-empty lines).
--
-- Accepted references: `file:LINE`, `file:LINE:COL`, with the code after whitespace or after a `:` separator (grep -n,
-- compiler/ripgrep `--column` output). A reference WITHOUT code ("lib/A.php:41" alone on a line) counts only when the
-- file has a source-code extension, so `example.com:8080` or `host.org:443` are never taken for one. The number column
-- shows `LINE` or `LINE:COL`.
F.MAX_LISTING_BYTES = 256 * 1024
local CODE_EXT = {}
for e in ([[php py js mjs jsx ts tsx go java kt c h cc cpp cxx hpp cs rb rs swift sh bash zsh ps1 pl pm lua sql html htm
    xml yml yaml json css scss vue erb twig phtml inc jsp asp aspx m mm scala dart ex exs]]):gmatch("%S+") do CODE_EXT[e] = true end

function F.listing(text)
    if type(text) ~= "string" or #text > F.MAX_LISTING_BYTES then return nil end
    local lines, parsed, matching, nonempty = {}, {}, 0, 0
    for l in (text .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = (l:gsub("\r$", "")) end
    if #lines > 1 and lines[#lines] == "" then lines[#lines] = nil end
    local min_ws, max_label = math.huge, 0
    for i, l in ipairs(lines) do
        if l:match("%S") then nonempty = nonempty + 1 end
        local file, ext, num, rest = l:match("^([%w_%./%-%+@]+%.([%w_]+)):(%d+)(.*)$")
        if file and #num <= 7 and (rest == "" or rest:match("^[:%s]")) then
            -- optional column: `:COL` followed by `:`, whitespace or the end of the line
            local col, after = rest:match("^:(%d+)(.*)$")
            if col and #col <= 5 and (after == "" or after:match("^[:%s]")) then rest = after else col = nil end
            local sep, ws, code = rest:match("^(:?)(%s*)(.*)$")
            local ok
            if code ~= "" then ok = (sep ~= "" or #ws > 0) -- code needs a separator so "file:41foo" is not a match
            else ok = CODE_EXT[ext:lower()] == true end    -- a bare reference needs a source-code extension
            if ok then
                parsed[i] = { file = file, label = col and (num .. ":" .. col) or num, ws = ws, code = code }
                matching = matching + 1
                if code ~= "" and #ws < min_ws then min_ws = #ws end
                if #parsed[i].label > max_label then max_label = #parsed[i].label end
            end
        end
    end
    if matching < 3 or matching < 0.7 * nonempty then return nil end
    if min_ws == math.huge then min_ws = 0 end -- only bare references: nothing to de-indent
    local out, current_file = {}, nil
    local pad = (" "):rep(max_label + 2)
    for i, l in ipairs(lines) do
        local p = parsed[i]
        if p then
            if p.file ~= current_file then out[#out + 1] = p.file; current_file = p.file end
            local body = p.code ~= "" and (p.ws:sub(min_ws + 1) .. p.code) or ""
            out[#out + 1] = (string.format("%" .. max_label .. "s", p.label) .. (body ~= "" and "  " .. body or ""))
        else
            out[#out + 1] = l ~= "" and (pad .. l) or ""
        end
    end
    return table.concat(out, "\n")
end

-- Applies `fn` (a formatter taking the payload text and returning new text or nil) to the payload that follows leading
-- notes/comments, keeping the notes byte for byte. Without notes it is simply fn(text).
function F.withPreamble(text, fn)
    local pre, body = require("pwnreader/domain/language_detector").splitPreamble(text)
    if not pre then return fn(text) end
    local out = fn(body)
    if not out then return nil end
    return pre .. out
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
    local segmenter = opts.segmenter
    for idx, line in ipairs(src) do
        line = line:gsub("\t", tab)
        -- Diffs: a wrapped added/removed line keeps its +/- in front of the continuation mark, so a continuation of
        -- a removed line can never be mistaken for context or an addition.
        local wrap_mark = F.WRAP_MARK
        if opts.diff then
            local sign = line:match("^([+-])")
            if sign and not line:match("^%-%-%- ") and not line:match("^%+%+%+ ") then wrap_mark = sign .. F.WRAP_MARK
            else wrap_mark = " " .. F.WRAP_MARK end
        end
        local piece_len = math.max(avail - #wrap_mark, 8)
        local needs_wrap = opts.wrap and #line > avail
        if not segmenter and not needs_wrap then
            rows[#rows + 1] = { n = idx, text = line }
        elseif not segmenter then
            for p, piece in ipairs(chunks(line, piece_len)) do
                rows[#rows + 1] = { n = p == 1 and idx or nil, text = (p > 1 and wrap_mark or "") .. piece }
            end
        else
            -- styled: split the line's segments across rows of at most piece_len characters (first row: avail)
            local cur, count, limit, first = {}, 0, needs_wrap and piece_len or math.huge, true
            local function flush()
                local parts, segs = {}, {}
                if not first then segs[1] = { text = wrap_mark }; parts[1] = wrap_mark end
                for _, s in ipairs(cur) do parts[#parts + 1] = s.text; segs[#segs + 1] = s end
                rows[#rows + 1] = { n = first and idx or nil, text = table.concat(parts), segs = segs }
                cur, count, first, limit = {}, 0, false, piece_len
            end
            for _, seg in ipairs(segmenter(line)) do
                local part = {}
                for ch in seg.text:gmatch(UTF8_CHAR) do
                    if count >= limit then
                        if #part > 0 then cur[#cur + 1] = { text = table.concat(part), cls = seg.cls }; part = {} end
                        flush()
                    end
                    part[#part + 1] = ch
                    count = count + 1
                end
                if #part > 0 then cur[#cur + 1] = { text = table.concat(part), cls = seg.cls } end
            end
            flush()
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
    return { rows = rows, text = table.concat(out, "\n"), original_lines = #src, gutter = gutter }
end

return F
