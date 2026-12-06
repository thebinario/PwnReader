local env = require("helpers.env")
local Json = require("helpers.json")
local stubs = require("helpers.koreader_stubs")
stubs.install()

local Http = require("pwnreader/core/http")
local HackerOne = require("pwnreader/providers/hackerone")
local Storage = require("pwnreader/core/storage")
local Library = require("pwnreader/services/library_service")
local ReportService = require("pwnreader/services/report_service")
local Query = require("pwnreader/domain/query")
local Results = require("pwnreader/ui/results")
local Filters = require("pwnreader/ui/filters")

-- Fake HackerOne: records search queries, serves fixture pages with a configurable total.
local function newApp(cfg)
    cfg = cfg or {}
    local sent = {}
    local http = Http.new({ sleep = function() end, transport = function(req)
        local body = Json.decode(req.body or "{}")
        local q = body.query or ""
        if q:find("team(handle", 1, true) then
            if cfg.unknown_program then
                return { status = 200, headers = {}, body = '{"errors":[{"message":"Team does not exist","type":"NOT_FOUND"}],"data":{"team":null}}' }
            end
            return { status = 200, headers = {}, body = '{"data":{"team":{"handle":"gitlab","name":"GitLab"}}}' }
        end
        sent[#sent + 1] = q
        local doc = Json.decode(env.fixture("hackerone_search_page1.json"))
        doc.data.search.total_count = cfg.total or 314
        if cfg.empty then doc.data.search.nodes = {}; doc.data.search.total_count = 0; doc.data.search.pageInfo.hasNextPage = false end
        if cfg.last_page then doc.data.search.pageInfo.hasNextPage = false end
        return { status = 200, headers = {}, body = Json.encode(doc) }
    end })
    local storage = Storage.new(env.tempDir() .. "/exp", env.newFs())
    local library = Library.new(storage)
    return { storage = storage, library = library,
        service = ReportService.new(HackerOne.new(http), library, storage) }, sent
end

local plugin = { ui = {} }
local function menuRow(menu, prefix)
    for _, it in ipairs(menu.item_table) do
        if it.text and it.text:sub(1, #prefix) == prefix then return it end
    end
    error("no row starting with " .. prefix)
end

describe("Results screen", function()
    it("shows the real total, active filters and sort in the header", function()
        stubs.install()
        local app = newApp()
        local spec = Query.new(); spec.text = "ssrf"; spec.severities = { "high" }
        Results.show(plugin, app, { spec = spec, title = "Search" })
        local menu = stubs.last("menu")
        eq(menu.title, "Search")
        contains(menu.item_table[1].text, '"ssrf" · HIGH')
        contains(menu.item_table[1].text, "Newest first"); contains(menu.item_table[1].text, "314 results")
    end)

    it("never presents the 10,000 cap as an exact count", function()
        stubs.install()
        Results.show(plugin, newApp({ total = 10000 }), { spec = Query.new(), title = "t" })
        local header = stubs.last("menu").item_table[1].text
        contains(header, "10,000+ results (HackerOne search limit)")
        lacks(header, "10,000 results")
    end)

    it("handles searches with no results without a Load more row", function()
        stubs.install()
        Results.show(plugin, newApp({ empty = true }), { spec = Query.new(), title = "t" })
        local menu = stubs.last("menu")
        eq(#menu.item_table, 2)
        contains(menu.item_table[1].text, "0 results"); contains(menu.item_table[2].text, "No reports match")
        eq(menu.item_table[2].select_enabled, false)
    end)

    it("loads more pages, keeps the header and stops at the end", function()
        stubs.install()
        local app, sent = newApp({ total = 314 })
        Results.show(plugin, app, { spec = Query.new(), title = "t" })
        local menu = stubs.last("menu")
        local more = menu.item_table[#menu.item_table]
        contains(more.text, "Load more… (3 of 314)")
        more.callback()
        eq(#sent, 2); contains(sent[2], 'after: "Mw"')
        eq(menu.last_select, 5, "keeps position at the first new row")
        eq(#menu.item_table, 5, "duplicates from the (identical fixture) page are dropped, header + 3 + Load more")
    end)

    it("says so when the server stops paging although more results match", function()
        stubs.install()
        Results.show(plugin, newApp({ total = 314, last_page = true }), { spec = Query.new(), title = "t" })
        local menu = stubs.last("menu")
        local note = menu.item_table[#menu.item_table]
        contains(note.text, "Showing 3 of 314 matching reports"); contains(note.text, "at most 50 results per search")
        eq(note.select_enabled, false)
        stubs.install()
        Results.show(plugin, newApp({ total = 10000, last_page = true }), { spec = Query.new(), title = "t" })
        local m2 = stubs.last("menu")
        contains(m2.item_table[#m2.item_table].text, "Showing 3 of 10,000+ matching reports")
    end)

    it("shows no warning when the displayed rows are the complete result", function()
        stubs.install()
        Results.show(plugin, newApp({ total = 3, last_page = true }), { spec = Query.new(), title = "t" })
        local menu = stubs.last("menu")
        eq(#menu.item_table, 4, "header + 3 reports, nothing else")
    end)

    it("shows readable errors and no empty screen on failure", function()
        stubs.install()
        local app = newApp()
        app.service.provider.http.transport = function() return nil, { kind = "timeout", message = "t", is_pwnreader_error = true } end
        Results.show(plugin, app, { spec = Query.new(), title = "t" })
        falsy(stubs.last("menu")); contains(stubs.texts(), "timed out")
    end)
end)

describe("Filter editor", function()
    it("combines keyword, severity, category, reward and sort, then re-queries the server", function()
        stubs.install()
        local app, sent = newApp()
        Results.show(plugin, app, { spec = Query.new(), title = "t" })
        local results = stubs.last("menu")
        results.item_table[1].callback()                       -- open filters
        local editor = stubs.last("menu")
        eq(editor.title, "Filters")

        menuRow(editor, "Keywords").callback()                 -- prompt
        local dialog = stubs.last("inputdialog")
        dialog.typed = "ssrf metadata"
        dialog.buttons[1][2].callback()
        contains(menuRow(editor, "Keywords").text, "ssrf metadata")

        menuRow(editor, "Severity").callback()                 -- multi picker
        local picker = stubs.last("menu")
        picker.item_table[1].callback(); picker.item_table[2].callback()   -- critical, high
        contains(menuRow(editor, "Severity").text, "CRITICAL, HIGH")

        menuRow(editor, "Category").callback()
        local cats = stubs.last("menu")
        for _, it in ipairs(cats.item_table) do if it.text == "Injection" then it.callback() end end
        contains(menuRow(editor, "Category").text, "Injection")

        menuRow(editor, "Reward").callback()
        local reward = stubs.last("menu")
        for _, it in ipairs(reward.item_table) do if it.text == "$1,000+" then it.callback() end end
        contains(menuRow(editor, "Reward").text, "$1,000+")

        menuRow(editor, "Year disclosed").callback()
        for _, it in ipairs(stubs.last("menu").item_table) do if it.text == "2024" then it.callback() end end
        contains(menuRow(editor, "Year disclosed").text, "2024")

        menuRow(editor, "Sort").callback()
        for _, it in ipairs(stubs.last("menu").item_table) do if it.text == "Highest bounty first" then it.callback() end end

        menuRow(editor, "Apply and search").callback()
        local q = sent[#sent]
        contains(q, 'severity_rating:(critical OR high)'); contains(q, '\\"ssrf\\" AND \\"metadata\\"')
        contains(q, '\\"SQL Injection\\"'); contains(q, "total_awarded_amount:[1000 TO *]"); contains(q, "disclosed_at:[2024-01-01 TO 2024-12-31]")
        contains(q, 'sort: {field: "total_awarded_amount", direction: DESC}')
        contains(results.item_table[1].text, "Highest bounty first")
        contains(results.item_table[1].text, "Injection")
    end)

    it("resets all filters", function()
        stubs.install()
        local app = newApp()
        local spec = Query.new(); spec.text = "x"; spec.severities = { "low" }
        Results.show(plugin, app, { spec = spec, title = "t" })
        stubs.last("menu").item_table[1].callback()
        local editor = stubs.last("menu")
        menuRow(editor, "Reset all filters").callback()
        contains(menuRow(editor, "Keywords").text, "any"); contains(menuRow(editor, "Severity").text, "any")
    end)

    it("validates custom reward ranges", function()
        stubs.install()
        local spec = Query.new()
        Filters.pickReward(spec, function() end)
        for _, it in ipairs(stubs.last("menu").item_table) do if it.text:find("Custom", 1, true) then it.callback() end end
        local d = stubs.last("inputdialog"); d.typed = "abc"; d.buttons[1][2].callback()
        contains(stubs.texts(), "whole dollars"); eq(spec.bounty_min, nil)

        stubs.install()
        Filters.pickReward(spec, function() end)
        for _, it in ipairs(stubs.last("menu").item_table) do if it.text:find("Custom", 1, true) then it.callback() end end
        local lo = stubs.last("inputdialog"); lo.typed = "$5,000"; lo.buttons[1][2].callback()
        local hi = stubs.last("inputdialog"); hi.typed = "100"; hi.buttons[1][2].callback()
        contains(stubs.texts(), "minimum is above"); eq(spec.bounty_min, nil)
    end)

    it("verifies program handles against HackerOne", function()
        stubs.install()
        local got
        Filters.askProgram(plugin, newApp(), nil, function(h) got = h end)
        local d = stubs.last("inputdialog"); d.typed = "  GitLab "; d.buttons[1][2].callback()
        eq(got, "gitlab")

        stubs.install(); got = "unset"
        Filters.askProgram(plugin, newApp({ unknown_program = true }), nil, function(h) got = h end)
        d = stubs.last("inputdialog"); d.typed = "nope"; d.buttons[1][2].callback()
        eq(got, "unset"); contains(stubs.texts(), "No public program")

        stubs.install(); got = "unset"
        Filters.askProgram(plugin, newApp(), nil, function(h) got = h end)
        d = stubs.last("inputdialog"); d.typed = 'bad"handle'; d.buttons[1][2].callback()
        eq(got, "unset"); contains(stubs.texts(), "letters, digits")

        stubs.install(); got = "unset"
        Filters.askProgram(plugin, newApp(), "gitlab", function(h) got = h end)
        d = stubs.last("inputdialog"); d.typed = ""; d.buttons[1][2].callback()
        eq(got, nil, "empty input clears")
    end)
end)
