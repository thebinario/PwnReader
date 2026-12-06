-- Markdown -> sanitized XHTML fragment (subset sufficient for HackerOne reports).
--
-- Security model: the input is untrusted. Raw HTML in the input is NEVER passed through; every
-- `<`, `>` and `&` is escaped. The only tags in the output are ones this module emits itself,
-- and the only URL schemes allowed in href are http and https. No scripts, no event handlers,
-- no remote resource loading (images become links).
local M = {}

local function escape(s)
    return (s:gsub("[&<>\"]", { ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;", ['"'] = "&quot;" }))
end
M.escape = escape

local function safeUrl(url)
    if type(url) ~= "string" or #url > 2000 or url:find("[%c%s<>\"]") then return nil end
    if url:match("^https?://[^/%s]") then return url end
    return nil
end
M.safeUrl = safeUrl

local P1, P2 = "\1", "\2"

local function inline(text, allow_links)
    local stash = {}
    local function hold(html)
        stash[#stash + 1] = html
        return P1 .. #stash .. P2
    end

    text = text:gsub("[\1\2]", "")

    -- 1. code spans (double then single backtick delimiters)
    text = text:gsub("``(.-)``", function(c) return hold("<code>" .. escape(c) .. "</code>") end)
    text = text:gsub("`([^`\n]+)`", function(c) return hold("<code>" .. escape(c) .. "</code>") end)

    if allow_links then
        -- 2. images: never fetched; rendered as a labelled link
        text = text:gsub("!%[([^%]]*)%]%(([^%s%)]+)[^%)]*%)", function(alt, url)
            local label = "[image" .. (alt ~= "" and (": " .. alt) or "") .. "]"
            local u = safeUrl(url)
            if u then
                return hold('<a href="' .. escape(u) .. '">' .. escape(label) .. "</a>")
            end
            return hold(escape(label))
        end)
        -- 3. links
        text = text:gsub("%[([^%]]+)%]%(([^%s%)]+)[^%)]*%)", function(label, url)
            local u = safeUrl(url)
            local inner = inline(label, false)
            if u then return hold('<a href="' .. escape(u) .. '">' .. inner .. "</a>") end
            return hold(inner)
        end)
        -- 4. <https://autolinks>
        text = text:gsub("<(https?://[^%s<>]+)>", function(url)
            local u = safeUrl(url)
            if u then return hold('<a href="' .. escape(u) .. '">' .. escape(u) .. "</a>") end
        end)
        -- 5. bare URLs
        text = text:gsub("(https?://[%w%-%._~:/?#%[%]@!$&'*+,;=%%]+)", function(url)
            local trail = url:match("[%.,;:!%?%)]+$") or ""
            local core = url:sub(1, #url - #trail)
            local u = safeUrl(core)
            if u then return hold('<a href="' .. escape(u) .. '">' .. escape(u) .. "</a>") .. trail end
        end)
    end

    text = escape(text)

    -- emphasis (on escaped text; markers are plain ASCII so escaping does not affect them)
    text = text:gsub("%*%*([^%*\n]+)%*%*", "<strong>%1</strong>")
    text = text:gsub("__([^_\n]+)__", "<strong>%1</strong>")
    text = text:gsub("~~([^~\n]+)~~", "<del>%1</del>")
    text = text:gsub("%*([^%*\n]+)%*", "<em>%1</em>")
    text = (" " .. text .. " "):gsub("(%W)_([^_\n]+)_(%W)", "%1<em>%2</em>%3")
    text = text:sub(2, -2)

    -- restore stashed fragments (may nest one level)
    for _ = 1, 3 do
        local n
        text, n = text:gsub(P1 .. "(%d+)" .. P2, function(i) return stash[tonumber(i)] end)
        if n == 0 then break end
    end
    return text
end
M.inline = function(t) return inline(t, true) end

local function splitRow(line)
    line = line:gsub("^%s*|", ""):gsub("|%s*$", "")
    local cells = {}
    for cell in (line .. "|"):gmatch("(.-)|") do
        cells[#cells + 1] = (cell:gsub("^%s+", ""):gsub("%s+$", ""))
    end
    return cells
end

local function isTableSep(line)
    return line and line:find("%-") and line:match("^%s*|?[%s:|%-]+|?%s*$") and line:find("|", 1, true) ~= nil
end

local function isHr(line)
    local c = line:match("^%s*([%-%*_])")
    if not c then return false end
    local stripped = line:gsub("%s", "")
    return #stripped >= 3 and stripped:match("^[%" .. c .. "]+$") ~= nil
end

local function listMarker(line)
    local indent, marker, rest = line:match("^(%s*)([%-%*%+])%s+(.*)$")
    if marker and not isHr(line) then return #indent, "ul", rest end
    indent, marker, rest = line:match("^(%s*)(%d+)[%.%)]%s+(.*)$")
    if marker then return #indent, "ol", rest end
    return nil
end

local render
local CodeBlocks = require("pwnreader/domain/code_blocks")

-- One code block as XHTML: the classic <pre><code>, or (Smart Code Reader) a language label plus a tagged <pre>.
local function codeHtml(info, code, count)
    if not M._smart_code then return "<pre><code>" .. escape(code) .. "</code></pre>" end
    local lang = require("pwnreader/domain/language_detector").detect(info, code)
    local label = require("pwnreader/services/code_block_service").label(lang)
    return '<p class="codelabel">' .. escape(label:upper()) .. " &#183; " .. count .. (count == 1 and " line" or " lines")
        .. "</p>" .. '<pre class="code lang-' .. lang .. '"><code>' .. escape(code) .. "</code></pre>"
end

local function renderBlocks(lines)
    local out = {}
    local i, n = 1, #lines
    while i <= n do
        local line = lines[i]

        if line:match("^%s*$") then
            i = i + 1

        elseif line:match("^%s*```") or line:match("^%s*~~~") then
            local fence = line:match("^%s*(```+)") or line:match("^%s*(~~~+)")
            local info = line:match("^%s*```+%s*([^`]*)$") or line:match("^%s*~~~+%s*(.*)$") or ""
            local buf = {}
            i = i + 1
            while i <= n and not lines[i]:match("^%s*" .. fence:sub(1, 3)) do
                buf[#buf + 1] = lines[i]
                i = i + 1
            end
            i = i + 1 -- closing fence (or EOF)
            out[#out + 1] = codeHtml(info, table.concat(buf, "\n"), #buf)

        elseif line:match("^    %S") and CodeBlocks.indentedAt(lines, i) then
            local nxt, buf = CodeBlocks.indentedAt(lines, i)
            out[#out + 1] = codeHtml("", table.concat(buf, "\n"), #buf)
            i = nxt

        elseif line:match("^%s*#+%s") then
            local hashes, title = line:match("^%s*(#+)%s+(.-)%s*#*%s*$")
            local level = math.min(#hashes + 1, 6) -- h1 is reserved for the report title
            out[#out + 1] = string.format("<h%d>%s</h%d>", level, inline(title, true), level)
            i = i + 1

        elseif isHr(line) then
            out[#out + 1] = "<hr/>"
            i = i + 1

        elseif line:match("^%s*>") then
            local buf = {}
            while i <= n and lines[i]:match("^%s*>") do
                buf[#buf + 1] = (lines[i]:gsub("^%s*>%s?", ""))
                i = i + 1
            end
            out[#out + 1] = "<blockquote>" .. render(table.concat(buf, "\n")) .. "</blockquote>"

        elseif line:find("|", 1, true) and isTableSep(lines[i + 1]) then
            local head = splitRow(line)
            local rows = {}
            i = i + 2
            while i <= n and lines[i]:find("|", 1, true) and not lines[i]:match("^%s*$") do
                rows[#rows + 1] = splitRow(lines[i])
                i = i + 1
            end
            local t = { "<table><thead><tr>" }
            for _, c in ipairs(head) do t[#t + 1] = "<th>" .. inline(c, true) .. "</th>" end
            t[#t + 1] = "</tr></thead><tbody>"
            for _, r in ipairs(rows) do
                t[#t + 1] = "<tr>"
                for _, c in ipairs(r) do t[#t + 1] = "<td>" .. inline(c, true) .. "</td>" end
                t[#t + 1] = "</tr>"
            end
            t[#t + 1] = "</tbody></table>"
            out[#out + 1] = table.concat(t)

        elseif listMarker(line) then
            local _, kind = listMarker(line)
            local items = {}
            local base_indent = listMarker(line)
            while i <= n do
                local ind, k, rest = listMarker(lines[i])
                if ind and k == kind then
                    items[#items + 1] = { indent = ind, text = rest }
                    i = i + 1
                elseif #items > 0 and lines[i]:match("^%s+%S") and not listMarker(lines[i]) then
                    items[#items].text = items[#items].text .. "\n" .. lines[i]:gsub("^%s+", "")
                    i = i + 1
                else
                    break
                end
            end
            local t = { "<" .. kind .. ">" }
            for _, it in ipairs(items) do
                local depth = math.min(math.floor((it.indent - base_indent) / 2), 4)
                local style = depth > 0 and (' style="margin-left:' .. depth * 1.5 .. 'em"') or ""
                t[#t + 1] = "<li" .. style .. ">" .. (inline(it.text, true):gsub("\n", "<br/>")) .. "</li>"
            end
            t[#t + 1] = "</" .. kind .. ">"
            out[#out + 1] = table.concat(t)

        else
            local buf = {}
            while i <= n and not lines[i]:match("^%s*$")
                and not lines[i]:match("^%s*```") and not lines[i]:match("^%s*~~~")
                and not lines[i]:match("^%s*#+%s") and not lines[i]:match("^%s*>")
                and not isHr(lines[i]) and not listMarker(lines[i])
                and not (lines[i]:find("|", 1, true) and isTableSep(lines[i + 1])) do
                buf[#buf + 1] = (lines[i]:gsub("%s+$", ""))
                i = i + 1
            end
            if #buf == 0 then buf[1] = line; i = i + 1 end
            out[#out + 1] = "<p>" .. (inline(table.concat(buf, "\n"), true):gsub("\n", "<br/>")) .. "</p>"
        end
    end
    return table.concat(out, "\n")
end

render = function(markdown)
    markdown = markdown:gsub("\r\n?", "\n"):gsub("\t", "    ")
    local lines = {}
    for l in (markdown .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = l end
    return renderBlocks(lines)
end

-- Convert Markdown text to an XHTML fragment.
-- opts.smart_code: label fenced blocks with their language and line count and tag <pre> with a class.
-- The code text itself is always the original, escaped; nothing is reformatted.
function M.toHtml(markdown, opts)
    if type(markdown) ~= "string" then return "" end
    local previous = M._smart_code
    M._smart_code = opts and opts.smart_code or false
    local ok, result = pcall(render, markdown)
    M._smart_code = previous
    if not ok then error(result, 0) end
    return result
end

return M
