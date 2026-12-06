-- Finds fenced code blocks in a report's Markdown (the form every HackerOne/GHSA/feed report reaches us in
-- after normalisation) and describes each one. The block text is the ORIGINAL bytes between the fences,
-- never altered: formatting happens later, for display only, in domain/code_format.lua.
local Detector = require("pwnreader/domain/language_detector")

local CodeBlocks = {}

CodeBlocks.MAX_BLOCKS = 200
CodeBlocks.MAX_BLOCK_BYTES = 256 * 1024
CodeBlocks.MAX_TOTAL_BYTES = 1024 * 1024

local function fenceOpen(line)
    local indent, fence, info = line:match("^( *)(```+)%s*([^`]*)$")
    if not fence then indent, fence, info = line:match("^( *)(~~~+)%s*(.*)$") end
    if fence and #indent <= 3 then return fence, info end
end

local function isBlank(l) return l:match("^%s*$") ~= nil end
local function isIndented(l) return l:sub(1, 4) == "    " or l:sub(1, 1) == "\t" end
local function isListLine(l) return l:match("^%s*[%-%*%+]%s") ~= nil or l:match("^%s*%d+[%.%)]%s") ~= nil end

-- Indented (4 spaces / tab) code block starting at lines[i], CommonMark-style but conservative: it must follow
-- a blank line (or the start of the text), and the previous non-blank line must be an unindented non-list line,
-- so list continuations and nested lists are never mistaken for code. Returns next_index, text_lines or nil.
function CodeBlocks.indentedAt(lines, i)
    local l = lines[i]:gsub("\r$", "")
    if isBlank(l) or not isIndented(l) then return nil end
    if i > 1 then
        if not isBlank((lines[i - 1]:gsub("\r$", ""))) then return nil end
        local k = i - 1
        while k >= 1 and isBlank((lines[k]:gsub("\r$", ""))) do k = k - 1 end
        if k >= 1 then
            local prev = lines[k]:gsub("\r$", "")
            if isIndented(prev) or prev:match("^%s") or isListLine(prev) then return nil end
        end
    end
    local j, last = i, i
    local out = {}
    while j <= #lines do
        local cur = lines[j]:gsub("\r$", "")
        if isBlank(cur) then
            j = j + 1
        elseif isIndented(cur) then
            for x = last + 1, j - 1 do out[#out + 1] = "" end
            out[#out + 1] = (cur:gsub("^    ", ""):gsub("^\t", ""))
            last = j
            j = j + 1
        else
            break
        end
    end
    return last + 1, out
end

-- Returns an array of { index, declared, lang, lang_source, text, first_line, line_count, truncated }.
-- first_line is the 1-based line of the first code line inside the report Markdown.
function CodeBlocks.extract(markdown)
    local blocks = {}
    if type(markdown) ~= "string" or markdown == "" then return blocks end
    local total = 0
    local i, n = 1, 0
    local lines = {}
    for l in (markdown .. "\n"):gmatch("(.-)\n") do n = n + 1; lines[n] = l end
    while i <= n and #blocks < CodeBlocks.MAX_BLOCKS and total < CodeBlocks.MAX_TOTAL_BYTES do
        local fence, info = fenceOpen((lines[i]:gsub("\r$", "")))
        if fence then
            local ch, len = fence:sub(1, 1), #fence
            local start = i + 1
            local j = start
            local buf, size, truncated = {}, 0, false
            while j <= n do
                local close = lines[j]:gsub("\r$", ""):match("^ *(" .. (ch == "`" and "`+" or "~+") .. ")%s*$")
                if close and #close >= len then break end
                if size + #lines[j] + 1 > CodeBlocks.MAX_BLOCK_BYTES then truncated = true
                else buf[#buf + 1] = lines[j]; size = size + #lines[j] + 1 end
                j = j + 1
            end
            local text = table.concat(buf, "\n")
            total = total + #text
            local lang, source = Detector.detect(info, text)
            local count = #buf
            blocks[#blocks + 1] = {
                index = #blocks + 1, declared = info ~= "" and info:sub(1, 60) or nil, lang = lang,
                lang_source = source, text = text, first_line = start, line_count = count, truncated = truncated,
            }
            i = j + 1
        else
            local nxt, buf = CodeBlocks.indentedAt(lines, i)
            if nxt then
                local text = table.concat(buf, "\n")
                if #text <= CodeBlocks.MAX_BLOCK_BYTES then
                    total = total + #text
                    local lang, source = Detector.detect(nil, text)
                    blocks[#blocks + 1] = { index = #blocks + 1, lang = lang, lang_source = source, text = text,
                        first_line = i, line_count = #buf, indented = true }
                end
                i = nxt
            else
                i = i + 1
            end
        end
    end
    return blocks
end

return CodeBlocks
