-- "Latest Reports": paginated list backed by HackerOne's public Hacktivity feed.
local UIManager = require("ui/uimanager")
local Menu = require("ui/widget/menu")
local Device = require("device")
local Screen = Device.screen
local Report = require("pwnreader/domain/report")
local Common = require("pwnreader/ui/common")
local ReportDetails = require("pwnreader/ui/report_details")
local _ = require("gettext")

local ReportsUI = {}

-- Bound memory: stop offering "Load more" after this many rows are held.
local MAX_LOADED = 500

function ReportsUI.show(plugin, app)
    local state = { reports = {}, cursor = nil, total = nil, menu = nil }

    local function buildItems()
        local items = {}
        for _, r in ipairs(state.reports) do
            local mandatory = {}
            if app.library:isDownloaded(r.id) then mandatory[#mandatory + 1] = "✓" end
            local bounty = Report.formatBounty(r)
            if bounty then mandatory[#mandatory + 1] = bounty end
            local label = Common.severityTag(r.severity) .. r.title
            local prog = r.program or r.program_handle
            if prog then label = label .. " — " .. prog end
            items[#items + 1] = {
                text = label,
                mandatory = table.concat(mandatory, " "),
                callback = function()
                    ReportDetails.show(plugin, app, r, {
                        on_open = function() if state.menu then UIManager:close(state.menu) end end,
                        on_changed = function() ReportsUI._refresh(state, buildItems) end,
                    })
                end,
            }
        end
        if state.cursor and #state.reports < MAX_LOADED then
            items[#items + 1] = {
                text = _("Load more…"),
                bold = true,
                callback = function() ReportsUI._loadMore(state, app, buildItems) end,
            }
        end
        return items
    end

    Common.whenOnline(function()
        Common.busy(_("Loading latest reports…"), function()
            return app.service:latest(nil)
        end, function(page, err)
            if not page then return Common.showError(err) end
            state.reports, state.cursor, state.total = page.reports, page.next_cursor, page.total
            state.menu = Menu:new{
                title = _("Latest Reports"),
                item_table = buildItems(),
                is_borderless = true,
                is_popout = false,
                title_bar_fm_style = true,
                covers_fullscreen = true,
                width = Screen:getWidth(),
                height = Screen:getHeight(),
            }
            UIManager:show(state.menu)
        end)
    end)
end

function ReportsUI._refresh(state, buildItems)
    if state.menu then state.menu:switchItemTable(nil, buildItems(), nil) end
end

function ReportsUI._loadMore(state, app, buildItems)
    local first_new = #state.reports + 1
    Common.whenOnline(function()
        Common.busy(_("Loading more reports…"), function()
            return app.service:latest(state.cursor)
        end, function(page, err)
            if not page then return Common.showError(err) end
            local seen = {}
            for _, r in ipairs(state.reports) do seen[r.id] = true end
            for _, r in ipairs(page.reports) do
                if not seen[r.id] then state.reports[#state.reports + 1] = r end
            end
            state.cursor = page.next_cursor
            if state.menu then
                state.menu:switchItemTable(nil, buildItems(), first_new)
            end
        end)
    end)
end

return ReportsUI
