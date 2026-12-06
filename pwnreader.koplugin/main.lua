local WidgetContainer = require("ui/widget/container/widgetcontainer")
local UIManager = require("ui/uimanager")
local InfoMessage = require("ui/widget/infomessage")
local Config = require("pwnreader/config")
local Query = require("pwnreader/domain/query")
local Taxonomy = require("pwnreader/domain/taxonomy")
local _ = require("gettext")

local PwnReader = WidgetContainer:extend{
    name = "pwnreader",
    is_doc_only = false,
}

function PwnReader:init()
    self.ui.menu:registerToMainMenu(self)
end

function PwnReader:openResults(spec, title)
    require("pwnreader/ui/results").show(self, require("pwnreader/app").get(), { spec = spec, title = title })
end

function PwnReader:addToMainMenu(menu_items)
    menu_items.pwnreader = {
        text = _("PwnReader"),
        sorting_hint = "more_tools",
        sub_item_table = {
            {
                text = _("Latest Reports"),
                keep_menu_open = true,
                callback = function() self:openResults(Query.new(), _("Latest Reports")) end,
            },
            {
                text = _("Search Reports"),
                keep_menu_open = true,
                callback = function()
                    local Common = require("pwnreader/ui/common") -- UI modules load lazily
                    Common.prompt{
                        title = _("Search reports"), hint = _("e.g. ssrf metadata"),
                        description = _("Searches all publicly disclosed HackerOne reports. All words must match."),
                        on_ok = function(text)
                            local spec = Query.new()
                            spec.text = text
                            if #Query.textWords(text) == 0 then return end
                            self:openResults(spec, _("Search: ") .. table.concat(Query.textWords(text), " "))
                        end,
                    }
                end,
            },
            {
                text = _("Vulnerability Types"),
                keep_menu_open = true,
                callback = function()
                    local Picker = require("pwnreader/ui/picker")
                    local options = {}
                    for _, c in ipairs(Taxonomy.categories) do options[#options + 1] = { id = c.id, label = c.label } end
                    Picker.single{ title = _("Vulnerability Types"), options = options, on_pick = function(id)
                        local spec = Query.new()
                        spec.categories = { id }
                        self:openResults(spec, Taxonomy.category_by_id[id].label)
                    end }
                end,
            },
            {
                text = _("Top Bounties"),
                keep_menu_open = true,
                callback = function()
                    local spec = Query.new()
                    spec.sort, spec.bounty_min = "bounty", 1
                    self:openResults(spec, _("Top Bounties"))
                end,
            },
            {
                text = _("Reports by Program"),
                keep_menu_open = true,
                callback = function()
                    local Filters = require("pwnreader/ui/filters")
                    local app = require("pwnreader/app").get()
                    local found
                    Filters.askProgram(self, app, nil, function(handle)
                        if not handle then return end
                        local spec = Query.new()
                        spec.programs = { handle }
                        self:openResults(spec, found and found.name or handle)
                    end, function(program) found = program end)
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
