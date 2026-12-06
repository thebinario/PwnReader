local Semver = require("pwnreader/core/semver")

local function cmp(a, b) return Semver.compare(a, b) end

describe("Semver", function()
    it("parses valid versions with or without v", function()
        local v = Semver.parse("v1.2.3-rc.1")
        eq(v.major, 1); eq(v.minor, 2); eq(v.patch, 3); eq(v.text, "1.2.3-rc.1")
        truthy(Semver.isPrerelease(v)); falsy(Semver.isPrerelease(Semver.parse("1.2.3")))
    end)
    it("rejects malformed versions", function()
        for _, s in ipairs({ "", "1", "1.2", "1.2.3.4", "01.2.3", "1.02.3", "1.2.3-", "1.2.3-01", "1.2.3+b",
            "1.2.3-rc..1", "a.b.c", "v", "1.2.3 ", "1.2.3-rc_1", "9999999999.0.0" }) do
            eq(Semver.parse(s), nil, s)
        end
        eq(Semver.parse(nil), nil); eq(Semver.parse(12), nil)
    end)
    it("orders the cases required by the policy", function()
        eq(cmp("0.4.0", "0.3.0"), 1)      -- v0.3.0 -> v0.4.0 available
        eq(cmp("0.3.1", "0.3.0"), 1)
        eq(cmp("0.3.0", "0.3.0"), 0)
        eq(cmp("0.2.0", "0.3.0"), -1)     -- older
        eq(cmp("0.10.0", "0.9.0"), 1)     -- not string order
        eq(cmp("0.4.0", "0.4.0-beta.1"), 1)
    end)
    it("follows SemVer pre-release precedence", function()
        local order = { "1.0.0-alpha", "1.0.0-alpha.1", "1.0.0-alpha.beta", "1.0.0-beta", "1.0.0-beta.2",
            "1.0.0-beta.11", "1.0.0-rc.1", "1.0.0" }
        for i = 1, #order - 1 do
            eq(cmp(order[i], order[i + 1]), -1, order[i] .. " < " .. order[i + 1])
            eq(cmp(order[i + 1], order[i]), 1)
        end
        eq(cmp("1.0.0-rc.2", "1.0.0-rc.10"), -1)
    end)
end)
