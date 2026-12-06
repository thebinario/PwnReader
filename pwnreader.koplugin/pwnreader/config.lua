-- Static configuration and constants. Nothing here touches the filesystem or network.

-- Single source of truth for the plugin version (scripts/bump-version.sh updates it and _meta.lua).
local VERSION = "0.1.0"

return {
    NAME = "PwnReader",
    SLOGAN = "Read. Learn. Pwn.",
    VERSION = VERSION,
    USER_AGENT = "PwnReader/" .. VERSION .. " (KOReader plugin)",

    -- Only these hosts (and their subdomains) may be contacted.
    ALLOWED_HOSTS = { "hackerone.com" },

    HACKERONE = {
        GRAPHQL_URL = "https://hackerone.com/graphql",
        REPORT_URL = "https://hackerone.com/reports/%s.json",
        PAGE_SIZE = 25,
        -- HackerOne's search index refuses to page beyond 10000 results.
        MAX_RESULTS = 10000,
    },

    HTTP = {
        MAX_RETRIES = 2,
        BASE_DELAY = 1,         -- seconds, doubled each retry
        MAX_DELAY = 30,         -- cap for backoff and Retry-After
        MAX_REDIRECTS = 3,
        BLOCK_TIMEOUT = 15,
        TOTAL_TIMEOUT = 60,
        MAX_LIST_BYTES = 2 * 1024 * 1024,
        MAX_REPORT_BYTES = 8 * 1024 * 1024,
    },

    -- Subdirectory of KOReader's data dir used for all plugin state.
    DATA_SUBDIR = "pwnreader",
}
