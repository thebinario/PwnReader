local env = require("helpers.env")
local Feed = require("pwnreader/domain/feed")
local Report = require("pwnreader/domain/report")
local Storage = require("pwnreader/core/storage")

describe("Feed parser with real RSS/Atom captures", function()
    it("parses the Project Zero Atom feed: titles, links, dates, converted content", function()
        local feed = assert(Feed.parse(env.fixture("feed_projectzero.xml")))
        eq(feed.title, "Project Zero")
        eq(#feed.entries, 3)
        local e = feed.entries[1]
        truthy(e.title:find("VirtualBox", 1, true))
        eq(e.link, "https://projectzero.google/2026/11/virtualbox-process-hardening.html")
        eq(e.published, "2026-11-23T00:00:00-08:00")
        truthy(#e.content > 500)
        eq(e.content:find("<p>", 1, true), nil, "HTML converted to Markdown")
        contains(e.content, "VirtualBox")
    end)

    it("parses the PortSwigger RSS feed (CDATA titles, RFC 822 dates, excerpts)", function()
        local feed = assert(Feed.parse(env.fixture("feed_portswigger.xml")))
        eq(feed.title, "PortSwigger Research")
        eq(#feed.entries, 4)
        local e = feed.entries[1]
        eq(e.title, "HyperText Mischief Language")
        eq(e.link, "https://portswigger.net/research/hypertext-mischief-language")
        eq(e.published, "2026-12-02T14:30:00Z")
        contains(e.summary, "HTML sanitizers")
        eq(e.content, nil)
    end)

    it("normalizes dates and rejects junk", function()
        eq(Feed.normalizeDate("Wed, 02 Dec 2026 14:30:00 GMT"), "2026-12-02T14:30:00Z")
        eq(Feed.normalizeDate("2026-11-23T00:00:00-08:00"), "2026-11-23T00:00:00-08:00")
        eq(Feed.normalizeDate("2026-11-23"), "2026-11-23")
        eq(Feed.normalizeDate("yesterday"), nil); eq(Feed.normalizeDate(nil), nil); eq(Feed.normalizeDate(5), nil)
    end)

    it("rejects non-feeds and empty input, ignores entries without a safe link", function()
        eq(select(2, Feed.parse("")).kind, "invalid_response")
        eq(select(2, Feed.parse("<html><body>captcha</body></html>")).kind, "api_changed")
        eq(select(2, Feed.parse(nil)).kind, "invalid_response")
        local feed = assert(Feed.parse([[<rss><channel><title>t</title>
            <item><title>ok</title><link>https://a.example/1</link></item>
            <item><title>js</title><link>javascript:alert(1)</link></item>
            <item><title>nolink</title></item></channel></rss>]]))
        eq(#feed.entries, 1)
    end)

    it("caps the number and size of entries", function()
        local items = {}
        for i = 1, 50 do items[#items + 1] = "<item><title>t" .. i .. "</title><link>https://a.example/" .. i .. "</link></item>" end
        local feed = assert(Feed.parse("<rss><channel><title>x</title>" .. table.concat(items) .. "</channel></rss>", { max_entries = 7 }))
        eq(#feed.entries, 7)
        local huge = "<rss><channel><item><title>t</title><link>https://a.example/h</link><description>" .. string.rep("a", 5000) .. "</description></item></channel></rss>"
        eq(#assert(Feed.parse(huge, { max_entry_bytes = 1000 })).entries, 0)
    end)

    it("never keeps scripts from feed HTML in the resulting report content", function()
        local feed = assert(Feed.parse([==[<feed xmlns="http://www.w3.org/2005/Atom"><title>f</title><entry><title>x</title>
            <link rel="alternate" href="https://a.example/p"/><id>1</id><content type="html"><![CDATA[<p>safe</p><script>steal()</script>]]></content></entry></feed>]==]))
        eq(feed.entries[1].content, "safe")
    end)
end)

describe("Report ids for the new sources", function()
    it("builds filename-safe, stable ids and accepts only the documented shapes", function()
        local feed = assert(Feed.parse(env.fixture("feed_projectzero.xml")))
        local r = Report.fromFeedEntry(feed.entries[1], { id = "projectzero", name = "Google Project Zero" })
        truthy(Storage.validReportId(r.id), r.id)
        eq(r.id, Report.fromFeedEntry(feed.entries[1], { id = "projectzero", name = "x" }).id)
        for _, ok in ipairs({ "12345", "ghsa-9239-v992-p74f", "pz-0123456789abcdef", "ps-abc" }) do truthy(Storage.validReportId(ok), ok) end
        for _, bad in ipairs({ "", "../x", "a/b", "ghsa-", "-ghsa", "ghsa--x", "GHSA-9239", "ghsa-9239-v992-p74f.", "x y", "1234567890123",
            "pz", "pz-a.b", "pz-a/b", string.rep("a", 70) .. "-b", "ghsa-x-", nil }) do eq(Storage.validReportId(bad), false, tostring(bad)) end
    end)
end)
