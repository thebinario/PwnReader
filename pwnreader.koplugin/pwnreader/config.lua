-- Static configuration and constants. Nothing here touches the filesystem or network.

-- Single source of truth for the plugin version (scripts/bump-version.sh updates it and _meta.lua).
local VERSION = "0.2.0"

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
        -- `total_count` saturates at this value (the real count is then unknown).
        MAX_RESULTS = 10000,
        -- Anonymous search serves only the first 50 results of any query (hasNextPage turns false
        -- there; verified 2026-12-06). Used for the on-screen explanation, not to override the server.
        PUBLIC_WINDOW = 50,
        MAX_LOADED = 500,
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
