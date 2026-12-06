-- Code Viewer: one code block at a time in KOReader's native TextViewer (text_type = "code" gives the
-- monospace face; font size and search are in the viewer's own menu). View only: nothing is executed,
-- and the stored original is never modified. "Original / Formatted" switches between the untouched text
-- and the display-formatted one (JSON/HTTP body re-indented, long lines wrapped with "» ").
local UIManager = require("ui/uimanager")
local TextViewer = require("ui/widget/textviewer")
local InfoMessage = require("ui/widget/infomessage")
local Common = require("pwnreader/ui/common")
local _ = require("gettext")

local CodeViewer = {}

local DEFAULT_COLUMNS = 38

-- How many monospace columns fit in the viewer: measure one character of the very face TextViewer uses for
-- text_type "code" ("smallinfont" at the size the user chose in the viewer's own menu, default 16) and divide
-- the text area (TextViewer's default width minus padding/scrollbar) by it. Falls back to a safe default.
function CodeViewer.columns()
    local ok, cols = pcall(function()
        local Font = require("ui/font")
        local Screen = require("device").screen
        local TextWidget = require("ui/widget/textwidget")
        local size = 16
        local settings = rawget(_G, "G_reader_settings")
        local saved = settings and settings:readSetting("textviewer_text_types")
        if type(saved) == "table" and type(saved.code) == "table" and tonumber(saved.code.font_size) then
            size = tonumber(saved.code.font_size)
        end
        local face = Font:getFace("smallinfont", size)
        local tw = TextWidget:new{ text = "M", face = face }
        local char_w = tw:getWidth()
        if tw.free then tw:free() end
        if not char_w or char_w <= 0 then return nil end
        local avail = Screen:getWidth() - Screen:scaleBySize(30) - Screen:scaleBySize(36)
        -- Safety margin: TextViewer's own wrapping must never trigger (it breaks at word boundaries without a
        -- marker, which would look like a new line). Observed in the emulator: the pane holds ~2-3 fewer
        -- columns than width/char_w.
        return math.floor(avail / char_w) - 3
    end)
    if ok and type(cols) == "number" and cols >= 16 and cols <= 200 then return cols end
    return DEFAULT_COLUMNS
end

-- report = { id, title }; blocks from CodeBlockService; state = { original = bool }
function CodeViewer.open(app, report, blocks, index, state)
    state = state or { original = false }
    local block = blocks[index]
    if not block then return end
    local viewer
    local label = app.code.label(block.lang)
    local text, info = app.code:view(block, { original = state.original, width = CodeViewer.columns() })
    local title = string.format("%s · %d/%d · %d %s", label, index, #blocks, block.line_count or info.lines,
        (block.line_count or info.lines) == 1 and _("line") or _("lines"))
    if block.lang_source == "detected" then title = title .. " · " .. _("auto-detected") end
    if block.recovered then title = title .. " · " .. _("recovered") end
    if info.reformatted then title = title .. " · " .. _("formatted view") end
    local function reopen(i, st)
        UIManager:close(viewer)
        CodeViewer.open(app, report, blocks, i, st)
    end
    local nav = {}
    if index > 1 then nav[#nav + 1] = { text = _("‹ Prev"), callback = function() reopen(index - 1, state) end } end
    nav[#nav + 1] = { text = state.original and _("Formatted") or _("Original"),
        callback = function() reopen(index, { original = not state.original }) end }
    if index < #blocks then nav[#nav + 1] = { text = _("Next ›"), callback = function() reopen(index + 1, state) end } end
    local actions = {
        { text = _("Export original"), callback = function()
            local path, err = app.code:export(report.id, block)
            if not path then return Common.showError(err) end
            UIManager:show(InfoMessage:new{ text = string.format(_("Original code saved to:\n%s"), path) })
        end },
        { text = _("Close"), callback = function() UIManager:close(viewer) end },
    }
    local params = { title = title, text = text, text_type = "code", buttons_table = { nav, actions } }
    -- Monochrome emphasis through TextViewer's HTML mode; any failure falls back to the plain text view.
    local html = app.code:viewHtml(block, { original = state.original, width = CodeViewer.columns() })
    if html then
        local ok, w = pcall(TextViewer.new, TextViewer, {
            title = title, text = html, text_format = "html", text_type = "code", buttons_table = { nav, actions } })
        if ok then viewer = w end
    end
    viewer = viewer or TextViewer:new(params)
    UIManager:show(viewer)
end

return CodeViewer
