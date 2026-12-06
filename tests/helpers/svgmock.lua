-- TEST-ONLY: flattens the approved mockup SVGs (docs/design/*.svg) into the same primitive shape
-- that pwnreader/ui/layout.lua produces, so tests can check the implementation against the mockups.
local M = {}

local function attrs(tag)
    local a = {}
    for k, v in tag:gmatch('([%w%-:]+)="([^"]*)"') do a[k] = v end
    return a
end

local function unescape(s)
    return (s:gsub("&amp;", "&"):gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"'):gsub("&#39;", "'"))
end

local function fillOf(a, default)
    local f = a.fill or default
    if f == "none" then return nil end
    return f
end

-- Returns { prims = {...}, skipped_icons = n }. Icon groups (translate(cx,742) with a stroke style) are skipped.
function M.parse(svg)
    local prims, stack, skipped = {}, { { dx = 0, dy = 0, icon = false } }, 0
    local pos = 1
    while true do
        local s, e, tag = svg:find("<(/?[%w]+[^>]*)>", pos)
        if not s then break end
        pos = e + 1
        local name = tag:match("^/?([%w]+)")
        local top = stack[#stack]
        if tag:sub(1, 2) == "/g" then
            table.remove(stack)
        elseif name == "g" then
            local a = attrs(tag)
            local dx, dy = 0, 0
            local tx, ty = (a.transform or ""):match("translate%(([%-%d%.]+),([%-%d%.]+)%)")
            if tx then dx, dy = tonumber(tx), tonumber(ty) end
            local is_icon = top.icon or (a.stroke == "#222" and a["stroke-width"] == "2.5")
            if is_icon and not top.icon then skipped = skipped + 1 end
            stack[#stack + 1] = { dx = top.dx + dx, dy = top.dy + dy, icon = is_icon }
        elseif not top.icon and tag:sub(-1) == "/" or name == "text" then
            local a = attrs(tag)
            if name == "rect" and not top.icon then
                prims[#prims + 1] = { t = "rect", x = (tonumber(a.x) or 0) + top.dx, y = (tonumber(a.y) or 0) + top.dy,
                    w = tonumber(a.width), h = tonumber(a.height), fill = fillOf(a, "#171717") , stroke = a.stroke,
                    sw = tonumber(a["stroke-width"]) or 1 }
                if a.stroke and not a.fill then prims[#prims].fill = nil end
            elseif name == "path" and not top.icon then
                local x1, y1, kind, v = a.d:match("^M%s*([%-%d%.]+)%s+([%-%d%.]+)%s*([HV])%s*([%-%d%.]+)$")
                if x1 then
                    x1, y1, v = tonumber(x1) + top.dx, tonumber(y1) + top.dy, tonumber(v)
                    local x2, y2 = x1, y1
                    if kind == "H" then x2 = v + top.dx else y2 = v + top.dy end
                    prims[#prims + 1] = { t = "line", x1 = x1, y1 = y1, x2 = x2, y2 = y2, stroke = a.stroke,
                        sw = tonumber(a["stroke-width"]) or 1 }
                end
            elseif name == "text" and not top.icon then
                local close = svg:find("</text>", pos, true)
                local content = unescape(svg:sub(pos, close - 1))
                pos = close + 7
                prims[#prims + 1] = { t = "text", x = (tonumber(a.x) or 0) + top.dx, y = (tonumber(a.y) or 0) + top.dy,
                    s = content, size = tonumber(a["font-size"]), bold = a["font-weight"] == "bold",
                    anchor = (a["text-anchor"] == "middle" or a["text-anchor"] == "end") and a["text-anchor"] or "start",
                    fill = a.fill or "#171717" }
            end
        elseif name == "text" then
            local close = svg:find("</text>", pos, true)
            pos = close + 7
        end
    end
    return { prims = prims, skipped_icons = skipped }
end

local function near(a, b) return a ~= nil and b ~= nil and math.abs(a - b) <= 1 end

-- The mockups pad chevrons with ideographic spaces (U+3000) and no-break spaces. Real fonts may lack those
-- glyphs, so the implementation uses plain spaces; compare with every whitespace run collapsed.
local function norm(s)
    return (s:gsub("\227\128\128", " "):gsub("\194\160", " "):gsub("%s+", " "))
end

local function same(want, got)
    if want.t ~= got.t then return false end
    if want.t == "text" then
        return norm(want.s) == norm(got.s) and want.size == got.size and (want.bold or false) == (got.bold or false)
            and want.anchor == got.anchor and want.fill == got.fill and near(want.x, got.x) and near(want.y, got.y)
    elseif want.t == "rect" then
        return near(want.x, got.x) and near(want.y, got.y) and near(want.w, got.w) and near(want.h, got.h)
            and want.fill == got.fill and want.stroke == got.stroke
    elseif want.t == "line" then
        return near(want.x1, got.x1) and near(want.y1, got.y1) and near(want.x2, got.x2) and near(want.y2, got.y2)
            and want.stroke == got.stroke and (want.sw or 1) == (got.sw or 1)
    end
    return false
end

-- Every mockup primitive (except `ignore(prim)`) must exist in the implementation's display list.
-- Returns the list of missing mockup primitives (empty = faithful).
function M.missing(mock, model_prims, ignore)
    local out = {}
    for _, want in ipairs(mock.prims) do
        if not (ignore and ignore(want)) then
            local found = false
            for _, got in ipairs(model_prims) do
                if same(want, got) then found = true; break end
            end
            if not found then out[#out + 1] = want end
        end
    end
    return out
end

function M.describe(p)
    if p.t == "text" then
        return string.format("text %q x=%s y=%s size=%s bold=%s anchor=%s fill=%s", p.s, p.x, p.y, p.size, tostring(p.bold), p.anchor, p.fill)
    elseif p.t == "rect" then
        return string.format("rect x=%s y=%s w=%s h=%s fill=%s stroke=%s", p.x, p.y, p.w, p.h, tostring(p.fill), tostring(p.stroke))
    end
    return string.format("line %s,%s -> %s,%s stroke=%s", p.x1, p.y1, p.x2, p.y2, tostring(p.stroke))
end

return M
