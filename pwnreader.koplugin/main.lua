local WidgetContainer = require("ui/widget/container/widgetcontainer")
local UIManager = require("ui/uimanager")
local InfoMessage = require("ui/widget/infomessage")
local Config = require("pwnreader/config")
local _ = require("gettext")

local PwnReader = WidgetContainer:extend{
    name = "pwnreader",
    is_doc_only = false,
}

function PwnReader:init()
    self.ui.menu:registerToMainMenu(self)
end

function PwnReader:addToMainMenu(menu_items)
    menu_items.pwnreader = {
        text = _("PwnReader"),
        sorting_hint = "more_tools",
        sub_item_table = {
            {
                text = _("Latest Reports"),
                keep_menu_open = true,
                callback = function()
                    require("pwnreader/ui/reports").show(self, require("pwnreader/app").get())
                end,
            },
            {
                text = _("Downloaded Reports"),
                keep_menu_open = true,
                callback = function()
                    require("pwnreader/ui/library").show(self, require("pwnreader/app").get())
                end,
            },
            {
                text = _("About"),
                keep_menu_open = true,
                callback = function()
                    UIManager:show(InfoMessage:new{
                        text = string.format("%s %s\n%s\n\n%s", Config.NAME, Config.VERSION, Config.SLOGAN,
                            _("Public HackerOne disclosures, readable offline.")),
                    })
                end,
            },
        },
    }
end

return PwnReader
