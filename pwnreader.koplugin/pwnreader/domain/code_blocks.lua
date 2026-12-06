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
            i = i + 1
        end
    end
    return blocks
end

return CodeBlocks
