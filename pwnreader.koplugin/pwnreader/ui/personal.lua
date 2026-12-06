-- Favorites and Reading History lists. Entries carry a metadata snapshot, so both lists work
-- offline; opening a downloaded report goes straight to KOReader's reader, others show details.
local UIManager = require("ui/uimanager")
local Menu = require("ui/widget/menu")
local ButtonDialog = require("ui/widget/buttondialog")
local ConfirmBox = require("ui/widget/confirmbox")
local Device = require("device")
local Screen = Device.screen
local Common = require("pwnreader/ui/common")
local ReportDetails = require("pwnreader/ui/report_details")
local _ = require("gettext")

local PersonalUI = {}

local function label(app, e, with_date)
    local text = Common.severityTag(e.severity) .. (e.title or ("#" .. e.id))
    if e.program then text = text .. " — " .. e.program end
    local marks = {}
    if app.library:isDownloaded(e.id) then marks[#marks + 1] = "✓" end
    if app.personal:isFinished(e.id) then marks[#marks + 1] = _("read") end
    if with_date and e.last_opened then marks[#marks + 1] = os.date("%Y-%m-%d", e.last_opened) end
    return text, table.concat(marks, " ")
end

-- kind: "favorites" | "history"
function PersonalUI.show(plugin, app, kind)
    local title = kind == "favorites" and _("Favorites") or _("Reading History")
    local function entries()
        return kind == "favorites" and app.personal:favorites() or app.personal:history()
    end
    if #entries() == 0 then
        return Common.toast(kind == "favorites"
            and _("No favorites yet. Open a report and tap Favorite.")
            or _("Nothing read yet."), 4)
    end

    local menu
    local function build()
        local items = {}
        if kind == "history" then
            local s = app.personal:stats()
            items[#items + 1] = {
                text = string.format(_("%d reports opened, %d marked read, %d favorites"), s.opened, s.finished, s.favorites),
                dim = true, callback = function() end,
            }
        end
        for _i, e in ipairs(entries()) do
            local text, mandatory = label(app, e, kind == "history")
            items[#items + 1] = {
                text = text, mandatory = mandatory, entry = e,
                callback = function()
                    ReportDetails.show(plugin, app, e, {
                        on_open = function() UIManager:close(menu) end,
                        on_changed = function() menu:switchItemTable(nil, build(), nil) end,
                    })
                end,
            }
        end
        return items
    end

    menu = Menu:new{
        title = title, item_table = build(), is_borderless = true, is_popout = false,
        title_bar_fm_style = true, covers_fullscreen = true,
        width = Screen:getWidth(), height = Screen:getHeight(),
    }
    menu.onMenuHold = function(_self, item)
        if not item or not item.entry then return true end
        local dialog
        local buttons = {}
        if kind == "favorites" then
            buttons[#buttons + 1] = { text = _("Remove from favorites"), callback = function()
                UIManager:close(dialog)
                app.personal:toggleFavorite(item.entry)
                if #entries() == 0 then UIManager:close(menu) else menu:switchItemTable(nil, build(), nil) end
            end }
        else
            buttons[#buttons + 1] = { text = _("Clear history"), callback = function()
                UIManager:close(dialog)
                UIManager:show(ConfirmBox:new{
                    text = _("Clear the reading history? Favorites and downloads are kept."),
                    ok_text = _("Clear"),
                    ok_callback = function() app.personal:clearHistory(); UIManager:close(menu) end,
                })
            end }
        end
        buttons[#buttons + 1] = { text = _("Close"), callback = function() UIManager:close(dialog) end }
        dialog = ButtonDialog:new{ title = item.entry.title or "", buttons = { buttons } }
        UIManager:show(dialog)
        return true
    end
    UIManager:show(menu)
end

return PersonalUI
