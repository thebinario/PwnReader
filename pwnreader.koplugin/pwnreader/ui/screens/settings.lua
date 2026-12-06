-- Settings: grouped rows. Each row's value is shown before the chevron; tapping toggles/cycles or opens.
-- m = { ctx, title, sections = { {title, rows = { {label, value, action, arg} }} } }
local Layout = require("pwnreader/ui/layout")

local Settings = {}

function Settings.build(m)
    local b, nav = Layout.frame(m.ctx, m.title, "settings")
    local gy = 180
    for _, sec in ipairs(m.sections) do
        b:text(20, gy + 15, sec.title, 14, { bold = true, fill = "#555" })
        for i, r in ipairs(sec.rows) do
            local y = gy + 49 + (i - 1) * 45
            b:text(20, y, r.label, 20, { max_w = 380 })
            b:text(580, y, (r.value and (r.value .. " ") or "") .. "›", 22, { anchor = "end", max_w = 180 })
            b:line(20, y + 12, 580, y + 12, "#bbb")
            b:zone(20, y - 28, 560, 44, r.action, r.arg)
        end
        gy = gy + 61 + (#sec.rows - 1) * 45 + 19
    end
    nav()
    return b:model()
end

return Settings
