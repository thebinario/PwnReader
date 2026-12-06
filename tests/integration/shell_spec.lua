-- The full-screen shell and its Canvas, driven with stubbed KOReader widgets and real services.
local env = require("helpers.env")
local stubs = require("helpers.koreader_stubs")
local Config = require("pwnreader/config")

local function setup()
    stubs.install()
    local function cls(extra)
        local c = {}
        c.__index = c
        c.extend = function(base, o) o = o or {}; o.__index = o; setmetatable(o, { __index = base }); return o end
        c.new = function(k, o) o = setmetatable(o or {}, k); if o.init then o:init() end; return o end
        for k, v in pairs(extra or {}) do c[k] = v end
        return c
    end
    local bbc = {}
    for _, n in ipairs({ "COLOR_WHITE", "COLOR_GRAY_E", "COLOR_LIGHT_GRAY", "COLOR_GRAY_B", "COLOR_GRAY_9", "COLOR_GRAY",
        "COLOR_GRAY_5", "COLOR_DARK_GRAY", "COLOR_BLACK" }) do bbc[n] = n end
    bbc.gray = function() error("Blitbuffer.gray must not be used: its scale is inverted") end
    package.loaded["ffi/blitbuffer"] = bbc
    package.loaded["ui/font"] = { getFace = function(_, name, size) return { size = size } end }
    package.loaded["ui/geometry"] = { new = function(_, t) return t end }
    package.loaded["ui/gesturerange"] = { new = function(_, t) return t end }
    package.loaded["ui/widget/container/inputcontainer"] = cls()
    package.loaded["ui/widget/textwidget"] = { new = function(_, o)
        return { getWidth = function() return 50 end, getBaseline = function() return 10 end, free = function() end,
            paintTo = function() end, text = o.text } end }
    package.loaded["device"] = { screen = { getWidth = function() return 600 end, getHeight = function() return 800 end,
        scaleBySize = function(_, n) return n end }, hasKeys = function() return false end,
        input = { group = { Back = {} } }, getPowerDevice = function() return { getCapacity = function() return 82 end } end }
    local UI = package.loaded["ui/uimanager"]
    UI.setDirty = function() end
    for _, m in ipairs({ "canvas", "shell", "common", "report_details", "update", "back" }) do package.loaded["pwnreader/ui/" .. m] = nil end
end

local Storage = require("pwnreader/core/storage")
local Library = require("pwnreader/services/library_service")
local Personal = require("pwnreader/services/personal_service")
local Prefs = require("pwnreader/services/preferences_service")

local function reports(from, to)
    local out = {}
    for i = from, to do
        out[#out + 1] = { id = tostring(100 + i), provider = "hackerone", title = "Report " .. i, severity = "high",
            program = "Acme", bounty = 5000, currency = "USD" }
    end
    return out
end

local function newApp(opts)
    opts = opts or {}
    local storage = Storage.new(env.tempDir() .. "/shell", env.newFs())
    local library = Library.new(storage)
    local calls = {}
    local app = { storage = storage, library = library, personal = Personal.new(storage), prefs = Prefs.new(storage), calls = calls }
    app.service = {
        search = function(_, spec, cursor)
            calls[#calls + 1] = { spec = spec, cursor = cursor }
            if opts.fail then return nil, { kind = "network", message = "offline", is_pwnreader_error = true } end
            if cursor then return { reports = reports(9, 12), total = 12, total_exact = true } end
            return { reports = reports(1, 8), next_cursor = "c1", total = 12, total_exact = true }
        end,
        remove = function(_, id) return library:remove(id) end,
        details = function(_, id)
            for _, r in ipairs(reports(1, 12)) do
                if r.id == id then r.content = "Body of " .. r.title; return r end
            end
        end,
    }
    return app
end

local function fakeUpdater(calls)
    local settings = { check_on_startup = false, include_prereleases = false, keep_backup = true }
    local state = { status = "current", last_checked = 1 }
    local up = {
        state = { get = function() return state end, settings = function() return settings end,
            setSetting = function(_, k, v) settings[k] = v; return true end },
        update = { staged = nil, check = function() calls[#calls + 1] = "check"; return { status = "current" } end },
        backups = { list = function() return {} end },
    }
    package.loaded["pwnreader/app"] = { restart_pending = false, updater = function() return up end }
    return up, state, settings
end

local function texts(model)
    local out = {}
    for _, p in ipairs(model.prims) do if p.t == "text" then out[#out + 1] = p.s end end
    return table.concat(out, "\n")
end

local function tap(canvas, action, arg)
    for _, z in ipairs(canvas.model.zones) do
        if z.action == action and (arg == nil or z.arg == arg) then
            return canvas:onTap(nil, { pos = { x = z.x + z.w / 2, y = z.y + z.h / 2 } })
        end
    end
    error("no zone " .. action .. " " .. tostring(arg))
end

local plugin = { ui = {} }

describe("Shell: Discover", function()
    it("loads real search results, shows five rows per page and pages locally and remotely", function()
        setup()
        local app = newApp()
        local Shell = require("pwnreader/ui/shell")
        local st = Shell.show(plugin, app, {})
        local c = st.canvas
        eq(#app.calls, 1); eq(app.calls[1].cursor, nil)
        local t = texts(c.model)
        contains(t, "Report 1"); contains(t, "Report 5"); eq(t:find("Report 6", 1, true), nil)
        contains(t, "HackerOne · Acme"); contains(t, "$5,000"); contains(t, "HIGH")
        contains(t, "8 of 12")
        contains(t, "Discover"); contains(t, "Library"); contains(t, "Updates"); contains(t, "Settings")

        tap(c, "next")
        t = texts(c.model)
        contains(t, "Report 6"); contains(t, "Report 8"); eq(t:find("Report 1\n", 1, true), nil)
        eq(#app.calls, 1, "page 2 is already loaded: no request")
        tap(c, "next") -- last loaded page and the server has more: loads the next page
        eq(#app.calls, 2); eq(app.calls[2].cursor, "c1")
        t = texts(c.model)
        contains(t, "Report 11"); contains(t, "Report 12"); contains(t, "3 / 3")
        tap(c, "next") -- nothing more: stays
        eq(#app.calls, 2)
        tap(c, "prev"); tap(c, "prev")
        contains(texts(c.model), "Report 1")
        c:onSwipe(nil, { direction = "west" })
        contains(texts(c.model), "Report 6")
        c:onSwipe(nil, { direction = "east" })
        contains(texts(c.model), "Report 5")
    end)

    it("Search prompts for keywords, searches server-side keeping other filters, and shows/clears the query", function()
        setup()
        local app = newApp()
        local st = require("pwnreader/ui/shell").show(plugin, app, {})
        contains(texts(st.canvas.model), "Search")
        tap(st.canvas, "search")
        local dialog = stubs.last("inputdialog")
        dialog.typed = "ssrf metadata"
        dialog.buttons[1][2].callback()
        eq(#app.calls, 2)
        eq(app.calls[2].spec.text, "ssrf metadata"); eq(app.calls[2].cursor, nil)
        contains(texts(st.canvas.model), "Search: ssrf metadata")
        tap(st.canvas, "search")
        eq(stubs.last("inputdialog").input, "ssrf metadata", "the prompt starts from the current query")
        stubs.last("inputdialog").typed = "   "
        stubs.last("inputdialog").buttons[1][2].callback()
        eq(#app.calls, 3); eq(app.calls[3].spec.text, nil)
        eq(texts(st.canvas.model):find("Search: ", 1, true), nil)
    end)

    it("status chips filter the loaded reports locally and say so", function()
        setup()
        local app = newApp()
        local st = require("pwnreader/ui/shell").show(plugin, app, {})
        local c = st.canvas
        app.personal:recordOpened(reports(2, 2)[1])                 -- Report 2: reading
        app.personal:markFinished(reports(3, 3)[1], true)           -- Report 3: read
        tap(c, "chip", "read")
        local t = texts(c.model)
        contains(t, "Report 3"); contains(t, "✓ Read ·"); contains(t, "local filter")
        eq(t:find("Report 2", 1, true), nil)
        tap(c, "chip", "reading")
        contains(texts(c.model), "Report 2"); contains(texts(c.model), "Reading")
        tap(c, "chip", "unread")
        local u = texts(c.model)
        contains(u, "Report 1"); eq(u:find("Report 2\n", 1, true), nil); eq(u:find("Report 3", 1, true), nil)
        tap(c, "chip", "all")
        eq(texts(c.model):find("local filter", 1, true), nil)
    end)

    it("a failed load shows the real error and a retry; an empty result says so", function()
        setup()
        local app = newApp({ fail = true })
        local st = require("pwnreader/ui/shell").show(plugin, app, {})
        contains(texts(st.canvas.model), "Tap to retry.")
        eq(#app.calls, 1)
        tap(st.canvas, "reload")
        eq(#app.calls, 2)

        setup()
        local app2 = newApp()
        app2.service.search = function() return { reports = {}, total = 0, total_exact = true } end
        local st2 = require("pwnreader/ui/shell").show(plugin, app2, {})
        contains(texts(st2.canvas.model), "No reports match these filters")
    end)

    it("opens the real report details and the filters editor; close and the Back hook close the shell", function()
        setup()
        local app = newApp()
        local st = require("pwnreader/ui/shell").show(plugin, app, {})
        tap(st.canvas, "open", 2)
        local viewer = stubs.last("textviewer")
        truthy(viewer); contains(viewer.title or viewer.text or "", "Report 2")
        local canvas = st.canvas
        tap(canvas, "close")
        eq(stubs.closed[#stubs.closed], canvas)
        eq(st.canvas, nil)
        -- a book opening from any list closes the shell first
        setup()
        local st2 = require("pwnreader/ui/shell").show(plugin, newApp(), {})
        local canvas2 = st2.canvas
        local Common = require("pwnreader/ui/common")
        Common.openBook(plugin, "/books/x.epub")
        eq(stubs.closed[#stubs.closed], canvas2)
        eq(stubs.opened[#stubs.opened], "/books/x.epub")
        eq(Common.before_book, nil)
    end)
end)

describe("Shell: Library, Updates and Settings", function()
    it("Library shows real counts, the report in progress and opens it", function()
        setup()
        local app = newApp()
        local rep = reports(1, 1)[1]
        assert(app.library:add(rep, 2048))
        assert(app.storage:writeAtomic("101.epub", "EPUB"))
        app.personal:toggleFavorite(rep)
        app.personal:recordOpened(rep)
        local st = require("pwnreader/ui/shell").show(plugin, app, { tab = "library" })
        local t = texts(st.canvas.model)
        contains(t, "My Library"); contains(t, "Continue reading"); contains(t, "Report 1")
        contains(t, "HIGH · HACKERONE")
        eq(app.calls[1], nil, "the Library tab makes no network request")
        tap(st.canvas, "continue")
        eq(stubs.opened[#stubs.opened], app.library:epubPath("101"))
        eq(app.personal:entry("101").opens, 2)

        setup()
        local empty = newApp()
        local st2 = require("pwnreader/ui/shell").show(plugin, empty, { tab = "library" })
        contains(texts(st2.canvas.model), "Nothing in progress")
    end)

    it("Updates shows the installed version, checks, and toggles updater settings", function()
        setup()
        local calls = {}
        local _, state, settings = fakeUpdater(calls)
        local app = newApp()
        local st = require("pwnreader/ui/shell").show(plugin, app, { tab = "updates" })
        local t = texts(st.canvas.model)
        contains(t, "v" .. Config.VERSION); contains(t, "Check for updates"); contains(t, "You're up to date")
        contains(t, "Release notes"); contains(t, "Restore previous version")
        tap(st.canvas, "check")
        eq(calls[1], "check")
        tap(st.canvas, "setting", "include_prereleases")
        eq(settings.include_prereleases, true)
        contains(texts(st.canvas.model), "On")
        state.status, state.latest = "available", { version = "9.9.9", size = 200000, installable = true, notes = "notes" }
        tap(st.canvas, "tab", "updates") -- re-render with an available update
        contains(texts(st.canvas.model), "Update available")
    end)

    it("Updates shows install/download only when applicable and restart status after an install", function()
        setup()
        local calls = {}
        local up, state = fakeUpdater(calls)
        state.status, state.latest = "available", { version = "9.9.9", size = 200000, installable = true, notes = "n" }
        local st = require("pwnreader/ui/shell").show(plugin, newApp(), { tab = "updates" })
        local t = texts(st.canvas.model)
        contains(t, "Update available"); contains(t, "v9.9.9 · 195 KB"); contains(t, "Download update")
        up.update.staged = { version = "9.9.9" }
        tap(st.canvas, "tab", "updates")
        contains(texts(st.canvas.model), "Install update")
        package.loaded["pwnreader/app"].restart_pending = true
        tap(st.canvas, "tab", "updates")
        local t2 = texts(st.canvas.model)
        contains(t2, "Restart KOReader to finish the update")
        eq(t2:find("Install update", 1, true), nil)
        package.loaded["pwnreader/app"].restart_pending = false
        state.status, state.phase, state.confirmed_version, state.action = "current", "confirmed", Config.VERSION, "install"
        tap(st.canvas, "tab", "updates")
        contains(texts(st.canvas.model), "✓ Installed successfully")
    end)

    it("Settings changes are saved and take effect (density, date, progress, auto-mark, startup check)", function()
        setup()
        local calls = {}
        local _, _, settings = fakeUpdater(calls)
        local app = newApp()
        local st = require("pwnreader/ui/shell").show(plugin, app, { tab = "settings" })
        local t = texts(st.canvas.model)
        for _, label in ipairs({ "List density", "Show reading date", "Show reading progress", "Automatically mark as read",
            "Offline storage", "Report providers", "Check updates on startup", "PwnReader v" .. Config.VERSION }) do
            contains(t, label)
        end
        contains(t, "Comfortable")
        tap(st.canvas, "density")
        contains(texts(st.canvas.model), "Compact")
        eq(Prefs.new(app.storage):get().density, "compact")
        tap(st.canvas, "pref", "auto_mark_read")
        eq(Prefs.new(app.storage):get().auto_mark_read, true)
        tap(st.canvas, "startup_check")
        eq(settings.check_on_startup, true)
        tap(st.canvas, "providers")
        contains(stubs.texts(), "HackerOne")
        tap(st.canvas, "tab", "discover")
        eq(#app.calls, 0, "switching tabs does not reload by itself unless Discover was never loaded")
    end)

    it("compact density pages seven rows and hides the date when asked", function()
        setup()
        fakeUpdater({})
        local app = newApp()
        app.prefs:cycleDensity()
        app.prefs:toggle("show_date")
        app.personal:markFinished(reports(1, 1)[1], true)
        local st = require("pwnreader/ui/shell").show(plugin, app, {})
        local t = texts(st.canvas.model)
        contains(t, "Report 7"); eq(t:find("Report 8", 1, true), nil)
        contains(t, "✓ Read"); eq(t:find("✓ Read ·", 1, true), nil)
    end)
end)

describe("Canvas", function()
    it("paints light-on-dark correctly: white page, black ink, never the inverted Blitbuffer.gray scale", function()
        setup()
        package.loaded["pwnreader/ui/canvas"] = nil
        local Canvas = require("pwnreader/ui/canvas")
        eq(Canvas.colorName("#f5f5f5"), "COLOR_WHITE"); eq(Canvas.colorName("white"), "COLOR_WHITE")
        eq(Canvas.colorName("#171717"), "COLOR_BLACK"); eq(Canvas.colorName("#222"), "COLOR_BLACK")
        eq(Canvas.colorName("#ebebeb"), "COLOR_GRAY_E"); eq(Canvas.colorName("#ccc"), "COLOR_LIGHT_GRAY")
        eq(Canvas.colorName("#555"), "COLOR_GRAY_5"); eq(Canvas.colorName("#888"), "COLOR_GRAY")
        local painted
        local bb = setmetatable({}, { __index = function(_, k) return function(_, ...)
            if k == "paintRect" and not painted then painted = { ... } end end end })
        local c = Canvas:new{ model = { prims = { { t = "rect", x = 0, y = 0, w = 600, h = 800, fill = "#f5f5f5", sw = 1 } }, zones = {} } }
        c:paintTo(bb, 0, 0)
        eq(painted[5], "COLOR_WHITE", "page background is white")
    end)

    it("maps taps to design coordinates on a larger screen and ignores taps outside any zone", function()
        setup()
        package.loaded["device"].screen.getWidth = function() return 1200 end
        package.loaded["device"].screen.getHeight = function() return 1600 end
        package.loaded["pwnreader/ui/canvas"] = nil
        local Canvas = require("pwnreader/ui/canvas")
        local hit
        local c = Canvas:new{ on_zone = function(z) hit = z.action end, model = { prims = {},
            zones = { { x = 100, y = 100, w = 50, h = 50, action = "a" }, { x = 120, y = 120, w = 10, h = 10, action = "top" } } } }
        eq(c.sx, 2)
        c:onTap(nil, { pos = { x = 2 * 125, y = 2 * 125 } }); eq(hit, "top")
        hit = nil
        c:onTap(nil, { pos = { x = 2 * 105, y = 2 * 105 } }); eq(hit, "a")
        hit = nil
        c:onTap(nil, { pos = { x = 10, y = 10 } }); eq(hit, nil)
    end)

    it("paints every primitive kind without error", function()
        setup()
        package.loaded["pwnreader/ui/canvas"] = nil
        local Canvas = require("pwnreader/ui/canvas")
        local ops = {}
        local bb = setmetatable({}, { __index = function(_, k) return function(_, ...) ops[#ops + 1] = k end end })
        local Layout = require("pwnreader/ui/layout")
        local b = Layout.new()
        b:rect(0, 0, 10, 10, { fill = "#f5f5f5", stroke = "#222" }); b:line(0, 0, 10, 0, "#aaa"); b:line(5, 0, 5, 9, "#aaa")
        b:circle(5, 5, 4, { stroke = "#222", fill = "#222" }); b:text(5, 5, "x", 18, { anchor = "middle" }); b:text(5, 5, "y", 18, { anchor = "end" })
        local c = Canvas:new{ model = b:model() }
        c:paintTo(bb, 0, 0)
        eq(#ops, 6)
    end)
end)

describe("Shell: coming back from a report", function()
    it("opening a book remembers the screen; the resume restores the same page and rows without a new request", function()
        setup()
        fakeUpdater({})
        local shown = {}
        package.loaded["apps/reader/readerui"] = { showReader = function(_, path) shown[#shown + 1] = path end }
        local Common = require("pwnreader/ui/common")
        local app = newApp()
        local Shell = require("pwnreader/ui/shell")
        local st = Shell.show(plugin, app, {})
        eq(#app.calls, 1)
        tap(st.canvas, "next")                         -- page 2 of the loaded rows
        local page_two = texts(st.canvas.model)
        truthy(Common.resume, "the shell registers how to come back")
        Common.openBook(plugin, "/tmp/r.epub")
        eq(shown[1], "/tmp/r.epub")
        truthy(Common.pending_return, "set when a book is opened from the shell")
        eq(Common.resume, nil, "the closed shell no longer offers a resume")
        local back = Common.pending_return
        Common.pending_return = nil
        local st2 = back(plugin)
        eq(#app.calls, 1, "no new search")
        eq(texts(st2.canvas.model), page_two, "same page and rows")
    end)

    it("does not return to the list when another document is already open or the shell was not used", function()
        setup()
        local Common = require("pwnreader/ui/common")
        package.loaded["apps/reader/readerui"] = { showReader = function() end }
        Common.before_book, Common.resume, Common.pending_return = nil, nil, nil
        Common.openBook({ ui = {} }, "/tmp/x.epub")
        eq(Common.pending_return, nil)
        Common.before_book = function() end
        Common.resume = function() end
        Common.openBook({ ui = { document = {}, switchDocument = function() end } }, "/tmp/y.epub")
        eq(Common.pending_return, nil, "switching documents from the reader must not stack the shell on top")
        Common.before_book, Common.resume = nil, nil
    end)
end)

describe("Back to report list while reading", function()
    local function reader(file, calls)
        return { document = file and { file = file } or nil, onHome = function() calls[#calls + 1] = "home" end }
    end
    it("only applies to PwnReader report documents", function()
        setup()
        local Back = require("pwnreader/ui/back")
        eq(Back.isReportDocument("/mnt/us/koreader/pwnreader/3757841.epub"), true)
        eq(Back.isReportDocument("/mnt/us/koreader/pwnreader/portswigger-5d2aac81f5359a18.epub"), true)
        eq(Back.isReportDocument("/books/other.epub"), false)
        eq(Back.isReportDocument("/mnt/us/koreader/pwnreader/../x.epub"), false)
        eq(Back.isReportDocument(nil), false)
        eq(Back.available(reader(nil, {})), false)
        eq(Back.available(nil), false)
    end)
    it("closes the document and keeps the screen the user came from, or falls back to a fresh Discover", function()
        setup()
        fakeUpdater({})
        local Common = require("pwnreader/ui/common")
        local Back = require("pwnreader/ui/back")
        local calls = {}
        local ui = reader("/data/pwnreader/101.epub", calls)
        Common.pending_return = function() calls[#calls + 1] = "mine" end
        truthy(Back.go(ui, plugin)); eq(calls[1], "home")
        eq(Common.pending_return(), nil); eq(calls[2], "mine", "the remembered screen is kept")
        Common.pending_return = nil
        calls = {}
        ui = reader("/data/pwnreader/101.epub", calls)
        truthy(Back.go(ui, plugin))
        truthy(Common.pending_return, "fallback opens a fresh Discover after the document closes")
        Common.pending_return = nil
        eq(Back.go(reader("/books/x.epub", calls), plugin), false)
        eq(Back.go(reader(nil, calls), plugin), false)
    end)
end)
