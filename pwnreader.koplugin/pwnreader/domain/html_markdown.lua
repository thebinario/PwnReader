-- Untrusted HTML (feed articles) -> Markdown text. Everything unknown is dropped; scripts, styles, frames,
-- forms and embedded objects are removed together with their content. The result is plain Markdown that
-- exporters/markdown.lua then escapes and renders (raw HTML is never passed through).
local M = {}

local SKIP = { script = true, style = true, iframe = true, object = true, embed = true, svg = true, noscript = true,
    form = true, template = true, head = true, title = true, button = true, select = true, textarea = true, math = true,
    canvas = true, audio = true, video = true }
local BLOCK = { p = true, div = true, section = true, article = true, header = true, footer = true, main = true,
    aside = true, nav = true, figure = true, figcaption = true, ul = true, ol = true, table = true, tr = true,
    dl = true, dt = true, dd = true, details = true, summary = true, address = true, fieldset = true }
local VOID = { br = true, hr = true, img = true, input = true, meta = true, link = true, wbr = true, source = true,
    area = true, base = true, col = true, embed = true, param = true, track = true }

local NAMED = { amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " ", ndash = "–", mdash = "—",
    hellip = "…", lsquo = "‘", rsquo = "’", ldquo = "“", rdquo = "”", copy = "©", reg = "®", trade = "™",
    laquo = "«", raquo = "»", middot = "·", bull = "•", rarr = "→", larr = "←", times = "×", deg = "°" }

local function utf8char(cp)
    if cp < 32 and cp ~= 9 and cp ~= 10 then return "" end
    if cp == 0 or cp > 0x10FFFF or (cp >= 0xD800 and cp <= 0xDFFF) or (cp >= 0x7F and cp < 0xA0) then return "" end
    if cp < 0x80 then return string.char(cp) end
    if cp < 0x800 then return string.char(0xC0 + math.floor(cp / 64), 0x80 + cp % 64) end
    if cp < 0x10000 then
        return string.char(0xE0 + math.floor(cp / 4096), 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
    end
    return string.char(0xF0 + math.floor(cp / 262144), 0x80 + math.floor(cp / 4096) % 64,
        0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
end

function M.decodeEntities(s)
    return (s:gsub("&#[xX](%x+);", function(h) return #h <= 6 and utf8char(tonumber(h, 16)) or "" end)
        :gsub("&#(%d+);", function(d) return #d <= 7 and utf8char(tonumber(d)) or "" end)
        :gsub("&(%a+);", function(n) return NAMED[n:lower()] or ("&" .. n .. ";") end))
end

local function attrs(tag)
    local a = {}
    for k, v in tag:gmatch('([%w%-:_]+)%s*=%s*"([^"]*)"') do a[k:lower()] = v end
    for k, v in tag:gmatch("([%w%-:_]+)%s*=%s*'([^']*)'") do a[k:lower()] = a[k:lower()] or v end
    for k, v in tag:gmatch("([%w%-:_]+)=([^%s\"'>]+)") do a[k:lower()] = a[k:lower()] or v end
    return a
end

local function safeUrl(u)
    if type(u) ~= "string" then return nil end
    u = M.decodeEntities(u):gsub("^%s+", ""):gsub("%s+$", "")
    if #u > 2000 or u:find("[%c%s<>\"%(%)%[%]]") then return nil end
    return u:match("^https?://[^/%s]") and u or nil
end

-- max_chars bounds the output (default 200,000).
function M.convert(html, max_chars)
    max_chars = max_chars or 200000
    if type(html) ~= "string" then return "" end
    if #html > 2 * 1024 * 1024 then html = html:sub(1, 2 * 1024 * 1024) end
    local out, n = {}, 0
    local list_stack, link_stack = {}, {}
    local in_pre, skip_name, skip_depth = false, nil, 0
    local pos, len = 1, #html

    local function put(s)
        if s == "" or n >= max_chars then return end
        out[#out + 1] = s
        n = n + #s
    end
    local function newline(count)
        local tail = table.concat(out, "", math.max(1, #out - 3))
        local have = #(tail:match("\n*$") or "")
        if #out == 0 then return end
        if have < count then put(string.rep("\n", count - have)) end
    end
    local function text(raw)
        local t = M.decodeEntities(raw)
        if in_pre then
            put(t)
        else
            t = t:gsub("[%s]+", " ")
            local tail = out[#out] or ""
            if t:sub(1, 1) == " " and (#out == 0 or tail:sub(-1) == "\n" or tail:sub(-1) == " ") then t = t:sub(2) end
            put(t)
        end
    end

    while pos <= len and n < max_chars do
        local lt = html:find("<", pos, true)
        if not lt then
            if not skip_name then text(html:sub(pos)) end
            break
        end
        if lt > pos and not skip_name then text(html:sub(pos, lt - 1)) end
        if html:sub(lt, lt + 3) == "<!--" then
            local e = html:find("-->", lt + 4, true)
            pos = e and e + 3 or len + 1
        elseif html:sub(lt, lt + 8) == "<![CDATA[" then
            local e = html:find("]]>", lt + 9, true)
            if not skip_name then put((html:sub(lt + 9, (e or len + 1) - 1):gsub("[<>]", ""))) end
            pos = e and e + 3 or len + 1
        else
            local gt = html:find(">", lt + 1, true)
            if not gt then break end
            local tag = html:sub(lt + 1, gt - 1)
            pos = gt + 1
            local closing = tag:sub(1, 1) == "/"
            local name = (closing and tag:sub(2) or tag):match("^([%a][%w%-]*)")
            name = name and name:lower()
            if name then
                if skip_name then
                    if name == skip_name then
                        if closing then
                            skip_depth = skip_depth - 1
                            if skip_depth == 0 then skip_name = nil end
                        elseif not tag:match("/%s*$") then
                            skip_depth = skip_depth + 1
                        end
                    end
                elseif SKIP[name] and not closing then
                    if not tag:match("/%s*$") then skip_name, skip_depth = name, 1 end
                elseif closing then
                    if name == "pre" then in_pre = false; newline(1); put("```"); newline(2)
                    elseif name == "code" and not in_pre then put("`")
                    elseif name == "a" then
                        local href = table.remove(link_stack)
                        if href then put("](" .. href .. ")") end
                    elseif name == "strong" or name == "b" then put("**")
                    elseif name == "em" or name == "i" then put("*")
                    elseif name == "ul" or name == "ol" then table.remove(list_stack); newline(2)
                    elseif name == "li" or name:match("^h[1-6]$") or name == "blockquote" or name == "tr" then newline(name == "li" and 1 or 2)
                    elseif name == "td" or name == "th" then put(" | ")
                    elseif BLOCK[name] then newline(2) end
                else
                    local a = attrs(tag)
                    if name == "br" then put("\n")
                    elseif name == "hr" then newline(2); put("---"); newline(2)
                    elseif name == "pre" then newline(2); put("```\n"); in_pre = true
                    elseif name == "code" and not in_pre then put("`")
                    elseif name:match("^h[1-6]$") then newline(2); put(string.rep("#", tonumber(name:sub(2))) .. " ")
                    elseif name == "li" then
                        newline(1)
                        local top = list_stack[#list_stack]
                        local indent = string.rep("  ", math.max(0, #list_stack - 1))
                        if top and top.ordered then top.n = top.n + 1; put(indent .. top.n .. ". ") else put(indent .. "- ") end
                    elseif name == "ul" then list_stack[#list_stack + 1] = { ordered = false, n = 0 }; newline(1)
                    elseif name == "ol" then list_stack[#list_stack + 1] = { ordered = true, n = 0 }; newline(1)
                    elseif name == "blockquote" then newline(2); put("> ")
                    elseif name == "a" then
                        local href = safeUrl(a.href)
                        link_stack[#link_stack + 1] = href or false
                        if href then put("[") end
                    elseif name == "img" then
                        local src = safeUrl(a.src)
                        local alt = M.decodeEntities(a.alt or ""):gsub("[%c%[%]]", " "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
                        if src then put("[image" .. (alt ~= "" and (": " .. alt) or "") .. "](" .. src .. ")") end
                    elseif name == "strong" or name == "b" then put("**")
                    elseif name == "em" or name == "i" then put("*")
                    elseif name == "tr" then newline(1)
                    elseif BLOCK[name] then newline(2) end
                    if VOID[name] and name == "a" then table.remove(link_stack) end
                end
            end
        end
    end
    local result = table.concat(out)
    result = result:gsub("[%z\1-\8\11\12\14-\31\127]", ""):gsub("[ \t]+\n", "\n"):gsub("\n\n\n+", "\n\n")
    result = result:gsub("^%s+", ""):gsub("%s+$", "")
    if #result > max_chars then result = result:sub(1, max_chars) end
    return result
end

return M
