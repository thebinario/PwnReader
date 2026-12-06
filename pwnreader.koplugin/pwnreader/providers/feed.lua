-- RSS/Atom provider for a curated, fixed set of public cybersecurity blogs (no user-supplied URLs, so the
-- exact-host allowlist stays closed). One instance per feed. Feeds have no server-side search or paging.
local Provider = require("pwnreader/providers/provider")
local Errors = require("pwnreader/core/errors")
local Feed = require("pwnreader/domain/feed")
local Report = require("pwnreader/domain/report")

local FeedProvider = {}
FeedProvider.__index = FeedProvider
setmetatable(FeedProvider, { __index = Provider })

-- cfg = { id = "projectzero", name = "Project Zero", url = "https://...", max_bytes, max_entries }
function FeedProvider.new(http, cfg)
    assert(type(cfg.id) == "string" and type(cfg.url) == "string" and cfg.url:match("^https://"), "invalid feed config")
    return setmetatable({ name = cfg.id, http = http, cfg = cfg }, FeedProvider)
end

function FeedProvider:getCapabilities()
    return { getLatestReports = true }
end

function FeedProvider:getLatestReports()
    local resp, err = self.http:get(self.cfg.url, { ["Accept"] = "application/atom+xml, application/rss+xml, application/xml, text/xml" },
        self.cfg.max_bytes or 2 * 1024 * 1024)
    if not resp then return nil, err end
    local feed, perr = Feed.parse(resp.body, { max_entries = self.cfg.max_entries or 20 })
    if not feed then return nil, perr end
    local reports = {}
    for _, e in ipairs(feed.entries) do
        local r = Report.fromFeedEntry(e, { id = self.cfg.id, name = self.cfg.name })
        if r then reports[#reports + 1] = r end
    end
    if #feed.entries > 0 and #reports == 0 then
        return nil, Errors.new(Errors.KIND.API_CHANGED, self.cfg.name .. " feed has an unexpected format")
    end
    return { reports = reports, next_cursor = nil, total = #reports, total_exact = true }
end

return FeedProvider
