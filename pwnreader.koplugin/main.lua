local WidgetContainer = require("ui/widget/container/widgetcontainer")
local UIManager = require("ui/uimanager")
local InfoMessage = require("ui/widget/infomessage")
local Notification = require("ui/widget/notification")
local Config = require("pwnreader/config")
local Query = require("pwnreader/domain/query")
local Taxonomy = require("pwnreader/domain/taxonomy")
local _ = require("gettext")

local PwnReader = WidgetContainer:extend{
    name = "pwnreader",
    is_doc_only = false,
}

-- Gesture/shortcut action (Settings > Taps and gestures > Reader): leave the report and return to the list.
function PwnReader:onDispatcherRegisterActions()
    local ok, Dispatcher = pcall(require, "dispatcher")
    if ok and Dispatcher.registerAction then
        Dispatcher:registerAction("pwnreader_back_to_list", {
            category = "none", event = "PwnReaderBackToList", title = _("PwnReader: back to report list"), reader = true })
    end
end

function PwnReader:onPwnReaderBackToList()
    return require("pwnreader/ui/back").go(self.ui, self)
end

function PwnReader:init()
    local App = require("pwnreader/app")
    App.setPluginDir(self.path)
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
    -- Once per KOReader process: migrate data, confirm a finished update, optional silent check.
    local message = App.startup()
    if message then
        UIManager:scheduleIn(2, function() Notification:notify(message) end)
    end
    UIManager:scheduleIn(15, function()
        local ok, text = pcall(function() return require("pwnreader/ui/update").backgroundCheck() end)
        if ok and text then Notification:notify(text) end
    end)
end

-- After an update/rollback the new files are on disk but the old code is still running. Loading more
-- modules could mix versions, so every action asks for a restart until KOReader is restarted.
local function guarded(fn)
    return function(...)
        if require("pwnreader/app").restart_pending then
            UIManager:show(InfoMessage:new{ text = _("PwnReader was updated. Restart KOReader to use it.") })
            return
        end
        return fn(...)
    end
end

local function guardAll(items)
    for _i, item in ipairs(items) do
        if item.callback then item.callback = guarded(item.callback) end
        if item.sub_item_table then guardAll(item.sub_item_table) end
    end
    return items
end

-- Smart Code Reader switches (preferences.json, outside the plugin folder).
local function codeSetting(text, key)
    return {
        text = text,
        keep_menu_open = true,
        checked_func = function() return require("pwnreader/app").get().prefs:get()[key] end,
        callback = function()
            local ok, err = require("pwnreader/app").get().prefs:toggle(key)
            if not ok then require("pwnreader/ui/common").showError(err) end
        end,
    }
end

local function settingItem(text, key)
    return {
        text = text,
        keep_menu_open = true,
        checked_func = function() return require("pwnreader/app").updater().state:settings()[key] end,
        callback = function()
            local up = require("pwnreader/app").updater()
            local ok, err = up.state:setSetting(key, not up.state:settings()[key])
            if not ok then require("pwnreader/ui/common").showError(err) end
        end,
    }
end

-- Back to the list: when a report opened from the PwnReader screen is closed, bring the same screen back (same tab,
-- filters, loaded rows and page). KOReader shows its file manager after the reader closes, so wait for it; the
-- file manager has its own PwnReader instance (the reader's is being destroyed).
function PwnReader:onCloseDocument()
    local Common = require("pwnreader/ui/common")
    local resume = Common.pending_return
    Common.pending_return = nil
    if not resume then return end
    local tries = 0
    local function attempt()
        tries = tries + 1
        local ok, FileManager = pcall(require, "apps/filemanager/filemanager")
        local fm = ok and FileManager.instance
        if fm then
            local ran, err = pcall(resume, fm.pwnreader)
            if not ran then
                require("logger").warn("PwnReader: could not return to the list: " .. tostring(err))
            end
        elseif tries < 12 then
            UIManager:scheduleIn(0.5, attempt)
        end
    end
    UIManager:scheduleIn(0.6, attempt)
end

-- "Automatically mark as read": when the reader reaches the end of a downloaded PwnReader report.
-- Never consumes the event (KOReader's own end-of-document handling still runs).
function PwnReader:onEndOfBook()
    pcall(function()
        local app = require("pwnreader/app").get()
        if not app.prefs:get().auto_mark_read then return end
        local file = self.ui and self.ui.document and self.ui.document.file
        if not file then return end
        for _i, e in ipairs(app.library:list()) do
            if app.library:epubPath(e.id) == file then
                app.personal:markFinished(e, true)
                return
            end
        end
    end)
    return false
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
                text = _("Back to report list"),
                enabled_func = function() return require("pwnreader/ui/back").available(self.ui) end,
                callback = function() self:onPwnReaderBackToList() end,
            },
            {
                text = _("Open PwnReader"),
                keep_menu_open = true,
                callback = function()
                    require("pwnreader/ui/shell").show(self, require("pwnreader/app").get(), { tab = "discover" })
                end,
            },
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
                text = _("Favorites"),
                keep_menu_open = true,
                callback = function()
                    require("pwnreader/ui/personal").show(self, require("pwnreader/app").get(), "favorites")
                end,
            },
            {
                text = _("Reading History"),
                keep_menu_open = true,
                callback = function()
                    require("pwnreader/ui/personal").show(self, require("pwnreader/app").get(), "history")
                end,
            },
            {
                text = _("Settings"),
                sub_item_table = {
                    {
                        text = _("Software Update"),
                        keep_menu_open = true,
                        callback = function() require("pwnreader/ui/update").show(self) end,
                    },
                    settingItem(_("Check for updates on startup"), "check_on_startup"),
                    settingItem(_("Include pre-releases"), "include_prereleases"),
                    settingItem(_("Keep previous version backup"), "keep_backup"),
                    {
                        text = _("Code & Technical Content"),
                        sub_item_table = {
                            codeSetting(_("Smart code formatting in new downloads"), "smart_code"),
                            codeSetting(_("Emphasise keywords and comments (bold/italic)"), "code_highlight"),
                            codeSetting(_("Tidy file:line listings (grep output)"), "code_listing"),
                            codeSetting(_("Show line numbers"), "code_numbers"),
                            codeSetting(_("Wrap long lines"), "code_wrap"),
                            codeSetting(_("Format JSON and XML (view only)"), "code_json"),
                            codeSetting(_("Format HTTP bodies (view only)"), "code_http"),
                        },
                    },
                },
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
    guardAll(menu_items.pwnreader.sub_item_table)
end

return PwnReader
