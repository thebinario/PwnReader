-- Discover: the real HackerOne feed/search as a minimalist, paged list.
-- m = { ctx, title, filters_label, chips = { {id,label,active} }, rows = { {severity_label, bounty, title,
--   provider, status = "unread"|"reading"|"read", date} }, page, pages, more, density = "comfortable"|"compact",
--   show_date, empty = string|nil, retry = bool, left_note, right_note }
local Layout = require("pwnreader/ui/layout")

local Discover = {}

Discover.PAGE_ROWS = { comfortable = 5, compact = 7 }

function Discover.build(m)
    local b, nav = Layout.frame(m.ctx, m.title, "discover", { title_max_w = m.source_label and 130 or (m.search_label and 230 or nil),
        title_actions = { { label = m.filters_label, action = "filters", w = 100 },
            m.search_label and { label = m.search_label, action = "search", w = 90 } or nil,
            m.source_label and { label = m.source_label, action = "source", w = 140 } or nil } })

    local x = 20
    for _, chip in ipairs(m.chips) do
        if chip.active then
            b:rect(x, 174, 137, 38, { fill = "#222", stroke = "#777" })
            b:text(x + 68, 199, chip.label, 18, { anchor = "middle", fill = "white" })
        else
            b:rect(x, 174, 137, 38, { stroke = "#777" })
            b:text(x + 68, 199, chip.label, 18, { anchor = "middle", fill = "#222" })
        end
        b:zone(x, 174, 137, 38, "chip", chip.id)
        x = x + 141
    end

    local compact = m.density == "compact"
    local pitch = compact and 64 or 89
    for i, r in ipairs(m.rows) do
        local y = 230 + (i - 1) * pitch
        local unread = r.status ~= "read"
        b:rect(20, y, 5, compact and 56 or 75, { fill = unread and "#222" or "#888" })
        b:text(37, y + 16, r.severity_label, 14, { bold = true })
        if r.bounty then b:text(580, y + 16, r.bounty, 18, { anchor = "end" }) end
        local status_text
        if r.status == "read" then
            status_text = "✓ Read" .. ((m.show_date and r.date) and (" · " .. r.date) or "")
        elseif r.status == "reading" then
            status_text = m.labels and m.labels.reading or "Reading"
        end
        if compact then
            b:text(37, y + 40, r.title, 20, { bold = r.status == "unread", max_w = status_text and 360 or 540 })
            if status_text then b:text(580, y + 40, status_text, 15, { anchor = "end" })
            elseif r.status == "unread" then b:circle(572, y + 35, 5, { fill = "#222", deco = true }) end
            b:line(20, y + 56, 580, y + 56, "#aaa")
        else
            b:text(37, y + 44, r.title, 22, { bold = r.status == "unread", max_w = 543 })
            b:text(37, y + 70, r.provider or "", 16, { fill = "#555", max_w = status_text and 300 or 480 })
            if status_text then b:text(580, y + 70, status_text, 15, { anchor = "end" })
            elseif r.status == "unread" then b:circle(572, y + 64, 6, { fill = "#222", deco = true }) end
            b:line(20, y + 83, 580, y + 83, "#aaa")
        end
        b:zone(20, y - 4, 560, pitch - 2, "open", i)
    end

    if #m.rows == 0 then
        b:text(300, 300, m.empty or "", 20, { anchor = "middle", max_w = 520 })
        if m.retry then b:zone(20, 270, 560, 60, "reload") end
    end

    b:text(300, 697, string.format("‹        %d / %d%s        ›", m.page, m.pages, m.more and "+" or ""), 20, { anchor = "middle" })
    b:zone(120, 668, 180, 44, "prev")
    b:zone(300, 668, 180, 44, "next")
    if m.left_note then b:text(20, 697, m.left_note, 13, { fill = "#555", max_w = 200 }) end
    if m.right_note then b:text(580, 697, m.right_note, 13, { anchor = "end", fill = "#555", max_w = 100 }) end
    nav()
    return b:model()
end

return Discover
