local env = require("helpers.env")
local Http = require("pwnreader/core/http")
local Storage = require("pwnreader/core/storage")
local Ghsa = require("pwnreader/providers/ghsa")
local FeedProvider = require("pwnreader/providers/feed")
local Sources = require("pwnreader/services/source_service")
local Report = require("pwnreader/domain/report")
local Config = require("pwnreader/config")

local function httpFor(routes, log)
    return Http.new({ sleep = function() end, max_retries = 0, exact_hosts = true,
        allowed_hosts = Config.SOURCE_HOSTS,
        transport = function(req)
            if log then log[#log + 1] = req.url end
            for prefix, resp in pairs(routes) do
                if req.url:sub(1, #prefix) == prefix then
                    if type(resp) == "function" then return resp(req) end
                    return resp
                end
            end
            return { status = 404, headers = {}, body = "" }
        end })
end
local GHSA = "https://api.github.com/advisories"
local function ok(body, headers) return { status = 200, headers = headers or {}, body = body } end

describe("GitHub Security Advisories provider (real-format fixture)", function()
    it("normalizes advisories: id, severity, CWE, CVE, package, content, link", function()
        local g = Ghsa.new(httpFor({ [GHSA] = ok(env.fixture("ghsa_advisories.json")) }))
        local page = assert(g:getLatestReports())
        eq(#page.reports, 3)
        local r = page.reports[1]
        eq(r.id, "ghsa-9239-v992-p74f"); eq(r.provider, "ghsa"); eq(r.severity, "high")
        eq(r.cwe, "CWE-770"); eq(r.cve_ids[1], "CVE-2026-140229"); eq(r.program, "npm: tar")
        eq(r.url, "https://github.com/advisories/GHSA-9239-v992-p74f")
        contains(r.content, "## Affected packages"); contains(r.content, "npm: tar")
        truthy(Storage.validReportId(r.id))
    end)

    it("reads the next-page cursor from the Link header and validates it", function()
        local link = '<https://api.github.com/advisories?per_page=25&after=Y3Vyc29y_1%3D>; rel="next", <https://api.github.com/advisories?before=x>; rel="prev"'
        eq(Ghsa.nextCursor(link), "Y3Vyc29y_1%3D")
        eq(Ghsa.nextCursor('<https://x/?after=bad value>; rel="next"'), nil)
        eq(Ghsa.nextCursor(nil), nil)
        local g = Ghsa.new(httpFor({ [GHSA] = ok(env.fixture("ghsa_advisories.json"), { link = link }) }))
        eq(assert(g:getLatestReports()).next_cursor, "Y3Vyc29y_1%3D")
        eq(select(2, g:getLatestReports({ cursor = "a b; DROP" })).kind, "invalid_input")
    end)

    it("passes the severity filter to the server and rejects unknown values", function()
        local log = {}
        local g = Ghsa.new(httpFor({ [GHSA] = ok("[]") }, log))
        assert(g:searchReports({ severities = { "critical" } }))
        contains(log[1], "severity=critical")
        eq(select(2, g:_page("urgent")).kind, "invalid_input")
    end)

    it("maps 403 to a rate-limit error and flags unexpected formats", function()
        local g = Ghsa.new(httpFor({ [GHSA] = { status = 403, headers = {}, body = "{}" } }))
        local _, err = g:getLatestReports()
        eq(err.kind, "rate_limited")
        local bad = Ghsa.new(httpFor({ [GHSA] = ok('[{"nope":1},{"x":2}]') }))
        eq(select(2, bad:getLatestReports()).kind, "api_changed")
        local notjson = Ghsa.new(httpFor({ [GHSA] = ok("<html>blocked</html>") }))
        truthy(select(2, notjson:getLatestReports()))
    end)

    it("rejects advisories whose URL or id is not the canonical GitHub form", function()
        eq(Report.fromAdvisory({ ghsa_id = "GHSA-aaaa-bbbb-cccc", summary = "s", html_url = "https://evil.example/x" }), nil)
        eq(Report.fromAdvisory({ ghsa_id = "../../etc", summary = "s", html_url = "https://github.com/advisories/GHSA-aaaa-bbbb-cccc" }), nil)
        truthy(Report.fromAdvisory({ ghsa_id = "GHSA-aaaa-bbbb-cccc", summary = "s", html_url = "https://github.com/advisories/GHSA-aaaa-bbbb-cccc" }))
    end)
end)

describe("Feed provider (Project Zero Atom, PortSwigger RSS)", function()
    local function feed(id, name, url, fixture)
        return FeedProvider.new(httpFor({ [url] = ok(env.fixture(fixture)) }), { id = id, name = name, url = url })
    end

    it("lists Project Zero posts with full converted content", function()
        local p = feed("projectzero", "Google Project Zero", "https://projectzero.google/feed.xml", "feed_projectzero.xml")
        local page = assert(p:getLatestReports())
        eq(#page.reports, 3); eq(page.next_cursor, nil)
        local r = page.reports[1]
        eq(r.provider, "projectzero"); eq(r.program, "Google Project Zero")
        truthy(Storage.validReportId(r.id), r.id); truthy(#r.content > 500)
        eq(r.content:find("<p>", 1, true), nil)
    end)

    it("PortSwigger posts say honestly that only an excerpt is available", function()
        local p = feed("portswigger", "PortSwigger Research", "https://portswigger.net/research/rss", "feed_portswigger.xml")
        local r = assert(p:getLatestReports()).reports[1]
        contains(r.content, "Only an excerpt is published in the feed")
        contains(r.content, r.url)
    end)

    it("surfaces captcha pages and network errors instead of empty lists", function()
        local p = FeedProvider.new(httpFor({ ["https://portswigger.net/"] = ok("<html>captcha</html>") }),
            { id = "portswigger", name = "PS", url = "https://portswigger.net/research/rss" })
        eq(select(2, p:getLatestReports()).kind, "api_changed")
        local down = FeedProvider.new(httpFor({ ["https://portswigger.net/"] = function() return nil, { kind = "network", message = "down", is_pwnreader_error = true } end }),
            { id = "portswigger", name = "PS", url = "https://portswigger.net/research/rss" })
        eq(select(2, down:getLatestReports()).kind, "network")
    end)

    it("refuses to be configured with a non-HTTPS feed URL", function()
        falsy(pcall(FeedProvider.new, httpFor({}), { id = "x", name = "x", url = "http://insecure.example/feed" }))
    end)

    it("the exact-host allowlist blocks redirects to other hosts", function()
        local p = FeedProvider.new(httpFor({ ["https://portswigger.net/"] = { status = 302, headers = { location = "https://evil.example/feed" }, body = "" } }),
            { id = "portswigger", name = "PS", url = "https://portswigger.net/research/rss" })
        local _, err = p:getLatestReports()
        truthy(err); eq(err.kind, "forbidden_url")
    end)
end)

describe("Source service: enablement, cache, dedupe, local search", function()
    local function service(routes, now)
        local storage = Storage.new(env.tempDir() .. "/src", env.newFs())
        local http = httpFor(routes)
        local providers = { ghsa = Ghsa.new(http),
            projectzero = FeedProvider.new(http, { id = "projectzero", name = "Google Project Zero", url = "https://projectzero.google/feed.xml" }) }
        local hackerone = { search = function() return { reports = { { id = "1", provider = "hackerone", title = "H1 report", url = "https://hackerone.com/reports/1", disclosed_at = "2026-01-01" } } } end }
        return Sources.new{ catalog = Config.SOURCES, providers = providers, storage = storage, hackerone = hackerone,
            now = now or function() return 1000 end }, storage
    end

    it("only HackerOne is on by default; toggles persist; the last source cannot be disabled", function()
        local s, storage = service({})
        local on = {}
        for _, c in ipairs(s:enabledList()) do on[#on + 1] = c.id end
        eq(table.concat(on, ","), "hackerone")
        assert(s:setEnabled("ghsa", true)); truthy(s:isEnabled("ghsa"))
        local again = Sources.new{ catalog = Config.SOURCES, providers = {}, storage = storage, hackerone = {} }
        truthy(again:isEnabled("ghsa")); falsy(again:isEnabled("projectzero"))
        assert(s:setEnabled("ghsa", false))
        local _, err = s:setEnabled("hackerone", false)
        eq(err.kind, "invalid_input"); truthy(s:isEnabled("hackerone"))
        eq(select(2, s:setEnabled("nope", true)).kind, "invalid_input")
        eq(select(2, s:setEnabled("ghsa", "yes")).kind, "invalid_input")
    end)

    it("ignores a corrupt settings file and falls back to defaults", function()
        local s, storage = service({})
        storage:writeAtomic("sources.json", "{broken")
        truthy(s:isEnabled("hackerone")); falsy(s:isEnabled("ghsa"))
    end)

    it("serves the last good first page from cache when the source is unreachable", function()
        local calls = 0
        local s = service({ [GHSA] = function()
            calls = calls + 1
            if calls == 1 then return ok(env.fixture("ghsa_advisories.json")) end
            return nil, { kind = "network", message = "down", is_pwnreader_error = true }
        end })
        local live = assert(s:fetch("ghsa", {}, nil))
        eq(#live.reports, 3); falsy(live.from_cache)
        local cached = assert(s:fetch("ghsa", {}, nil))
        truthy(cached.from_cache); eq(#cached.reports, 3); eq(cached.cached_at, 1000)
        falsy(cached.reports[1].content, "cache keeps list data only, not article bodies")
    end)

    it("no cache and no network is a real error, not an empty list", function()
        local s = service({ [GHSA] = function() return nil, { kind = "network", message = "down", is_pwnreader_error = true } end })
        local page, err = s:fetch("ghsa", {}, nil)
        eq(page, nil); eq(err.kind, "network")
    end)

    it("merges enabled sources newest first, reports per-source failures and de-duplicates", function()
        local s = service({
            [GHSA] = ok(env.fixture("ghsa_advisories.json")),
            ["https://projectzero.google/"] = function() return nil, { kind = "timeout", message = "slow", is_pwnreader_error = true } end })
        assert(s:setEnabled("ghsa", true)); assert(s:setEnabled("projectzero", true))
        local all = assert(s:fetchAll({}))
        eq(#all.reports, 4, "1 HackerOne + 3 advisories")
        eq(#all.warnings, 1); eq(all.warnings[1].source, "projectzero"); eq(all.warnings[1].err.kind, "timeout")
        local dates = {}
        for _, r in ipairs(all.reports) do dates[#dates + 1] = r.disclosed_at or "" end
        for i = 2, #dates do truthy(dates[i - 1] >= dates[i], "newest first") end
        local dup = Sources.dedupe({ { id = "a", cve_ids = { "CVE-1-1" }, url = "u1" }, { id = "b", cve_ids = { "CVE-1-1" }, url = "u2" },
            { id = "c", url = "https://x/p/" }, { id = "d", url = "https://X/p#frag" } })
        eq(#dup, 2); eq(dup[1].id, "a"); eq(dup[2].id, "c")
    end)

    it("all sources failing returns the first error", function()
        local s = service({})
        assert(s:setEnabled("ghsa", true))
        s.hackerone = { search = function() return nil, { kind = "network", message = "x", is_pwnreader_error = true } end }
        assert(s:setEnabled("hackerone", false))
        eq(select(2, s:fetchAll({})).kind, "not_found")
    end)

    it("local keyword filter needs all words and searches title/program/CWE/CVE", function()
        local list = { { title = "tar path traversal", program = "npm: tar", cwe = "CWE-22" }, { title = "istio auth", program = "go: istio", cve_ids = { "CVE-2026-1" } } }
        eq(#Sources.localFilter(list, { "tar", "traversal" }), 1)
        eq(#Sources.localFilter(list, { "cve-2026" }), 1)
        eq(#Sources.localFilter(list, { "tar", "istio" }), 0)
        eq(#Sources.localFilter(list, {}), 2); eq(#Sources.localFilter(list, nil), 2)
    end)

    it("details for non-HackerOne ids re-reads the source and says so when the item left the feed", function()
        local s = service({ [GHSA] = ok(env.fixture("ghsa_advisories.json")) })
        local r = assert(s:details("ghsa-9239-v992-p74f"))
        contains(r.content, "Affected packages")
        eq(select(2, s:details("ghsa-aaaa-bbbb-cccc")).kind, "not_found")
        eq(select(2, s:details("zzz-1")).kind, "unsupported")
    end)
end)
