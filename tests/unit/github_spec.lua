local GitHub = require("pwnreader/providers/github")
local Pkg = require("helpers.releasepkg")
local Json = require("helpers.json")

local function provider(routes)
    local http = Pkg.http(routes)
    return GitHub.new(http, { repo = Pkg.REPO }), http
end
local function latestRoute(rel) return { [Pkg.apiUrl("/latest")] = Json.encode(rel.api) } end

describe("GitHub provider", function()
    it("selects exactly the official assets of the latest release", function()
        local rel = Pkg.release("0.4.0", { extra_assets = {
            { name = "Source code (zip)", size = 9, browser_download_url = "https://github.com/x/y/archive/v0.4.0.zip" } } })
        local gh = provider(latestRoute(rel))
        local r = assert(gh:latest(false))
        eq(r.version, "0.4.0"); eq(r.tag, "v0.4.0"); truthy(r.installable); falsy(r.prerelease)
        eq(r.assets.zip.name, "PwnReader-v0.4.0.zip")
        eq(r.assets.sha256.name, "PwnReader-v0.4.0.zip.sha256")
        eq(r.assets.manifest.name, "release-manifest.json")
        eq(r.assets.zip.size, #rel.zip)
        contains(r.notes, "Notes for 0.4.0")
    end)

    it("marks releases missing the ZIP, checksum or manifest as not installable", function()
        for _, opt in ipairs({ { no_zip = true }, { no_checksum = true }, { no_manifest = true } }) do
            local gh = provider(latestRoute(Pkg.release("0.4.0", opt)))
            local r = assert(gh:latest(false))
            falsy(r.installable); contains(r.reason, "missing")
        end
    end)

    it("ignores assets whose download URL is not the project's release URL", function()
        local rel = Pkg.release("0.4.0")
        for _, a in ipairs(rel.api.assets) do a.browser_download_url = "https://evil.example/" .. a.name end
        local r = assert(provider(latestRoute(rel)):latest(false))
        falsy(r.installable)
        local rel2 = Pkg.release("0.4.0")
        rel2.api.assets[1].browser_download_url = rel2.api.assets[1].browser_download_url:gsub("thebinario", "someone-else")
        falsy(assert(provider(latestRoute(rel2)):latest(false)).installable)
    end)

    it("rejects look-alike names, wrong tags and non-SemVer tags", function()
        local rel = Pkg.release("0.4.0")
        rel.api.assets[1].name = "PwnReader-v0.4.1.zip"
        falsy(assert(provider(latestRoute(rel)):latest(false)).installable)
        local bad = Pkg.release("0.4.0"); bad.api.tag_name = "latest"
        local r, err = provider(latestRoute(bad)):latest(false)
        eq(r, nil); eq(err.kind, "api_changed")
        bad.api.tag_name = "v1.2"
        eq(select(2, provider(latestRoute(bad)):latest(false)).kind, "api_changed")
    end)

    it("never offers pre-releases unless asked, and picks the highest SemVer when asked", function()
        local stable, rc, older = Pkg.release("0.4.0"), Pkg.release("0.4.1-rc.1", { prerelease = true }), Pkg.release("0.3.9")
        local routes = latestRoute(rc)       -- even if /latest returned a pre-release it is refused
        local gh = provider(routes)
        local r, err = gh:latest(false)
        eq(r, nil); eq(err, nil)
        routes[Pkg.apiUrl("?per_page=20")] = Json.encode({ stable.api, rc.api, older.api })
        local pick = assert(gh:latest(true))
        eq(pick.version, "0.4.1-rc.1"); truthy(pick.prerelease)
        routes[Pkg.apiUrl("?per_page=20")] = Json.encode({ older.api, stable.api })
        eq(assert(gh:latest(true)).version, "0.4.0")
    end)

    it("skips drafts and reports no release on 404", function()
        local d = Pkg.release("0.4.0", { draft = true })
        local gh = provider({ [Pkg.apiUrl("?per_page=20")] = Json.encode({ d.api }) })
        eq(gh:latest(true), nil)
        local r, err = provider({}):latest(false)
        eq(r, nil); eq(err, nil)
    end)

    it("maps API failures to clear errors", function()
        local E = require("pwnreader/core/errors")
        local gh = provider({ [Pkg.apiUrl("/latest")] = { err = E.new("http", "HTTP 403", { status = 403 }) } })
        local _, err = gh:latest(false)
        eq(err.kind, "rate_limited"); contains(E.describe(err), "GitHub")
        gh = provider({ [Pkg.apiUrl("/latest")] = { err = E.new("rate_limited", "HTTP 429") } })
        eq(select(2, gh:latest(false)).service, "GitHub")
        gh = provider({ [Pkg.apiUrl("/latest")] = { err = E.new("network", "down") } })
        eq(select(2, gh:latest(false)).kind, "network")
        gh = provider({ [Pkg.apiUrl("/latest")] = "<html>not json</html>" })
        eq(select(2, gh:latest(false)).kind, "invalid_response")
        gh = provider({ [Pkg.apiUrl("/latest")] = Json.encode({ unexpected = true }) })
        eq(select(2, gh:latest(false)).kind, "api_changed")
    end)

    it("truncates huge release notes and flags size limits", function()
        local rel = Pkg.release("0.4.0", { body = string.rep("n", 50000) })
        local r = assert(provider(latestRoute(rel)):latest(false))
        truthy(#r.notes < 6100)
        local huge = Pkg.release("0.4.0", { zip = string.rep("z", 10) })
        huge.api.assets[1].size = 99 * 1024 * 1024
        falsy(assert(provider(latestRoute(huge)):latest(false)).installable)
    end)

    it("downloads only URLs it built for the configured repository", function()
        local rel = Pkg.release("0.4.0")
        local gh = provider(rel.assets)
        local r = assert(gh:latest(false) or provider(latestRoute(rel)):latest(false))
        local gh2 = provider(Pkg.release("0.4.0").assets)
        local body = assert(gh2:download(r.assets.zip))
        eq(body, rel.zip)
        local _, err = gh2:download({ url = "https://evil.example/x.zip", size = 1 })
        eq(err.kind, "forbidden_url")
        _, err = gh2:download({ url = "https://github.com/other/repo/releases/download/v1/x.zip", size = 1 })
        eq(err.kind, "forbidden_url")
    end)

    it("is restricted to exact GitHub hosts by the updater's HTTP policy", function()
        local Http = require("pwnreader/core/http")
        local Config = require("pwnreader/config")
        for _, h in ipairs({ "api.github.com", "github.com", "objects.githubusercontent.com" }) do
            truthy(Http.hostAllowed(h, Config.UPDATE.HOSTS, true))
        end
        for _, h in ipairs({ "raw.githubusercontent.com", "evil.github.com", "gist.github.com", "github.com.evil.io",
            "hackerone.com" }) do
            falsy(Http.hostAllowed(h, Config.UPDATE.HOSTS, true), h)
        end
    end)
end)
