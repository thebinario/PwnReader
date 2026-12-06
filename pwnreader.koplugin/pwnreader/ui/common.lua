-- Shared UI helpers built only on KOReader's native widgets.
local UIManager = require("ui/uimanager")
local InfoMessage = require("ui/widget/infomessage")
local NetworkMgr = require("ui/network/manager")
local Errors = require("pwnreader/core/errors")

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

function Common.openBook(plugin, path, before_open)
    if before_open then before_open() end
    local ReaderUI = require("apps/reader/readerui")
    if plugin.ui and plugin.ui.document then
        plugin.ui:switchDocument(path)
    else
        ReaderUI:showReader(path)
    end
end

return Common
