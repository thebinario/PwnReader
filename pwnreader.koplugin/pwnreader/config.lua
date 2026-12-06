-- Static configuration and constants. Nothing here touches the filesystem or network.

-- Single source of truth for the plugin version (scripts/bump-version.sh updates it and _meta.lua).
local VERSION = "0.3.1"

return {
    NAME = "PwnReader",
    SLOGAN = "Read. Learn. Pwn.",
    VERSION = VERSION,
    USER_AGENT = "PwnReader/" .. VERSION .. " (KOReader plugin)",

    -- Only these hosts (and their subdomains) may be contacted.
    ALLOWED_HOSTS = { "hackerone.com" },

    -- Report sources. Non-HackerOne sources are OFF until the user enables them (Settings > Report providers).
    -- Hosts below are contacted only for an enabled source and only with the exact-host allowlist.
    SOURCES = {
        { id = "hackerone", name = "HackerOne", short = "Discover", default_enabled = true },
        { id = "ghsa", name = "GitHub Security Advisories", short = "Advisories", default_enabled = false,
          note = "reviewed advisories; severity filter on the server, keyword search on loaded items" },
        { id = "projectzero", name = "Google Project Zero", short = "Project Zero", default_enabled = false,
          url = "https://projectzero.google/feed.xml", host = "projectzero.google", max_bytes = 1536 * 1024,
          report_prefix = "pz" },
        { id = "portswigger", name = "PortSwigger Research", short = "PortSwigger", default_enabled = false,
          url = "https://portswigger.net/research/rss", host = "portswigger.net", max_bytes = 512 * 1024,
          report_prefix = "ps", note = "the feed publishes excerpts only" },
    },
    SOURCE_HOSTS = { "api.github.com", "projectzero.google", "portswigger.net" },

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

    -- Version of the on-disk data layout (library index, settings). Bump only with a migration.
    DATA_SCHEMA = 1,

    -- Native updater. The repository is fixed: updates are only ever taken from this project's
    -- published GitHub Releases (never from branches or "Source code" archives).
    UPDATE = {
        REPO = "thebinario/PwnReader",
        API_BASE = "https://api.github.com",
        -- Exact hosts (no subdomains): API, release download, and GitHub's release asset CDNs.
        HOSTS = { "api.github.com", "github.com", "objects.githubusercontent.com",
            "release-assets.githubusercontent.com" },
        PLUGIN_DIR_NAME = "pwnreader.koplugin",
        MAX_API_BYTES = 1024 * 1024,
        MAX_META_BYTES = 64 * 1024,      -- manifest and checksum files
        MAX_ZIP_BYTES = 4 * 1024 * 1024,
        MAX_NOTES_CHARS = 6000,
        CHECK_INTERVAL = 24 * 3600,      -- minimum seconds between automatic checks
        DEFAULT_SETTINGS = { check_on_startup = false, include_prereleases = false, keep_backup = true },
    },

    -- Subdirectory of KOReader's data dir used for all plugin state.
    DATA_SUBDIR = "pwnreader",
}
