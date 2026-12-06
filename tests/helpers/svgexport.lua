-- DEV/TEST-ONLY: renders a screen model (display list) as SVG so the implementation can be compared
-- side by side with the approved mockups. Not a device screenshot: it draws the plugin's own layout.
local M = {}

local function esc(s) return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;")) end

function M.render(model)
    local out = { '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 600 800" width="600" height="800" font-family="Helvetica, Arial, sans-serif">' }
    for _, p in ipairs(model.prims) do
        if p.t == "rect" then
            out[#out + 1] = string.format('<rect x="%g" y="%g" width="%g" height="%g" fill="%s" stroke="%s" stroke-width="%g"/>',
                p.x, p.y, p.w, p.h, p.fill or "none", p.stroke or "none", p.sw or 1)
        elseif p.t == "line" then
            out[#out + 1] = string.format('<path d="M%g %g L%g %g" stroke="%s" stroke-width="%g"/>', p.x1, p.y1, p.x2, p.y2, p.stroke, p.sw or 1)
        elseif p.t == "circle" then
            out[#out + 1] = string.format('<circle cx="%g" cy="%g" r="%g" fill="%s" stroke="%s" stroke-width="%g"/>',
                p.cx, p.cy, p.r, p.fill or "none", p.stroke or "none", p.sw or 1)
        elseif p.t == "text" then
            out[#out + 1] = string.format('<text x="%g" y="%g" font-size="%g" font-weight="%s" text-anchor="%s" fill="%s" xml:space="preserve">%s</text>',
                p.x, p.y, p.size, p.bold and "bold" or "normal", p.anchor, p.fill, esc(p.s))
        end
    end
    out[#out + 1] = "</svg>"
    return table.concat(out, "\n")
end

return M
