-- Shared UI helpers built only on KOReader's native widgets.
local UIManager = require("ui/uimanager")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local NetworkMgr = require("ui/network/manager")
local Errors = require("pwnreader/core/errors")
local _ = require("gettext")

local Common = {}

function Common.toast(text, timeout)
    UIManager:show(InfoMessage:new{ text = text, timeout = timeout or 3 })
end

function Common.showError(err)
    UIManager:show(InfoMessage:new{ text = Errors.describe(err), timeout = 6 })
end

-- Run `fn` once the device is online. The Wi-Fi prompt is KOReader's own.
function Common.whenOnline(fn)
    if NetworkMgr:isConnected() then
        fn()
    else
        NetworkMgr:runWhenOnline(function() UIManager:nextTick(fn) end)
    end
end

-- Show a "busy" message, run the blocking `fn`, then deliver its (value, err) to `done`.
-- Requests have timeouts but are not cancellable (documented limitation).
function Common.busy(text, fn, done)
    local info = InfoMessage:new{ text = text }
    UIManager:show(info)
    UIManager:forceRePaint()
    local ok, value, err = pcall(fn)
    UIManager:close(info)
    if not ok then
        done(nil, Errors.new(Errors.KIND.INVALID_RESPONSE, "unexpected error: " .. tostring(value)))
    else
        done(value, err)
    end
end

function Common.severityTag(sev)
    local tags = { critical = "CRIT", high = "HIGH", medium = "MED", low = "LOW", none = "INFO" }
    return sev and tags[sev] and ("[" .. tags[sev] .. "] ") or ""
end

-- Set by the full-screen shell while it is open, so it closes before a book replaces the screen.
Common.before_book = nil
-- Set by the shell with it: rebuilds the screen the user came from (same tab, filters, loaded rows and page).
Common.resume = nil
-- Consumed by PwnReader:onCloseDocument: when the report is closed, the shell comes back where the user left it.
Common.pending_return = nil

function Common.openBook(plugin, path, before_open)
    -- Only when the shell was open and no other book is being read (switching documents would put the shell on top of it).
    Common.pending_return = (Common.before_book and Common.resume and not (plugin.ui and plugin.ui.document)) and Common.resume or nil
    if Common.before_book then Common.before_book() end
    if before_open then before_open() end
    local ReaderUI = require("apps/reader/readerui")
    if plugin.ui and plugin.ui.document then
        plugin.ui:switchDocument(path)
    else
        ReaderUI:showReader(path)
    end
end

-- Single-field text prompt. `on_ok(text)` receives the raw input (possibly empty).
-- opts: { title, description, input, hint, input_type, on_ok }
function Common.prompt(opts)
    local dialog
    dialog = InputDialog:new{
        title = opts.title,
        description = opts.description,
        input = opts.input or "",
        input_hint = opts.hint,
        input_type = opts.input_type,
        buttons = { {
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = _("OK"), is_enter_default = true, callback = function()
                local text = dialog:getInputText()
                UIManager:close(dialog)
                opts.on_ok(text or "")
            end },
        } },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function Common.formatInt(n)
    return (string.format("%d", n):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end

return Common
