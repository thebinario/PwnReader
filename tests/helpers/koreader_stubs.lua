-- TEST-ONLY stand-ins for KOReader widgets, recording what the plugin asks them to do.
local M = { shown = {}, closed = {}, opened = {}, online = true }

local function widget(name)
    local cls = { __name = name }
    cls.__index = cls
    function cls:new(o)
        o = o or {}
        o.__class = name
        return setmetatable(o, cls)
    end
    return cls
end

function M.install()
    M.shown, M.closed, M.opened = {}, {}, {}
    local function set(name, mod) package.loaded[name] = mod end

    set("gettext", function(s) return s end)
    set("device", { screen = { getWidth = function() return 600 end, getHeight = function() return 800 end } })
    set("ui/uimanager", {
        show = function(_, w) M.shown[#M.shown + 1] = w end,
        close = function(_, w) M.closed[#M.closed + 1] = w end,
        forceRePaint = function() end,
        nextTick = function(_, fn) fn() end,
    })
    set("ui/network/manager", {
        isConnected = function() return M.online end,
        runWhenOnline = function(_, fn) M.online = true; fn() end,
    })
    for _, n in ipairs({ "infomessage", "confirmbox", "buttondialog", "textviewer" }) do
        set("ui/widget/" .. n, widget(n))
    end
    local Input = widget("inputdialog")
    function Input:getInputText() return self.typed or self.input end
    function Input:onShowKeyboard() end
    set("ui/widget/inputdialog", Input)
    local Menu = widget("menu")
    function Menu:switchItemTable(title, items, n) self.item_table = items; self.last_select = n end
    set("ui/widget/menu", Menu)
    set("apps/reader/readerui", { showReader = function(_, path) M.opened[#M.opened + 1] = path end })
    set("datastorage", { getDataDir = function() return "/tmp" end })
end

function M.last(name)
    for i = #M.shown, 1, -1 do if M.shown[i].__class == name then return M.shown[i] end end
end

function M.texts()
    local out = {}
    for _, w in ipairs(M.shown) do if w.text then out[#out + 1] = w.text end end
    return table.concat(out, "\n")
end

return M
