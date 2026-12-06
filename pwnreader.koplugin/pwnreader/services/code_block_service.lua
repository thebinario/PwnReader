-- Smart Code Reader backend: finds the code blocks of a report, keeps the ORIGINAL text of each one
-- (alongside the offline EPUB, as <id>.code.json), builds the display text for the Code Viewer and
-- exports the original to a local file. Pure logic over Storage; the UI lives in ui/code_viewer.lua.
local Errors = require("pwnreader/core/errors")
local Json = require("pwnreader/core/json")
local Storage = require("pwnreader/core/storage")
local CodeBlocks = require("pwnreader/domain/code_blocks")
local Format = require("pwnreader/domain/code_format")
local K = Errors.KIND

local Service = {}
Service.__index = Service

local MAX_SIDECAR_BYTES = 1536 * 1024
local EXTENSIONS = { python = "py", javascript = "js", typescript = "ts", php = "php", go = "go", java = "java",
    cpp = "cpp", c = "c", bash = "sh", powershell = "ps1", sql = "sql", http = "http", json = "json",
    xml = "xml", html = "html", yaml = "yaml", terminal = "txt", text = "txt" }
local LABELS = { cpp = "C++", c = "C", php = "PHP", sql = "SQL", http = "HTTP", json = "JSON", xml = "XML",
    html = "HTML", yaml = "YAML", javascript = "JavaScript", typescript = "TypeScript", powershell = "PowerShell",
    bash = "Bash", python = "Python", go = "Go", java = "Java", terminal = "Terminal", text = "Plain text" }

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
function Service:saveBlocks(report_id, blocks)
    if not Storage.validReportId(report_id) then return nil, Errors.new(K.INVALID_INPUT, "invalid report id") end
    if #blocks == 0 then self.storage:remove(sidecarName(report_id)); return true end
    local slim = {}
    for _, b in ipairs(blocks) do
        slim[#slim + 1] = { index = b.index, lang = b.lang, lang_source = b.lang_source, declared = b.declared,
            text = b.text, first_line = b.first_line, line_count = b.line_count, truncated = b.truncated or nil }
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
                out[#out + 1] = { index = #out + 1, lang = type(b.lang) == "string" and b.lang or "text",
                    lang_source = b.lang_source, declared = b.declared, text = b.text, first_line = tonumber(b.first_line),
                    line_count = tonumber(b.line_count) or 0, truncated = b.truncated }
            end
        end
    end
    return out
end

function Service:removeBlocks(report_id)
    if not Storage.validReportId(report_id) then return nil, Errors.new(K.INVALID_INPUT, "invalid report id") end
    return self.storage:remove(sidecarName(report_id))
end

-- Display text of one block under the current preferences; `original = true` skips every transformation
-- except the terminal-safety substitution and line numbers.
function Service:view(block, opts)
    opts = opts or {}
    local prefs = self.prefs and self.prefs:get() or {}
    local text = block.text
    if not opts.original then
        if block.lang == "json" and prefs.code_json ~= false then text = Format.prettyJson(text) or text
        elseif block.lang == "http" and prefs.code_http ~= false then text = (Format.http(text, prefs.code_json ~= false)) end
    end
    local rendered = Format.render(text, { numbers = prefs.code_numbers ~= false, wrap = prefs.code_wrap ~= false,
        width = opts.width or 36 })
    local pretty = (not opts.original) and text ~= block.text
    return rendered.text, { lines = rendered.original_lines, reformatted = pretty }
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
