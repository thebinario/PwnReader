local env = require("helpers.env")
local Json = require("helpers.json")
local Http = require("pwnreader/core/http")
local HackerOne = require("pwnreader/providers/hackerone")
local Storage = require("pwnreader/core/storage")
local Library = require("pwnreader/services/library_service")
local ReportService = require("pwnreader/services/report_service")

-- Fake HackerOne served from real, sanitized fixtures; exercises provider+http+export+storage.
local function setup(overrides)
    local requests = {}
    local http = Http.new({ sleep = function() end, transport = function(req)
        requests[#requests + 1] = req
        if overrides and overrides[req.url] then return overrides[req.url](req) end
        if req.url == "https://hackerone.com/graphql" then
            return { status = 200, headers = {}, body = env.fixture("hackerone_search_page1.json") }
        elseif req.url == "https://hackerone.com/reports/3757841.json" then
            return { status = 200, headers = {}, body = env.fixture("hackerone_report_ssrf.json") }
        end
        return { status = 404, headers = {}, body = "" }
    end })
    local storage = Storage.new(env.tempDir() .. "/svc", env.newFs())
    local library = Library.new(storage)
    return ReportService.new(HackerOne.new(http), library, storage), storage, library, requests
end

describe("ReportService end to end", function()
    it("lists, fetches details, downloads and registers a report offline", function()
        local svc, storage, library, requests = setup()
        local page = assert(svc:latest())
        eq(#page.reports, 3)
        local first = page.reports[1]
        falsy(library:isDownloaded(first.id))

        local path = assert(svc:download(first.id, first))
        eq(path, storage.base_dir .. "/3757841.epub")
        local epub = env.readFile(path)
        eq(epub:sub(1, 4), "PK\3\4"); contains(epub, "application/epub+zip"); contains(epub, "SSRF")
        truthy(library:isDownloaded(first.id))
        eq(library:list()[1].title, first.title)

        -- Reading offline needs no further requests.
        local before = #requests
        eq(library:epubPath(first.id), path)
        eq(#requests, before)
    end)

    it("removes a download", function()
        local svc, storage, library = setup()
        local first = assert(svc:latest()).reports[1]
        assert(svc:download(first.id, first))
        assert(svc:remove(first.id))
        falsy(library:isDownloaded(first.id)); falsy(storage:exists("3757841.epub"))
    end)

    it("fails cleanly offline and leaves no partial files", function()
        local svc, storage, library = setup({
            ["https://hackerone.com/reports/3757841.json"] = function()
                return nil, { kind = "network", message = "down", is_pwnreader_error = true }
            end })
        local r, err = svc:download("3757841", nil)
        falsy(r); eq(err.kind, "network")
        falsy(storage:exists("3757841.epub")); falsy(library:isDownloaded("3757841"))
    end)

    it("refuses to download a report with no public body", function()
        local doc = Json.decode(env.fixture("hackerone_report_ssrf.json"))
        doc.visibility = "no-content"
        local svc, storage = setup({ ["https://hackerone.com/reports/3757841.json"] = function()
            return { status = 200, headers = {}, body = Json.encode(doc) } end })
        local r, err = svc:download("3757841", nil)
        falsy(r); eq(err.kind, "not_found"); falsy(storage:exists("3757841.epub"))
    end)

    it("does not write a file when the server returns hostile content type", function()
        local svc, storage = setup({ ["https://hackerone.com/reports/3757841.json"] = function()
            return { status = 200, headers = {}, body = "<html>captcha</html>" } end })
        local r, err = svc:download("3757841", nil)
        falsy(r); eq(err.kind, "invalid_response"); falsy(storage:exists("3757841.epub"))
    end)
end)
