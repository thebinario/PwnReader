-- Report results list: latest feed, keyword search, category/program/bounty views.
-- Backed by HackerOne's server-side search, so counts and ordering describe the WHOLE public
-- base. When the count is capped by HackerOne's 10,000-hit window, the header says so.
local UIManager = require("ui/uimanager")
local Menu = require("ui/widget/menu")
local Device = require("device")
local Screen = Device.screen
local Config = require("pwnreader/config")
local Query = require("pwnreader/domain/query")
local Report = require("pwnreader/domain/report")
local Common = require("pwnreader/ui/common")
local Filters = require("pwnreader/ui/filters")
local ReportDetails = require("pwnreader/ui/report_details")
local _ = require("gettext")

local Results = {}

local function totalLabel(state)
    if state.total == nil then return _("unknown number of results") end
    if state.total_exact then
        return state.total == 1 and _("1 result") or (Common.formatInt(state.total) .. " " .. _("results"))
    end
    return Common.formatInt(state.total) .. "+ " .. _("results (HackerOne search limit)")
end

-- opts: { title = string, spec = domain/query spec }
function Results.show(plugin, app, opts)
    local state = {
        spec = Query.copy(opts.spec), title = opts.title or _("Reports"),
        reports = {}, cursor = nil, total = nil, total_exact = false, menu = nil,
    }
    local max_loaded = Config.HACKERONE.MAX_LOADED

    local buildItems

    local function openFilters()
        Filters.show(plugin, {
            spec = state.spec, app = app,
            on_apply = function(new_spec)
                state.spec = new_spec
                Results._reload(plugin, app, state, buildItems)
            end,
        })
    end

    buildItems = function()
        local summary, sort_label = Query.describe(state.spec)
        local items = {
            {
                text = _("Filters: ") .. summary .. "  |  " .. sort_label .. "  |  " .. totalLabel(state),
                mandatory = _("change"),
                callback = openFilters,
            },
        }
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
                        on_changed = function() Results._refresh(state, buildItems) end,
                    })
                end,
            }
        end
        if #state.reports == 0 then
            items[#items + 1] = { text = _("No reports match these filters. Tap the first row to change them."),
                select_enabled = false }
        elseif state.cursor and #state.reports < max_loaded then
            local of = state.total and (" " .. _("of") .. " " .. Common.formatInt(state.total)
                .. (state.total_exact and "" or "+")) or ""
            items[#items + 1] = {
                text = _("Load more…") .. " (" .. #state.reports .. of .. ")",
                bold = true,
                callback = function() Results._loadMore(plugin, app, state, buildItems) end,
            }
        elseif state.cursor then
            items[#items + 1] = { select_enabled = false, text = string.format(
                _("Showing the first %d results. Narrow the filters to see others."), #state.reports) }
        elseif state.total == nil or not state.total_exact or state.total > #state.reports then
            -- The server reported no further pages although more results exist: say so, never imply completeness.
            local of = state.total and (Common.formatInt(state.total) .. (state.total_exact and "" or "+")) or "?"
            items[#items + 1] = { select_enabled = false, text = string.format(
                _("Showing %d of %s matching reports. HackerOne's public search returns at most %d results per search; narrow the filters (keywords, severity, program, year…) to reach the others."),
                #state.reports, of, Config.HACKERONE.PUBLIC_WINDOW) }
        end
        return items
    end

    Common.whenOnline(function()
        Common.busy(_("Loading reports…"), function()
            return app.service:search(state.spec, nil)
        end, function(page, err)
            if not page then return Common.showError(err) end
            state.reports, state.cursor = page.reports, page.next_cursor
            state.total, state.total_exact = page.total, page.total_exact
            state.menu = Menu:new{
                title = state.title,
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

function Results._refresh(state, buildItems)
    if state.menu then state.menu:switchItemTable(nil, buildItems(), nil) end
end

-- Re-run page 1 with the (changed) spec. On failure the previous results stay visible.
function Results._reload(plugin, app, state, buildItems)
    Common.whenOnline(function()
        Common.busy(_("Searching…"), function()
            return app.service:search(state.spec, nil)
        end, function(page, err)
            if not page then return Common.showError(err) end
            state.reports, state.cursor = page.reports, page.next_cursor
            state.total, state.total_exact = page.total, page.total_exact
            if state.menu then state.menu:switchItemTable(nil, buildItems(), nil) end
        end)
    end)
end

function Results._loadMore(plugin, app, state, buildItems)
    -- +1 skips the header row; the first new report lands right after the old last one.
    local first_new = #state.reports + 2
    Common.whenOnline(function()
        Common.busy(_("Loading more reports…"), function()
            return app.service:search(state.spec, state.cursor)
        end, function(page, err)
            if not page then return Common.showError(err) end
            local seen = {}
            for _, r in ipairs(state.reports) do seen[r.id] = true end
            for _, r in ipairs(page.reports) do
                if not seen[r.id] then state.reports[#state.reports + 1] = r end
            end
            state.cursor = page.next_cursor
            state.total, state.total_exact = page.total or state.total, page.total_exact
            if state.menu then state.menu:switchItemTable(nil, buildItems(), first_new) end
        end)
    end)
end

return Results
