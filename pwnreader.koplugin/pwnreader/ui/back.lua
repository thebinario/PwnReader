-- "Back to report list" while reading a PwnReader report: closes the document and brings the PwnReader screen back
-- (same tab, filters, loaded rows and page when the report was opened from it; a fresh Discover otherwise).
-- Used by the reader menu entry and by a gesture action (Dispatcher "pwnreader_back_to_list").
local Common = require("pwnreader/ui/common")

local Back = {}

-- PwnReader EPUBs live in <data>/pwnreader/<id>.epub (ids are validated by Storage).
function Back.isReportDocument(file)
    return type(file) == "string" and file:match("[/\\]pwnreader[/\\][%w%-_]+%.epub$") ~= nil
end

function Back.available(ui)
    return ui ~= nil and ui.document ~= nil and Back.isReportDocument(ui.document.file)
end

-- ui: the ReaderUI. Returns true when it started closing the document.
function Back.go(ui, plugin)
    if not Back.available(ui) then return false end
    if not Common.pending_return then
        Common.pending_return = function(p)
            return require("pwnreader/ui/shell").show(p or plugin, require("pwnreader/app").get(), { tab = "discover" })
        end
    end
    ui:onHome() -- closes the document (CloseDocument -> PwnReader:onCloseDocument shows the list again)
    return true
end

return Back
