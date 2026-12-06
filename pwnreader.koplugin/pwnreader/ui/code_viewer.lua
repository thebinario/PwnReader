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

-- report = { id, title }; blocks from CodeBlockService; state = { original = bool }
function CodeViewer.open(app, report, blocks, index, state)
    state = state or { original = false }
    local block = blocks[index]
    if not block then return end
    local viewer
    local label = app.code.label(block.lang)
    local text, info = app.code:view(block, { original = state.original })
    local title = string.format("%s · %d/%d · %d %s", label, index, #blocks, block.line_count or info.lines,
        (block.line_count or info.lines) == 1 and _("line") or _("lines"))
    if block.lang_source == "detected" then title = title .. " · " .. _("auto-detected") end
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
    viewer = TextViewer:new{
        title = title,
        text = text,
        text_type = "code",
        buttons_table = { nav, actions },
    }
    UIManager:show(viewer)
end

return CodeViewer
