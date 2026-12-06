-- Minimalist Security Library: screen layout in the 600x800 design space of the approved mockups
-- (docs/design/*.svg). Pure Lua (no KOReader requires) so it is unit-testable; `ui/canvas.lua` paints
-- the resulting display list with native KOReader drawing primitives and maps taps back to `zones`.
--
-- A screen model is { prims = {...}, zones = {...} }. Primitives (design pixels, text y = baseline):
--   { t = "rect",   x, y, w, h, fill = "#hex"|nil, stroke = "#hex"|nil, sw = n }
--   { t = "line",   x1, y1, x2, y2, stroke = "#hex", sw = n }      (horizontal or vertical only)
--   { t = "circle", cx, cy, r, stroke = "#hex"|nil, fill = "#hex"|nil, sw = n }
--   { t = "text",   x, y, s, size, bold, anchor = "start"|"middle"|"end", fill = "#hex", max_w }
-- Primitives flagged `deco = true` (icons, markers) are not text/structure and are exempt from the
-- mockup comparison test.
local Layout = {}

Layout.W, Layout.H = 600, 800
Layout.INK = "#171717"

local Builder = {}
Builder.__index = Builder

function Layout.new()
    return setmetatable({ prims = {}, zones = {} }, Builder)
end

function Builder:rect(x, y, w, h, o)
    o = o or {}
    self.prims[#self.prims + 1] = { t = "rect", x = x, y = y, w = w, h = h, fill = o.fill, stroke = o.stroke,
        sw = o.sw or 1, deco = o.deco }
end

function Builder:line(x1, y1, x2, y2, stroke, sw, deco)
    self.prims[#self.prims + 1] = { t = "line", x1 = x1, y1 = y1, x2 = x2, y2 = y2, stroke = stroke, sw = sw or 1,
        deco = deco }
end

function Builder:circle(cx, cy, r, o)
    o = o or {}
    self.prims[#self.prims + 1] = { t = "circle", cx = cx, cy = cy, r = r, stroke = o.stroke, fill = o.fill,
        sw = o.sw or 1, deco = o.deco }
end

function Builder:text(x, y, s, size, o)
    o = o or {}
    self.prims[#self.prims + 1] = { t = "text", x = x, y = y, s = s, size = size, bold = o.bold or false,
        anchor = o.anchor or "start", fill = o.fill or Layout.INK, max_w = o.max_w }
end

function Builder:zone(x, y, w, h, action, arg)
    self.zones[#self.zones + 1] = { x = x, y = y, w = w, h = h, action = action, arg = arg }
end

function Builder:model() return { prims = self.prims, zones = self.zones } end

-- Navigation icons (centre cx, cy), drawn from H/V lines, rectangles and circles only.
local function icon(b, name, cx, cy)
    if name == "discover" then
        b:circle(cx, cy, 13, { stroke = "#222", sw = 3, deco = true })
        for i = -5, 4 do b:rect(cx + i, cy - i - 1, 3, 3, { fill = "#222", deco = true }) end -- needle
    elseif name == "library" then
        b:rect(cx - 12, cy - 12, 9, 24, { stroke = "#222", sw = 3, deco = true })
        b:rect(cx + 2, cy - 12, 9, 24, { stroke = "#222", sw = 3, deco = true })
    elseif name == "updates" then
        b:circle(cx, cy, 13, { stroke = "#222", sw = 3, deco = true })
        b:rect(cx + 2, cy + 2, 14, 12, { fill = "#ebebeb", deco = true }) -- gap in the ring
        b:line(cx + 7, cy + 18, cx + 7, cy + 10, "#222", 3, true)
        b:line(cx + 7, cy + 10, cx + 16, cy + 10, "#222", 3, true)
    elseif name == "settings" then
        b:circle(cx, cy, 12, { stroke = "#222", sw = 3, deco = true })
        b:circle(cx, cy, 5, { stroke = "#222", sw = 3, deco = true })
        b:line(cx, cy - 16, cx, cy - 12, "#222", 3, true)
        b:line(cx, cy + 12, cx, cy + 16, "#222", 3, true)
        b:line(cx - 16, cy, cx - 12, cy, "#222", 3, true)
        b:line(cx + 12, cy, cx + 16, cy, "#222", 3, true)
    end
end

Layout.TABS = { "discover", "library", "updates", "settings" }
Layout.TAB_X = { discover = 75, library = 225, updates = 375, settings = 525 }

-- Common frame: background, status bar, brand header, title and bottom navigation.
-- ctx = { clock = "13:10", battery = "82%"|nil, labels = { discover=..., library=..., updates=..., settings=... },
--         close = "Close" }
function Layout.frame(ctx, title, active, opts)
    opts = opts or {}
    local b = Layout.new()
    b:rect(0, 0, 600, 800, { fill = "#f5f5f5" })
    if ctx.clock then b:text(20, 25, ctx.clock, 15) end
    if ctx.battery then b:text(580, 25, ctx.battery, 15, { anchor = "end" }) end
    b:line(20, 35, 580, 35, "#aaa")
    b:rect(20, 49, 46, 46, { fill = Layout.INK })
    b:text(43, 82, "P", 30, { bold = true, anchor = "middle", fill = "white" })
    b:text(80, 78, "pwnreader.", 35, { bold = true })
    b:text(82, 100, "READ. LEARN. PWN.", 13)
    b:line(20, 117, 580, 117, "#222", 2)
    b:text(580, 80, ctx.close or "Close", 18, { anchor = "end", fill = "#555" })
    b:zone(440, 40, 150, 66, "close")
    b:text(20, 155, title, 28, { bold = true, max_w = opts.title_max_w })
    -- Right-aligned actions on the title row, rightmost first: { {label, action, w}, ... }
    local right = 580
    for _, a in ipairs(opts.title_actions or {}) do
        b:text(right, 155, a.label, 20, { anchor = "end" })
        b:zone(right - a.w, 128, a.w + 10, 40, a.action)
        right = right - a.w - 14
    end
    return b, function() Layout.nav(b, ctx, active) end
end

function Layout.nav(b, ctx, active)
    b:rect(0, 712, 600, 88, { fill = "#ebebeb" })
    b:line(0, 712, 600, 712, "#222", 2)
    b:rect(Layout.TAB_X[active] - 52, 714, 104, 4, { fill = Layout.INK })
    for _, name in ipairs(Layout.TABS) do
        local cx = Layout.TAB_X[name]
        icon(b, name, cx, 742)
        b:text(cx, 779, ctx.labels[name], 18, { bold = (name == active), anchor = "middle" })
        b:zone(cx - 75, 712, 150, 88, "tab", name)
    end
end

-- A settings-style row: label at the left, optional value + chevron at the right, hairline below.
function Layout.row(b, x, y, w, label, value, size, sep, action, arg)
    b:text(x, y, label, size)
    b:text(x + w, y, (value and (value .. " ") or "") .. "›", size + 2, { anchor = "end" })
    b:line(x, y + 12, x + w, y + 12, sep or "#aaa")
    b:zone(x, y - 30, w, 46, action, arg)
end

return Layout
