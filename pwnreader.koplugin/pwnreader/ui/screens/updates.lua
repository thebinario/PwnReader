-- Updates: the native updater (check, download, install, release notes, restore) in the new look.
-- m = { ctx, title, installed_label, installed, status_line, button, heading, heading_right,
--   rows = { {label, value, action} } }
local Layout = require("pwnreader/ui/layout")

local Updates = {}

function Updates.build(m)
    local b, nav = Layout.frame(m.ctx, m.title, "updates")
    b:rect(20, 185, 560, 155, { stroke = "#888" })
    b:text(300, 221, m.installed_label, 16, { anchor = "middle" })
    b:text(300, 271, m.installed, 42, { bold = true, anchor = "middle" })
    b:text(300, 311, m.status_line, 18, { anchor = "middle", max_w = 520 })

    b:rect(20, 360, 560, 48, { fill = "#222" })
    b:text(300, 391, m.button, 20, { anchor = "middle", fill = "white" })
    b:zone(20, 360, 560, 48, "check")

    b:text(20, 456, m.heading, 24, { bold = true, max_w = 360 })
    if m.heading_right then b:text(580, 456, m.heading_right, 16, { anchor = "end", fill = "#555", max_w = 200 }) end
    b:line(20, 475, 580, 475, "#aaa")

    local pitch = #m.rows > 4 and 46 or 54
    for i, r in ipairs(m.rows) do
        local y = 516 + (i - 1) * pitch
        b:text(20, y, r.label .. "  ›", 20)
        if r.value then b:text(580, y, r.value, 18, { anchor = "end", fill = "#555" }) end
        b:zone(20, y - 28, 560, pitch - 4, r.action, r.arg)
    end
    nav()
    return b:model()
end

return Updates
