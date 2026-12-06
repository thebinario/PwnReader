-- Library: reading stats, the report in progress and entry points to the personal lists.
-- m = { ctx, title, stats = { {value,label,action} x3 }, heading_continue, continue = { line, title, percent }|nil,
--   none_text, show_progress, rows = { {label, action} x3 } }
local Layout = require("pwnreader/ui/layout")

local MyLibrary = {}

function MyLibrary.build(m)
    local b, nav = Layout.frame(m.ctx, m.title, "library")

    for i, s in ipairs(m.stats) do
        local x = 20 + (i - 1) * 189
        b:rect(x, 185, 182, 105, { stroke = "#999" })
        b:text(x + 91, 235, tostring(s.value), 34, { bold = true, anchor = "middle" })
        b:text(x + 91, 265, s.label, 18, { anchor = "middle" })
        b:zone(x, 185, 182, 105, s.action)
    end

    b:text(20, 330, m.heading_continue, 24, { bold = true })
    b:rect(20, 350, 560, 116, { stroke = "#888" })
    local c = m.continue
    if c then
        b:text(35, 380, c.line, 15, { max_w = 530 })
        b:text(35, 411, c.title, 23, { bold = true, max_w = 530 })
        if m.show_progress and c.percent then
            b:rect(35, 439, 425, 6, { fill = "#ccc" })
            b:rect(35, 439, math.floor(425 * c.percent / 100 + 0.5), 6, { fill = Layout.INK })
            b:text(565, 449, c.percent .. "%", 18, { anchor = "end" })
        end
        b:zone(20, 350, 560, 116, "continue")
    else
        b:text(300, 415, m.none_text, 20, { anchor = "middle", fill = "#555", max_w = 520 })
    end

    local ys = { 510, 575, 640 }
    for i, r in ipairs(m.rows) do
        local y = ys[i]
        b:text(20, y, r.label, 23)
        b:text(580, y, "›", 23, { anchor = "end" })
        b:line(20, y + 19, 580, y + 19, "#aaa")
        b:zone(20, y - 30, 560, 54, r.action)
    end
    nav()
    return b:model()
end

return MyLibrary
