local env = require("helpers.env")
local stubs = require("helpers.koreader_stubs")
stubs.install()

local Storage = require("pwnreader/core/storage")
local Library = require("pwnreader/services/library_service")
local Personal = require("pwnreader/services/personal_service")
local PersonalUI = require("pwnreader/ui/personal")
local ReportDetails = require("pwnreader/ui/report_details")

local function newApp()
    local storage = Storage.new(env.tempDir() .. "/pui", env.newFs())
    local library = Library.new(storage)
    return { storage = storage, library = library, personal = Personal.new(storage),
        service = { remove = function(_, id) return library:remove(id) end } }
end
local plugin = { ui = {} }
local rep = { id = "11", title = "SSRF in thing", program = "Acme", severity = "high", content = "body text" }

describe("Personal Library UI (stubbed KOReader widgets)", function()
    it("favorites: toggled from details, listed, removed; works offline", function()
        stubs.install()
        local app = newApp()
        PersonalUI.show(plugin, app, "favorites")
        contains(stubs.texts(), "No favorites yet")

        ReportDetails.show(plugin, app, rep, {})
        local viewer = stubs.last("textviewer")
        eq(viewer.buttons_table[2][1].text, "Favorite")
        viewer.buttons_table[2][1].callback()
        truthy(app.personal:isFavorite("11"))
        eq(stubs.last("textviewer").buttons_table[2][1].text, "Remove favorite")

        stubs.online = false
        PersonalUI.show(plugin, app, "favorites")
        local menu = stubs.last("menu")
        eq(#menu.item_table, 1)
        contains(menu.item_table[1].text, "[HIGH] SSRF in thing — Acme")
        menu.onMenuHold(menu, menu.item_table[1])
        local dialog = stubs.last("buttondialog")
        dialog.buttons[1][1].callback()
        falsy(app.personal:isFavorite("11"))
        stubs.online = true
    end)

    it("history: opening a downloaded report records it; mark read shows a read flag and stats", function()
        stubs.install()
        local app = newApp()
        app.storage:writeAtomic("11.epub", "x"); app.library:add(rep, 1)
        ReportDetails.show(plugin, app, rep, {})
        local viewer = stubs.last("textviewer")
        eq(viewer.buttons_table[1][1].text, "Open")
        eq(viewer.buttons_table[2][2].text, "Mark as read")
        viewer.buttons_table[1][1].callback()
        eq(#stubs.opened, 1)
        eq(#app.personal:history(), 1)

        ReportDetails.show(plugin, app, rep, {})
        stubs.last("textviewer").buttons_table[2][2].callback()
        truthy(app.personal:isFinished("11"))

        PersonalUI.show(plugin, app, "history")
        local menu = stubs.last("menu")
        contains(menu.item_table[1].text, "1 reports opened, 1 marked read")
        eq(menu.item_table[2].mandatory:find("read", 1, true) ~= nil, true)
        eq(menu.item_table[2].mandatory:find("✓", 1, true) ~= nil, true)
    end)

    it("an app without the personal service (older callers) still works", function()
        stubs.install()
        local app = newApp(); app.personal = nil
        ReportDetails.show(plugin, app, rep, {})
        local viewer = stubs.last("textviewer")
        eq(#viewer.buttons_table[2], 1)
    end)
end)
