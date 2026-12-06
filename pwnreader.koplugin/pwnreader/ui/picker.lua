-- Native-Menu based pickers for filters. Selections are applied live (no "Done" step), which keeps
-- navigation to one tap per choice on e-ink.
local UIManager = require("ui/uimanager")
local Menu = require("ui/widget/menu")
local Device = require("device")
local Screen = Device.screen

local Picker = {}

local function newMenu(title, items)
    return Menu:new{
        title = title,
        item_table = items,
        is_borderless = true,
        is_popout = false,
        title_bar_fm_style = true,
        covers_fullscreen = true,
        width = Screen:getWidth(),
        height = Screen:getHeight(),
    }
end

-- Multi-select. opts: { title, options = { {id=, label=} }, selected = array of ids (mutated in
-- place), on_change = fn() }. Tapping toggles a ✓ mark; the menu stays open.
function Picker.multi(opts)
    local menu
    local function isSelected(id)
        for _, v in ipairs(opts.selected) do if v == id then return true end end
        return false
    end
    local function toggle(id)
        for i, v in ipairs(opts.selected) do
            if v == id then table.remove(opts.selected, i); return end
        end
        opts.selected[#opts.selected + 1] = id
    end
    local function build()
        local items = {}
        for i, o in ipairs(opts.options) do
            items[i] = {
                text = o.label,
                mandatory = isSelected(o.id) and "✓" or "",
                callback = function()
                    toggle(o.id)
                    menu:switchItemTable(nil, build(), i)
                    if opts.on_change then opts.on_change() end
                end,
            }
        end
        return items
    end
    menu = newMenu(opts.title, build())
    UIManager:show(menu)
    return menu
end

-- Single choice; closes on pick. opts: { title, options = { {id=, label=} }, current, on_pick = fn(id) }
function Picker.single(opts)
    local menu
    local items = {}
    for i, o in ipairs(opts.options) do
        items[i] = {
            text = o.label,
            mandatory = (o.id == opts.current) and "✓" or "",
            callback = function()
                UIManager:close(menu)
                opts.on_pick(o.id)
            end,
        }
    end
    menu = newMenu(opts.title, items)
    UIManager:show(menu)
    return menu
end

return Picker
