-- Canvas: a native KOReader full-screen widget that paints a display list from ui/layout.lua (design
-- space 600x800) scaled to the real screen, using only KOReader's Blitbuffer and TextWidget primitives.
-- Taps are mapped back to design coordinates and dispatched to the zone under the finger; horizontal
-- swipes page through lists. No animation; one repaint per user action.
local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local Screen = Device.screen

local Canvas = InputContainer:extend{
    model = nil,        -- { prims, zones }
    on_zone = nil,      -- function(zone)
    on_swipe = nil,     -- function("west"|"east")
    on_close = nil,
    covers_fullscreen = true,
    modal = false,
}

local function gray(hex)
    if hex == "white" then return Blitbuffer.COLOR_WHITE end
    local r, g, b = hex:match("^#(%x%x)(%x%x)(%x%x)$")
    if not r then return Blitbuffer.COLOR_BLACK end
    local lum = (tonumber(r, 16) * 0.299 + tonumber(g, 16) * 0.587 + tonumber(b, 16) * 0.114) / 255
    return Blitbuffer.gray(lum)
end

function Canvas:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self.sx, self.sy = self.dimen.w / 600, self.dimen.h / 800
    -- Font sizes: KOReader scales face sizes by DPI itself; undo that so text scales like the geometry.
    self.font_factor = self.sx / (Screen:scaleBySize(100) / 100)
    self.ges_events = {
        Tap = { GestureRange:new{ ges = "tap", range = self.dimen } },
        Swipe = { GestureRange:new{ ges = "swipe", range = self.dimen } },
    }
    if Device:hasKeys() then
        self.key_events = { Close = { { Device.input.group.Back } } }
    end
    self._texts = {}
    self:setModel(self.model)
end

function Canvas:_freeTexts()
    for _, w in pairs(self._texts) do w:free() end
    self._texts = {}
end

function Canvas:setModel(model)
    self:_freeTexts()
    self.model = model
    if not model then return end
    for i, p in ipairs(model.prims) do
        if p.t == "text" then
            local face = Font:getFace("cfont", math.max(8, math.floor(p.size * self.font_factor + 0.5)))
            self._texts[i] = TextWidget:new{
                text = p.s, face = face, bold = p.bold, fgcolor = gray(p.fill),
                max_width = p.max_w and math.floor(p.max_w * self.sx) or nil,
            }
        end
    end
end

function Canvas:refresh()
    UIManager:setDirty(self, "partial")
end

local function px(v, s) return math.floor(v * s + 0.5) end

function Canvas:paintTo(bb, x, y)
    if not self.model then return end
    local sx, sy = self.sx, self.sy
    for i, p in ipairs(self.model.prims) do
        if p.t == "rect" then
            local rx, ry, rw, rh = x + px(p.x, sx), y + px(p.y, sy), math.max(1, px(p.w, sx)), math.max(1, px(p.h, sy))
            if p.fill then bb:paintRect(rx, ry, rw, rh, gray(p.fill)) end
            if p.stroke then bb:paintBorder(rx, ry, rw, rh, math.max(1, px(p.sw, sx)), gray(p.stroke)) end
        elseif p.t == "line" then
            local sw = math.max(1, px(p.sw, sx))
            local lx, ly = x + px(math.min(p.x1, p.x2), sx), y + px(math.min(p.y1, p.y2), sy)
            local lw, lh = px(math.abs(p.x2 - p.x1), sx), px(math.abs(p.y2 - p.y1), sy)
            bb:paintRect(lx, ly, math.max(sw, lw), math.max(sw, lh), gray(p.stroke))
        elseif p.t == "circle" then
            local r = px(p.r, sx)
            local cx, cy = x + px(p.cx, sx) - r, y + px(p.cy, sy) - r
            if p.fill then
                bb:paintRoundedRect(cx, cy, 2 * r, 2 * r, gray(p.fill), r)
            end
            if p.stroke then
                bb:paintBorder(cx, cy, 2 * r, 2 * r, math.max(1, px(p.sw, sx)), gray(p.stroke), r)
            end
        elseif p.t == "text" then
            local tw = self._texts[i]
            if tw then
                local w = tw:getWidth()
                local tx = x + px(p.x, sx)
                if p.anchor == "middle" then tx = tx - math.floor(w / 2)
                elseif p.anchor == "end" then tx = tx - w end
                tw:paintTo(bb, tx, y + px(p.y, sy) - tw:getBaseline())
            end
        end
    end
end

-- Topmost zone containing the point (design coordinates); later zones are drawn on top.
function Canvas:zoneAt(dx, dy)
    local zones = self.model and self.model.zones or {}
    for i = #zones, 1, -1 do
        local z = zones[i]
        if dx >= z.x and dx < z.x + z.w and dy >= z.y and dy < z.y + z.h then return z end
    end
end

function Canvas:onTap(_, ges)
    local z = ges and ges.pos and self:zoneAt(ges.pos.x / self.sx, ges.pos.y / self.sy)
    if z and self.on_zone then self.on_zone(z) end
    return true
end

function Canvas:onSwipe(_, ges)
    local dir = ges and ges.direction
    if (dir == "west" or dir == "east") and self.on_swipe then self.on_swipe(dir) end
    return true
end

function Canvas:onClose()
    if self.on_close then self.on_close() end
    return true
end

function Canvas:onCloseWidget()
    self:_freeTexts()
    UIManager:setDirty(nil, "full")
end

return Canvas
