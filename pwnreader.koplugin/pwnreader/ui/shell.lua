-- Minimalist Security Library shell: the full-screen app with four tabs (Discover, Library, Updates,
-- Settings) and fixed bottom navigation. This is the controller: it loads REAL data (HackerOne search,
-- personal library, updater state), builds a screen model with ui/screens/*, and hands it to the Canvas.
-- Sub-screens that already exist (filters editor, report details, offline/favorites/history lists,
-- release notes) are reused unchanged and open on top of the shell.
local UIManager = require("ui/uimanager")
local InfoMessage = require("ui/widget/infomessage")
local Config = require("pwnreader/config")
local Query = require("pwnreader/domain/query")
local Report = require("pwnreader/domain/report")
local Common = require("pwnreader/ui/common")
local Discover = require("pwnreader/ui/screens/discover")
local MyLibrary = require("pwnreader/ui/screens/mylibrary")
local Updates = require("pwnreader/ui/screens/updates")
local Settings = require("pwnreader/ui/screens/settings")
local _ = require("gettext")

local Shell = {}

local SEVERITY_LABEL = { critical = "CRITICAL", high = "HIGH", medium = "MEDIUM", low = "LOW", none = "INFO" }
local PROVIDER_NAME = { hackerone = "HackerOne", ghsa = "GitHub Advisory", projectzero = "Project Zero", portswigger = "PortSwigger" }

local function severityLabel(sev) return SEVERITY_LABEL[sev] or _("UNRATED") end
local function providerName(id) return PROVIDER_NAME[id] or tostring(id or "") end

local function onOff(v) return v and _("On") or _("Off") end

local function batteryText()
    local ok, text = pcall(function()
        local Device = require("device")
        local pd = Device:getPowerDevice()
        local cap = pd and pd:getCapacity()
        return cap and (tostring(cap) .. "%") or nil
    end)
    return ok and text or nil
end

local function formatDate(ts) return os.date("%d %b %Y", ts) end

local function formatSize(bytes)
    if bytes >= 1024 * 1024 then return string.format("%.1f MB", bytes / 1024 / 1024) end
    return string.format("%d KB", math.floor(bytes / 1024 + 0.5))
end

-- opts: { tab = "discover"|"library"|"updates"|"settings", spec = query spec }
function Shell.show(plugin, app, opts)
    opts = opts or {}
    local Canvas = require("pwnreader/ui/canvas")
    local st = {
        tab = opts.tab or "discover",
        disc = { spec = opts.spec or Query.new(), reports = {}, cursor = nil, total = nil, total_exact = false,
            page = 1, chip = "all", loaded = false, error = nil, source = "all", warnings = nil, stale = false },
        canvas = nil,
    }
    local render, loadFirst

    local function ctx()
        return { clock = os.date("%H:%M"), battery = batteryText(), close = _("Close"),
            labels = { discover = _("Discover"), library = _("Library"), updates = _("Updates"), settings = _("Settings") } }
    end

    local function prefs() return app.prefs:get() end

    local function statusOf(r)
        local e = app.personal:entry(r.id)
        if not e then return "unread" end
        if e.finished_at then return "read", formatDate(e.finished_at) end
        return "reading"
    end

    local function visibleReports()
        local out = {}
        for _i, r in ipairs(st.disc.reports) do
            if st.disc.chip == "all" or statusOf(r) == st.disc.chip then out[#out + 1] = r end
        end
        return out
    end

    local function perPage() return Discover.PAGE_ROWS[prefs().density] or 5 end

    local function pageCount(n) return math.max(1, math.ceil(n / perPage())) end

    local function multiSource() return app.sources ~= nil and #app.sources:enabledList() > 1 end

    local function sourceShort(id)
        if id == "all" then return _("All sources") end
        for _i, c in ipairs(Config.SOURCES) do if c.id == id then return c.short end end
        return id
    end

    local function discoverModel()
        local d = st.disc
        local all = visibleReports()
        local pages = pageCount(#all)
        d.page = math.min(math.max(d.page, 1), pages)
        local rows, first = {}, (d.page - 1) * perPage()
        for i = first + 1, math.min(#all, first + perPage()) do
            local r = all[i]
            local s, date = statusOf(r)
            local program = r.program or r.program_handle
            local provider = providerName(r.provider) .. (program and (" · " .. program) or "")
                .. (r.partial and (" · " .. _("excerpt")) or "")
            rows[#rows + 1] = { severity_label = (not r.severity and (r.provider == "projectzero" or r.provider == "portswigger")) and _("RESEARCH") or severityLabel(r.severity), bounty = Report.formatBounty(r),
                title = r.title, provider = provider, status = s, date = date }
        end
        local query_words = table.concat(Query.textWords(d.spec.text), " ")
        local chips = {}
        for _i, c in ipairs({ { "all", _("All") }, { "unread", _("Unread") }, { "reading", _("Reading") }, { "read", _("Read") } }) do
            chips[#chips + 1] = { id = c[1], label = c[2], active = d.chip == c[1] }
        end
        local empty, retry
        if d.error then
            empty, retry = d.error .. " " .. _("Tap to retry."), true
        elseif not d.loaded then
            empty = _("Loading reports…")
        elseif #d.reports == 0 then
            empty = _("No reports match these filters. Tap Filters to change them.")
        elseif #all == 0 then
            empty = _("No loaded report has this status.")
        end
        local left_note
        if d.loaded and not d.error then
            local total = d.total and (Common.formatInt(d.total) .. (d.total_exact and "" or "+")) or "?"
            left_note = string.format(_("%d of %s"), #d.reports, total)
        end
        local right_note = d.chip ~= "all" and _("local filter") or nil
        if d.loaded and not d.error then
            if d.cached then right_note = _("offline copy")
            elseif d.warnings and #d.warnings > 0 then right_note = string.format(_("%d source(s) unavailable"), #d.warnings)
            elseif d.source ~= "all" and d.source ~= "hackerone" and #Query.textWords(d.spec.text) > 0 then right_note = _("keywords: loaded items only") end
        end
        return Discover.build{
            ctx = ctx(), title = query_words ~= "" and (_("Search: ") .. query_words) or _("Discover"),
            filters_label = _("Filters") .. " ›", search_label = _("Search"), chips = chips, rows = rows,
            page = d.page, pages = pages, more = d.cursor ~= nil and d.page == pages and #d.reports < Config.HACKERONE.MAX_LOADED,
            density = prefs().density, show_date = prefs().show_date, empty = empty, retry = retry,
            labels = { reading = _("Reading") }, left_note = left_note,
            right_note = right_note, source_label = multiSource() and (sourceShort(d.source) .. " ›") or nil,
        }
    end

    local function continueEntry()
        for _i, e in ipairs(app.personal:history()) do
            if not e.finished_at and app.library:isDownloaded(e.id) then return e end
        end
    end

    local function progressOf(id)
        local ok, pct = pcall(function()
            local path = app.library:epubPath(id)
            local DocSettings = require("docsettings")
            if not DocSettings:hasSidecarFile(path) then return nil end
            local ds = DocSettings:open(path)
            local v = ds:readSetting("percent_finished")
            ds:close()
            return v
        end)
        if ok and type(pct) == "number" and pct >= 0 and pct <= 1 then return math.floor(pct * 100 + 0.5) end
    end

    local function libraryModel()
        local stats = app.personal:stats()
        local entry = continueEntry()
        local cont
        if entry then
            cont = { line = severityLabel(entry.severity) .. " · " .. providerName(entry.provider):upper(),
                title = entry.title or "", percent = progressOf(entry.id), id = entry.id }
        end
        return MyLibrary.build{
            ctx = ctx(), title = _("My Library"), heading_continue = _("Continue reading"),
            show_progress = prefs().show_progress,
            stats = { { value = stats.finished, label = _("Read"), action = "history" },
                { value = stats.favorites, label = _("Favorites"), action = "favorites" },
                { value = #app.library:list(), label = _("Offline"), action = "offline" } },
            continue = cont, none_text = _("Nothing in progress. Open a downloaded report."),
            rows = { { label = _("Favorites"), action = "favorites" }, { label = _("Offline Library"), action = "offline" },
                { label = _("Reading History"), action = "history" } },
        }
    end

    local function updatesModel()
        local app_module = require("pwnreader/app")
        local up = app_module.updater()
        local UpdateUI = require("pwnreader/ui/update")
        local state = up.state:get()
        local settings = up.state:settings()
        local status_line
        if app_module.restart_pending or state.phase == "restart_pending" then
            status_line = _("Restart KOReader to finish the update")
        elseif state.phase == "confirmed" and state.confirmed_version == Config.VERSION then
            status_line = state.action == "rollback" and ("✓ " .. _("Restored successfully"))
                or ("✓ " .. _("Installed successfully"))
        else
            status_line = UpdateUI.statusText(state)
        end
        local heading = state.status == "current" and _("You're up to date") or UpdateUI.statusText(state)
        local heading_right
        if state.status == "available" and state.latest then
            heading_right = "v" .. state.latest.version .. " · " .. UpdateUI.formatSize(state.latest.size)
        end
        local rows = {}
        local awaiting = app_module.restart_pending or state.phase == "restart_pending"
        if not awaiting and up.update.staged then
            rows[#rows + 1] = { label = _("Install update"), action = "install" }
        elseif not awaiting and state.status == "available" and state.latest and state.latest.installable then
            rows[#rows + 1] = { label = _("Download update"), action = "download" }
        end
        rows[#rows + 1] = { label = _("Release notes"), action = "notes" }
        rows[#rows + 1] = { label = _("Restore previous version"), action = "restore" }
        rows[#rows + 1] = { label = _("Include pre-releases"), value = onOff(settings.include_prereleases),
            action = "setting", arg = "include_prereleases" }
        rows[#rows + 1] = { label = _("Keep previous version backup"), value = onOff(settings.keep_backup),
            action = "setting", arg = "keep_backup" }
        return Updates.build{
            ctx = ctx(), title = _("Software Update"), installed_label = _("INSTALLED VERSION"),
            installed = "v" .. Config.VERSION, status_line = status_line, button = _("Check for updates"),
            heading = heading, heading_right = heading_right, rows = rows,
        }
    end

    local function offlineBytes()
        local total = 0
        for _i, e in ipairs(app.library:list()) do total = total + (e.size or 0) end
        return total
    end

    local function settingsModel()
        local p = prefs()
        local ok, startup = pcall(function() return require("pwnreader/app").updater().state:settings().check_on_startup end)
        return Settings.build{
            ctx = ctx(), title = _("Settings"),
            sections = {
                { title = _("APPEARANCE"), rows = {
                    { label = _("List density"), value = p.density == "compact" and _("Compact") or _("Comfortable"), action = "density" },
                    { label = _("Show reading date"), value = onOff(p.show_date), action = "pref", arg = "show_date" },
                    { label = _("Show reading progress"), value = onOff(p.show_progress), action = "pref", arg = "show_progress" } } },
                { title = _("LIBRARY"), rows = {
                    { label = _("Automatically mark as read"), value = onOff(p.auto_mark_read), action = "pref", arg = "auto_mark_read" },
                    { label = _("Offline storage"), value = formatSize(offlineBytes()), action = "offline" } } },
                { title = _("CONNECTIVITY"), rows = {
                    { label = _("Report providers"), value = app.sources and (#app.sources:enabledList() .. "/" .. #Config.SOURCES) or "HackerOne", action = "providers" },
                    { label = _("Check updates on startup"), value = onOff(ok and startup), action = "startup_check" } } },
                { title = _("ABOUT"), rows = { { label = "PwnReader v" .. Config.VERSION, action = "about" } } },
            },
        }
    end

    render = function()
        if not st.canvas then return end
        local builders = { discover = discoverModel, library = libraryModel, updates = updatesModel, settings = settingsModel }
        local ok, model = pcall(builders[st.tab])
        if not ok then
            Common.toast(_("Could not draw this screen: ") .. tostring(model), 5)
            return
        end
        st.canvas:setModel(model)
        st.canvas:refresh()
    end

    local function close()
        if Common.before_book == st.close_hook then Common.before_book = nil end
        if st.canvas then UIManager:close(st.canvas) end
        st.canvas = nil
    end
    st.close_hook = close

    local function applyPage(page, err)
        local d = st.disc
        if not page then
            d.error = require("pwnreader/core/errors").describe(err)
        else
            d.error, d.loaded = nil, true
            d.reports, d.cursor = page.reports, page.next_cursor
            d.total, d.total_exact = page.total, page.total_exact
            d.warnings, d.cached = page.warnings, page.from_cache
            d.page = 1
        end
    end

    -- One page for the selected source. HackerOne keeps its own server-side search and cursor; GitHub advisories
    -- have a cursor; feeds and "all sources" are one merged first page. Other sources never see HackerOne-only filters.
    local function fetchPage(d, cursor)
        local sources = app.sources
        if not sources then return app.service:search(d.spec, cursor) end
        local enabled = sources:enabledList()
        local src = d.source
        if src ~= "all" and not sources:isEnabled(src) then src, d.source = "all", "all" end
        if src == "all" and #enabled == 1 then src = enabled[1].id end
        if src == "hackerone" then return app.service:search(d.spec, cursor) end
        if src == "all" then
            if cursor then return nil, require("pwnreader/core/errors").new("invalid_input", "no further pages") end
            return sources:fetchAll(d.spec)
        end
        return sources:fetch(src, d.spec, cursor)
    end

    loadFirst = function()
        Common.whenOnline(function()
            Common.busy(_("Loading reports…"), function() return fetchPage(st.disc, nil) end,
                function(page, err)
                    applyPage(page, err)
                    render()
                end)
        end)
    end

    local function loadMore(then_next)
        local d = st.disc
        Common.whenOnline(function()
            Common.busy(_("Loading more reports…"), function() return fetchPage(d, d.cursor) end,
                function(page, err)
                    if not page then return Common.showError(err) end
                    local seen = {}
                    for _i, r in ipairs(d.reports) do seen[r.id] = true end
                    for _i, r in ipairs(page.reports) do if not seen[r.id] then d.reports[#d.reports + 1] = r end end
                    d.cursor = page.next_cursor
                    d.total, d.total_exact = page.total or d.total, page.total_exact
                    if then_next then d.page = d.page + 1 end
                    render()
                end)
        end)
    end

    local function setPref(key)
        local ok, err = app.prefs:toggle(key)
        if not ok then Common.showError(err) end
    end

    local function setUpdaterSetting(key)
        local up = require("pwnreader/app").updater()
        local ok, err = up.state:setSetting(key, not up.state:settings()[key])
        if not ok then Common.showError(err) end
    end

    local function openReport(index)
        local d = st.disc
        local all = visibleReports()
        local r = all[(d.page - 1) * perPage() + index]
        if not r then return end
        require("pwnreader/ui/report_details").show(plugin, app, r, {
            on_open = close, on_changed = render,
        })
    end

    local actions
    actions = {
        tab = function(name)
            st.tab = name
            if name == "discover" and st.disc.stale then
                local d = st.disc
                d.stale, d.loaded, d.reports, d.cursor, d.error, d.chip, d.warnings, d.cached = false, false, {}, nil, nil, "all", nil, nil
                render()
                return loadFirst()
            end
            render()
        end,
        source = function()
            local sources = app.sources
            if not sources then return end
            local dialog
            local rows = {}
            local function pick(id)
                return function()
                    UIManager:close(dialog)
                    local d = st.disc
                    d.source, d.loaded, d.reports, d.cursor, d.error, d.chip, d.warnings, d.cached = id, false, {}, nil, nil, "all", nil, nil
                    render()
                    loadFirst()
                end
            end
            rows[#rows + 1] = { { text = (st.disc.source == "all" and "● " or "○ ") .. _("All sources"), callback = pick("all") } }
            for _i, c in ipairs(sources:enabledList()) do
                rows[#rows + 1] = { { text = (st.disc.source == c.id and "● " or "○ ") .. c.name, callback = pick(c.id) } }
            end
            rows[#rows + 1] = { { text = _("Cancel"), callback = function() UIManager:close(dialog) end } }
            dialog = require("ui/widget/buttondialog"):new{ title = _("Show reports from"), title_align = "center", buttons = rows }
            UIManager:show(dialog)
        end,
        close = close,
        filters = function()
            require("pwnreader/ui/filters").show(plugin, { spec = st.disc.spec, app = app, on_apply = function(spec)
                st.disc.spec, st.disc.loaded, st.disc.reports, st.disc.cursor = spec, false, {}, nil
                st.disc.error, st.disc.chip = nil, "all"
                render()
                loadFirst()
            end })
        end,
        search = function()
            Common.prompt{
                title = _("Search reports"), input = table.concat(Query.textWords(st.disc.spec.text), " "),
                hint = _("e.g. ssrf metadata"),
                description = _("Searches all publicly disclosed HackerOne reports. All words must match. Other filters stay; leave empty to clear the search."),
                on_ok = function(text)
                    local spec = Query.copy(st.disc.spec)
                    spec.text = (#Query.textWords(text) > 0) and text or nil
                    st.disc.spec, st.disc.loaded, st.disc.reports, st.disc.cursor = spec, false, {}, nil
                    st.disc.error, st.disc.chip = nil, "all"
                    render()
                    loadFirst()
                end,
            }
        end,
        chip = function(id) st.disc.chip, st.disc.page = id, 1; render() end,
        prev = function() if st.disc.page > 1 then st.disc.page = st.disc.page - 1; render() end end,
        next = function()
            local d = st.disc
            if d.page < pageCount(#visibleReports()) then d.page = d.page + 1; render()
            elseif d.cursor and #d.reports < Config.HACKERONE.MAX_LOADED then loadMore(true) end
        end,
        reload = function() st.disc.error = nil; render(); loadFirst() end,
        open = openReport,
        history = function() require("pwnreader/ui/personal").show(plugin, app, "history") end,
        favorites = function() require("pwnreader/ui/personal").show(plugin, app, "favorites") end,
        offline = function() require("pwnreader/ui/library").show(plugin, app) end,
        continue = function()
            local e = continueEntry()
            if not e then return end
            app.personal:recordOpened(e)
            Common.openBook(plugin, app.library:epubPath(e.id))
        end,
        density = function()
            local err = select(2, app.prefs:cycleDensity())
            if err then Common.showError(err) end
            render()
        end,
        pref = function(key) setPref(key); render() end,
        setting = function(key) setUpdaterSetting(key); render() end,
        startup_check = function() setUpdaterSetting("check_on_startup"); render() end,
        providers = function()
            local sources = app.sources
            if not sources then
                return UIManager:show(InfoMessage:new{ text = _("Report providers") .. "\n\nHackerOne (public disclosures)" })
            end
            local dialog
            local function reopen() actions.providers() end
            local rows = {}
            for _i, s in ipairs(sources:list()) do
                rows[#rows + 1] = { { text = (s.enabled and "[x] " or "[ ] ") .. s.name, callback = function()
                    UIManager:close(dialog)
                    local ok, err = sources:setEnabled(s.id, not s.enabled)
                    if not ok then Common.showError(err) else st.disc.stale = true end
                    render()
                    reopen()
                end } }
            end
            rows[#rows + 1] = { { text = _("Close"), callback = function() UIManager:close(dialog) end } }
            dialog = require("ui/widget/buttondialog"):new{
                title = _("Report providers") .. "\n" .. _("Tap to turn a source on or off. Articles from research blogs may be excerpts only; Bugcrowd has no public API and is not available."),
                title_align = "center", buttons = rows }
            UIManager:show(dialog)
        end,
        about = function()
            UIManager:show(InfoMessage:new{ text = string.format("%s %s\n%s\n\n%s", Config.NAME, Config.VERSION, Config.SLOGAN,
                _("Public HackerOne disclosures, readable offline.")) })
        end,
    }

    local update_actions
    local function updateActions()
        if not update_actions then
            update_actions = require("pwnreader/ui/update").actions(plugin, { refresh = render, dismiss = close })
        end
        return update_actions
    end
    for _i, name in ipairs({ "check", "install", "download", "restore", "notes" }) do
        actions[name] = function() updateActions()[name]() end
    end

    st.canvas = Canvas:new{
        on_close = close,
        on_zone = function(zone)
            local fn = actions[zone.action]
            if fn then fn(zone.arg) end
        end,
        on_swipe = function(dir)
            if st.tab ~= "discover" then return end
            if dir == "west" then actions.next() else actions.prev() end
        end,
    }
    Common.before_book = st.close_hook
    UIManager:show(st.canvas)
    render()
    if st.tab == "discover" then UIManager:nextTick(loadFirst) end
    return st
end

return Shell
