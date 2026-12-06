-- Fidelity of the Minimalist Security Library screens against the approved mockups (docs/design/*.svg).
-- Fixtures (tests/fixtures/mockup_models.lua) hold the illustrative data of the mockups; production shows real data.
local env = require("helpers.env")
local Mock = require("helpers.svgmock")
local Discover = require("pwnreader/ui/screens/discover")
local MyLibrary = require("pwnreader/ui/screens/mylibrary")
local Updates = require("pwnreader/ui/screens/updates")
local Settings = require("pwnreader/ui/screens/settings")

local Fx = require("fixtures.mockup_models")

local function mock(name) return Mock.parse(env.readFile(env.root .. "/docs/design/" .. name .. ".svg")) end

local function check(name, model, ignore)
    local m = mock(name)
    local missing = Mock.missing(m, model.prims, ignore)
    local lines = {}
    for _, p in ipairs(missing) do lines[#lines + 1] = Mock.describe(p) end
    eq(#missing, 0, name .. " differs from the mockup:\n  " .. table.concat(lines, "\n  "))
    truthy(#m.prims > 20, "mockup parsed")
    eq(m.skipped_icons, 4, "four nav icons skipped")
end

-- The mockup's "●" is a text glyph; the implementation draws it as a circle (font coverage on E-Ink devices).
local function ignoreDot(p) return p.t == "text" and p.s == "●" end

local function discoverModel(extra) return Fx.discover(extra) end

describe("Minimalist Security Library layout vs approved mockups", function()
    it("Discover matches the mockup (all text, rules, chips, bars, pager, navigation)", function()
        check("discover", Discover.build(discoverModel()), ignoreDot)
    end)

    it("Library matches the mockup", function()
        check("library", MyLibrary.build(Fx.library()))
    end)

    it("Updates matches the mockup", function()
        check("updates", Updates.build(Fx.updates()))
    end)

    it("Settings matches the mockup", function()
        check("settings", Settings.build(Fx.settings()))
    end)

    it("the comparison really detects a layout deviation", function()
        local model = Discover.build(discoverModel())
        for _, p in ipairs(model.prims) do if p.t == "text" and p.s == "Account Takeover via OAuth" then p.y = p.y + 5 end end
        local missing = Mock.missing(mock("discover"), model.prims, ignoreDot)
        eq(#missing, 1)
        local m2 = Discover.build(discoverModel({ chips = { { id = "all", label = "Everything", active = true } } }))
        truthy(#Mock.missing(mock("discover"), m2.prims, ignoreDot) >= 3)
    end)

    it("every screen has the four navigation tabs, the close control and nothing outside 600x800", function()
        local models = { Discover.build(discoverModel()), MyLibrary.build(Fx.library()), Updates.build(Fx.updates()),
            Settings.build(Fx.settings()) }
        for _, model in ipairs(models) do
            local tabs, close = 0, false
            for _, z in ipairs(model.zones) do
                if z.action == "tab" then tabs = tabs + 1 end
                if z.action == "close" then close = true end
                truthy(z.x >= 0 and z.y >= 0 and z.x + z.w <= 600 and z.y + z.h <= 800, "zone inside the screen")
            end
            eq(tabs, 4); truthy(close)
            for _, p in ipairs(model.prims) do
                if p.t == "text" then truthy(p.x >= 0 and p.x <= 600 and p.y >= 0 and p.y <= 800) end
            end
        end
    end)

    it("compact density shows seven rows without overlapping the pager", function()
        local rows = {}
        for i = 1, 7 do rows[i] = { severity_label = "LOW", title = "R" .. i, provider = "HackerOne", status = "unread" } end
        local model = Discover.build(discoverModel({ density = "compact", rows = rows }))
        local last_sep
        for _, p in ipairs(model.prims) do if p.t == "line" and p.stroke == "#aaa" and p.y1 > 600 then last_sep = math.max(last_sep or 0, p.y1) end end
        truthy(last_sep < 690, "last row ends above the pager (y=" .. tostring(last_sep) .. ")")
    end)
end)
