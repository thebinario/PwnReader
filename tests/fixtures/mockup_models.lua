-- TEST-ONLY: the illustrative data shown in the approved mockups (docs/design/*.svg), as screen models.
-- Used by the fidelity test and by scripts/render_preview.py. Production screens show real data.
local M = {}

M.ctx = { clock = "13:10", battery = "82%", close = "Close",
    labels = { discover = "Discover", library = "Library", updates = "Updates", settings = "Settings" } }

function M.discover(extra)
    local m = {
        ctx = M.ctx, title = "Discover", filters_label = "Filters ›", page = 1, pages = 24, density = "comfortable",
        show_date = true,
        chips = { { id = "all", label = "All", active = true }, { id = "unread", label = "Unread" },
            { id = "reading", label = "Reading" }, { id = "read", label = "Read" } },
        rows = {
            { severity_label = "CRITICAL", bounty = "$5,000", title = "Account Takeover via OAuth", provider = "HackerOne", status = "unread" },
            { severity_label = "HIGH", bounty = "$5,000", title = "IDOR in User Profile API", provider = "HackerOne", status = "read", date = "06 Dec 2026" },
            { severity_label = "HIGH", bounty = "$5,000", title = "SSRF in Image Upload", provider = "HackerOne", status = "unread" },
            { severity_label = "HIGH", bounty = "$5,000", title = "Stored XSS in Dashboard", provider = "HackerOne", status = "read", date = "06 Dec 2026" },
            { severity_label = "HIGH", bounty = "$5,000", title = "Authentication Bypass", provider = "HackerOne", status = "unread" },
        },
    }
    for k, v in pairs(extra or {}) do m[k] = v end
    return m
end

function M.library()
    return {
        ctx = M.ctx, title = "My Library", heading_continue = "Continue reading", show_progress = true,
        stats = { { value = 24, label = "Read", action = "history" }, { value = 8, label = "Favorites", action = "favorites" },
            { value = 12, label = "Offline", action = "offline" } },
        continue = { line = "HIGH · HACKERONE", title = "SSRF in Image Upload", percent = 65 },
        rows = { { label = "Favorites", action = "favorites" }, { label = "Offline Library", action = "offline" },
            { label = "Reading History", action = "history" } },
    }
end

function M.updates()
    return {
        ctx = M.ctx, title = "Software Update", installed_label = "INSTALLED VERSION", installed = "v0.3.1-rc.2",
        status_line = "✓ Installed successfully", button = "Check for updates", heading = "You're up to date",
        rows = { { label = "Release notes", action = "notes" }, { label = "Restore previous version", action = "restore" } },
    }
end

function M.settings()
    local function r(l) return { label = l, action = "x" } end
    return {
        ctx = M.ctx, title = "Settings",
        sections = {
            { title = "APPEARANCE", rows = { r("List density"), r("Show reading date"), r("Show reading progress") } },
            { title = "LIBRARY", rows = { r("Automatically mark as read"), r("Offline storage") } },
            { title = "CONNECTIVITY", rows = { r("Report providers"), r("Check updates on startup") } },
            { title = "ABOUT", rows = { r("PwnReader v0.3.1-rc.2") } },
        },
    }
end

return M
