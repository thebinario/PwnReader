-- "Downloaded Reports": offline library. Works with no network at all.
local UIManager = require("ui/uimanager")
local Menu = require("ui/widget/menu")
local ButtonDialog = require("ui/widget/buttondialog")
local ConfirmBox = require("ui/widget/confirmbox")
local Device = require("device")
local Screen = Device.screen
local Report = require("pwnreader/domain/report")
local Common = require("pwnreader/ui/common")
local _ = require("gettext")

local LibraryUI = {}

function LibraryUI.show(plugin, app)
    local entries = app.library:list()
    if #entries == 0 then
        return Common.toast(_("No downloaded reports yet. Open Latest Reports and download one."), 5)
    end

    local menu
    local function build()
        local items = {}
        for _, e in ipairs(app.library:list()) do
            local label = Common.severityTag(e.severity) .. e.title
            local prog = e.program or e.program_handle
            if prog then label = label .. " — " .. prog end
            items[#items + 1] = {
                text = label,
                mandatory = Report.formatBounty(e) or "",
                entry = e,
                callback = function()
                    if app.personal then app.personal:recordOpened(e) end
                    Common.openBook(plugin, app.library:epubPath(e.id), function() UIManager:close(menu) end)
                end,
            }
        end
        return items
    end

    local function usage()
        local total = 0
        for _i, e in ipairs(app.library:list()) do total = total + (e.size or 0) end
        return string.format("%s (%d, %.1f MB)", _("Downloaded Reports"), #app.library:list(), total / 1024 / 1024)
    end

    menu = Menu:new{
        title = usage(),
        item_table = build(),
        is_borderless = true,
        is_popout = false,
        title_bar_fm_style = true,
        covers_fullscreen = true,
        width = Screen:getWidth(),
        height = Screen:getHeight(),
    }
    menu.onMenuHold = function(self, item)
        if not item or not item.entry then return true end
        local dialog
        dialog = ButtonDialog:new{
            title = item.entry.title,
            buttons = { {
                { text = _("Remove download"), callback = function()
                    UIManager:close(dialog)
                    UIManager:show(ConfirmBox:new{
                        text = _("Remove this downloaded report?"),
                        ok_text = _("Remove"),
                        ok_callback = function()
                            local ok, err = app.service:remove(item.entry.id)
                            if not ok then return Common.showError(err) end
                            if #app.library:list() == 0 then
                                UIManager:close(menu)
                            else
                                menu:switchItemTable(usage(), build(), nil)
                            end
                        end,
                    })
                end },
                { text = _("Close"), callback = function() UIManager:close(dialog) end },
            } },
        }
        UIManager:show(dialog)
        return true
    end
    UIManager:show(menu)
end

return LibraryUI
