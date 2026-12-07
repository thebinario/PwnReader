-- Smart Code Reader backend: finds the code blocks of a report, keeps the ORIGINAL text of each one
-- (alongside the offline EPUB, as <id>.code.json), builds the display text for the Code Viewer and
-- exports the original to a local file. Pure logic over Storage; the UI lives in ui/code_viewer.lua.
local Errors = require("pwnreader/core/errors")
local Archive = require("pwnreader/core/archive")
local Detector = require("pwnreader/domain/language_detector")
local Json = require("pwnreader/core/json")
local Storage = require("pwnreader/core/storage")
local CodeBlocks = require("pwnreader/domain/code_blocks")
local Format = require("pwnreader/domain/code_format")
local Highlight = require("pwnreader/domain/syntax_highlight")
local K = Errors.KIND

local Service = {}
Service.__index = Service

local MAX_SIDECAR_BYTES = 1536 * 1024
local EXTENSIONS = { python = "py", javascript = "js", typescript = "ts", php = "php", go = "go", java = "java",
    cpp = "cpp", c = "c", bash = "sh", powershell = "ps1", sql = "sql", http = "http", json = "json",
    xml = "xml", html = "html", yaml = "yaml", terminal = "txt", diff = "diff", text = "txt" }
local LABELS = { cpp = "C++", c = "C", php = "PHP", sql = "SQL", http = "HTTP", json = "JSON", xml = "XML",
    html = "HTML", yaml = "YAML", javascript = "JavaScript", typescript = "TypeScript", powershell = "PowerShell",
    bash = "Bash", python = "Python", go = "Go", java = "Java", terminal = "Terminal", diff = "Diff", text = "Plain text" }

function Service.label(lang) return LABELS[lang] or "Plain text" end
function Service.extension(lang) return EXTENSIONS[lang] or "txt" end

function Service.new(storage, prefs)
    return setmetatable({ storage = storage, prefs = prefs }, Service)
end

local function sidecarName(id) return id .. ".code.json" end

-- Blocks of a report from its Markdown content (nil content -> empty list).
function Service.analyze(markdown)
    return CodeBlocks.extract(markdown)
end

-- Persist the originals so the Code Viewer works offline for downloaded reports. Best effort: a failure
-- never blocks the download (the EPUB still contains the code).
function Service:saveBlocks(report_id, blocks, keep_empty)
    if not Storage.validReportId(report_id) then return nil, Errors.new(K.INVALID_INPUT, "invalid report id") end
    if #blocks == 0 and not keep_empty then self.storage:remove(sidecarName(report_id)); return true end
    local slim = {}
    for _, b in ipairs(blocks) do
        slim[#slim + 1] = { index = b.index, lang = b.lang, lang_source = b.lang_source, declared = b.declared,
            text = b.text, first_line = b.first_line, line_count = b.line_count, truncated = b.truncated or nil,
            recovered = b.recovered or nil }
    end
    local data, err = Json.encode({ version = 1, report_id = report_id, blocks = slim })
    if not data then return nil, err end
    if #data > MAX_SIDECAR_BYTES then return nil, Errors.new(K.TOO_LARGE, "code blocks too large to keep offline") end
    return self.storage:writeAtomic(sidecarName(report_id), data)
end

function Service:loadBlocks(report_id)
    if not Storage.validReportId(report_id) then return nil, Errors.new(K.INVALID_INPUT, "invalid report id") end
    local raw = self.storage:read(sidecarName(report_id), MAX_SIDECAR_BYTES)
    if not raw then return {} end
    local doc = Json.decode(raw)
    local out = {}
    if type(doc) == "table" and type(doc.blocks) == "table" then
        for i, b in ipairs(doc.blocks) do
            if i > CodeBlocks.MAX_BLOCKS then break end
            if type(b) == "table" and type(b.text) == "string" then
                local block = { index = #out + 1, lang = type(b.lang) == "string" and b.lang or "text",
                    lang_source = b.lang_source, declared = b.declared, text = b.text, first_line = tonumber(b.first_line),
                    line_count = tonumber(b.line_count) or 0, truncated = b.truncated, recovered = b.recovered == true or nil }
                -- Offline copies saved by an older version may carry a language the current detector knows better
                -- (a newly supported declared language such as `diff`, improved heuristics): classify again from the
                -- saved declaration and text. The text itself is never touched.
                if not block.recovered then
                    local lang, source = Detector.detect(block.declared, block.text)
                    block.lang, block.lang_source = lang, source
                end
                out[#out + 1] = block
            end
        end
    end
    return out
end

function Service:hasBlocksFile(report_id)
    return Storage.validReportId(report_id) and self.storage:exists(sidecarName(report_id)) or false
end

local EPUB_LIMITS = { max_zip_bytes = 8 * 1024 * 1024, max_entry_bytes = 4 * 1024 * 1024, max_total_bytes = 8 * 1024 * 1024,
    max_entries = 20, max_name = 100 }

local function unescape(s)
    return (s:gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"'):gsub("&amp;", "&"))
end

-- Old downloads: read the code blocks back out of an EPUB that PwnReader itself wrote. The ZIP goes through the
-- same hardened reader as update packages (limits, safe names, CRC); only <pre><code> text from
-- OEBPS/content.xhtml is taken and un-escaped. Not exact in one respect: the Markdown renderer expanded tabs to
-- 4 spaces before the EPUB was written, so tabs cannot be recovered (blocks are flagged `recovered`).
function Service:recoverFromEpub(epub_path)
    local f = type(epub_path) == "string" and io.open(epub_path, "rb")
    if not f then return nil, Errors.new(K.NOT_FOUND, "downloaded file not found") end
    local data = f:read(EPUB_LIMITS.max_zip_bytes + 1)
    f:close()
    if not data or #data > EPUB_LIMITS.max_zip_bytes then return nil, Errors.new(K.TOO_LARGE, "EPUB too large to scan") end
    local entries, err = Archive.parse(data, EPUB_LIMITS)
    if not entries then return nil, err end
    local page
    for _, e in ipairs(entries) do if e.name == "OEBPS/content.xhtml" then page = e end end
    if not page then return nil, Errors.new(K.INVALID_RESPONSE, "not a PwnReader EPUB") end
    local xhtml, rerr = Archive.read(data, page)
    if not xhtml then return nil, rerr end
    local blocks, pos = {}, 1
    while #blocks < CodeBlocks.MAX_BLOCKS do
        local s, e, attrs, body = xhtml:find("<pre([^>]*)><code>(.-)</code></pre>", pos)
        if not s then break end
        pos = e + 1
        local text = unescape(body)
        if #text <= CodeBlocks.MAX_BLOCK_BYTES then
            local declared = attrs:match('lang%-([%w]+)')
            local lang, source = Detector.detect(declared, text)
            local lines = 1
            for _ in text:gmatch("\n") do lines = lines + 1 end
            if text == "" then lines = 0 end
            blocks[#blocks + 1] = { index = #blocks + 1, lang = lang, lang_source = source, text = text,
                line_count = lines, recovered = true }
        end
    end
    return blocks
end

-- Blocks to show for a report: from the loaded content, else the saved originals, else (once) recovered from
-- the existing EPUB of an old download and saved so later opens are instant.
function Service:blocksFor(report, downloaded, epub_path)
    if report.content then return Service.analyze(report.content) end
    if not downloaded then return {} end
    if self:hasBlocksFile(report.id) then return self:loadBlocks(report.id) or {} end
    local blocks = self:recoverFromEpub(epub_path)
    if not blocks then return {} end
    self:saveBlocks(report.id, blocks, true)
    return blocks
end

function Service:removeBlocks(report_id)
    if not Storage.validReportId(report_id) then return nil, Errors.new(K.INVALID_INPUT, "invalid report id") end
    return self.storage:remove(sidecarName(report_id))
end

-- Display text of one block under the current preferences; `original = true` skips every transformation
-- except the terminal-safety substitution and line numbers.
-- The text to display and whether our own line-number column is used: "file:line" listings carry their own numbers.
local function prepare(block, prefs, original)
    local text = block.text
    local numbers = prefs.code_numbers ~= false
    if not original then
        local listing = prefs.code_listing ~= false and Format.listing(text)
        if listing then return listing, false end
        if block.lang == "json" and prefs.code_json ~= false then text = Format.withPreamble(text, Format.prettyJson) or text
        elseif block.lang == "http" and prefs.code_http ~= false then
            text = Format.withPreamble(text, function(body) return (Format.http(body, prefs.code_json ~= false)) end) or text
        elseif (block.lang == "xml" or block.lang == "html") and prefs.code_json ~= false then
            text = Format.withPreamble(text, Format.xml) or text
        end
    end
    return text, numbers
end

function Service:view(block, opts)
    opts = opts or {}
    local prefs = self.prefs and self.prefs:get() or {}
    local text, numbers = prepare(block, prefs, opts.original)
    local rendered = Format.render(text, { numbers = numbers, wrap = prefs.code_wrap ~= false,
        width = opts.width or 38, diff = block.lang == "diff" })
    local pretty = (not opts.original) and text ~= block.text
    return rendered.text, { lines = rendered.original_lines, reformatted = pretty }
end

-- The same view as HTML with monochrome emphasis (bold keywords, grey italic comments) for TextViewer's html
-- mode, or nil when highlighting is off / unsupported for the language (callers then use `view`).
function Service:viewHtml(block, opts)
    opts = opts or {}
    local prefs = self.prefs and self.prefs:get() or {}
    local segmenter = prefs.code_highlight ~= false and Highlight.segmenter(block.lang) or nil
    if not segmenter then return nil end
    local text, numbers = prepare(block, prefs, opts.original)
    local rendered = Format.render(text, { numbers = numbers, wrap = prefs.code_wrap ~= false,
        width = opts.width or 38, segmenter = segmenter, diff = block.lang == "diff" })
    return Highlight.toHtml(rendered.rows, numbers and rendered.gutter or 0)
end

-- Writes the ORIGINAL text to <data>/pwnreader/code-<id>-<n>.<ext>. Names are built from validated parts only.
function Service:export(report_id, block)
    if not Storage.validReportId(report_id) then return nil, Errors.new(K.INVALID_INPUT, "invalid report id") end
    local n = tonumber(block.index)
    if not n or n < 1 or n > CodeBlocks.MAX_BLOCKS or n ~= math.floor(n) then
        return nil, Errors.new(K.INVALID_INPUT, "invalid block number")
    end
    local name = string.format("code-%s-%d.%s", report_id, n, Service.extension(block.lang))
    return self.storage:writeAtomic(name, block.text)
end

return Service
