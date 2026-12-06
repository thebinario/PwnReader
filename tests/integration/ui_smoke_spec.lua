local env = require("helpers.env")
local stubs = require("helpers.koreader_stubs")
stubs.install()

local Http = require("pwnreader/core/http")
local HackerOne = require("pwnreader/providers/hackerone")
local Storage = require("pwnreader/core/storage")
local Library = require("pwnreader/services/library_service")
local ReportService = require("pwnreader/services/report_service")
local ReportsUI = { show = function(plugin, app) require("pwnreader/ui/results").show(plugin, app, { spec = require("pwnreader/domain/query").new(), title = "Latest" }) end }
local LibraryUI = require("pwnreader/ui/library")

local function newApp(fail)
    local http = Http.new({ sleep = function() end, transport = function(req)
        if fail then return nil, { kind = "timeout", message = "t", is_pwnreader_error = true } end
        if req.url:find("graphql", 1, true) then
            return { status = 200, headers = {}, body = env.fixture("hackerone_search_page1.json") }
        end
        return { status = 200, headers = {}, body = env.fixture("hackerone_report_ssrf.json") }
    end })
    local storage = Storage.new(env.tempDir() .. "/ui", env.newFs())
    local library = Library.new(storage)
    return { storage = storage, library = library, service = ReportService.new(HackerOne.new(http), library, storage) }
end

local plugin = { ui = {} }

describe("UI smoke (stubbed KOReader widgets)", function()
    it("lists reports, downloads one, then opens it in the reader", function()
        stubs.install()
        local app = newApp()
        ReportsUI.show(plugin, app)
        local menu = stubs.last("menu")
        truthy(menu, "menu shown")
        eq(#menu.item_table, 5, "header + 3 reports + Load more")
        contains(menu.item_table[1].text, "Filters: all disclosed reports")
        contains(menu.item_table[2].text, "[CRIT] POST /v1/hooks")
        contains(menu.item_table[5].text, "Load more…")
        eq(menu.item_table[2].mandatory, "$4,100")

        menu.item_table[2].callback()                    -- tap report -> fetch details
        local viewer = stubs.last("textviewer")
        truthy(viewer, "details shown")
        contains(viewer.text, "Program: Vercel"); contains(viewer.text, "Preview:")
        eq(viewer.buttons_table[1][1].text, "Download")

        viewer.buttons_table[1][1].callback()             -- download -> details reopened
        truthy(app.library:isDownloaded("3757841"))
        local viewer2 = stubs.last("textviewer")
        eq(viewer2.buttons_table[1][1].text, "Open"); eq(viewer2.buttons_table[1][2].text, "Remove download")
        eq(menu.item_table[2].mandatory, "✓ $4,100", "list row refreshed with download mark")

        viewer2.buttons_table[1][1].callback()            -- open
        eq(stubs.opened[1], app.storage.base_dir .. "/3757841.epub")
    end)

    it("shows a readable error instead of crashing when offline/failing", function()
        stubs.install()
        ReportsUI.show(plugin, newApp(true))
        falsy(stubs.last("menu"))
        contains(stubs.texts(), "timed out")
    end)

    it("library: toast when empty, lists and opens when populated", function()
        stubs.install()
        local app = newApp()
        LibraryUI.show(plugin, app)
        contains(stubs.texts(), "No downloaded reports")
        assert(app.service:download("3757841", nil))
        stubs.install()
        LibraryUI.show(plugin, app)
        local menu = stubs.last("menu")
        eq(#menu.item_table, 1)
        menu.item_table[1].callback()
        eq(#stubs.opened, 1)
    end)
end)
