-- Filter editor: keywords, severity, category, weakness (CWE), program, reward and sorting.
-- Semantics shown to the user: choices inside one filter are OR-ed, different filters are AND-ed.
local UIManager = require("ui/uimanager")
local Menu = require("ui/widget/menu")
local Device = require("device")
local Screen = Device.screen
local Query = require("pwnreader/domain/query")
local Taxonomy = require("pwnreader/domain/taxonomy")
local Common = require("pwnreader/ui/common")
local Picker = require("pwnreader/ui/picker")
local _ = require("gettext")

local Filters = {}

local REWARD_PRESETS = {
    { id = "any", label = _("Any (including no bounty)") },
    { id = 1, label = _("Has a bounty") },
    { id = 100, label = "$100+" },
    { id = 500, label = "$500+" },
    { id = 1000, label = "$1,000+" },
    { id = 5000, label = "$5,000+" },
    { id = 10000, label = "$10,000+" },
    { id = "custom", label = _("Custom range…") },
}

local function parseMoney(text)
    text = (text or ""):gsub("[%s,$]", "")
    if text == "" then return nil, true end
    if not text:match("^%d+$") or #text > 9 then return nil, false end
    return tonumber(text), true
end

local function categoryOptions()
    local o = {}
    for _, c in ipairs(Taxonomy.categories) do o[#o + 1] = { id = c.id, label = c.label } end
    return o
end

local function weaknessOptions()
    local o = {}
    for _, n in ipairs(Taxonomy.weaknesses) do o[#o + 1] = { id = n, label = n } end
    return o
end

local function severityOptions()
    local o = {}
    for _, s in ipairs(Query.SEVERITIES) do o[#o + 1] = { id = s, label = (s == "none") and "NONE / INFO" or s:upper() } end
    return o
end

local function yearOptions()
    local o = { { id = "any", label = _("Any year") } }
    for y = Query.lastYear() - 1, Query.FIRST_YEAR, -1 do o[#o + 1] = { id = y, label = tostring(y) } end
    return o
end

local function sortOptions()
    local o = {}
    for _, id in ipairs(Query.SORT_ORDER) do o[#o + 1] = { id = id, label = Query.SORTS[id].label } end
    return o
end

-- opts: { spec = current spec (copied), app, on_apply = fn(new_spec) }
function Filters.show(plugin, opts)
    local spec = Query.copy(opts.spec)
    local menu

    local function summaryOr(value) return value and value ~= "" and value or _("any") end

    local function rows()
        local sev = {}
        for _, s in ipairs(spec.severities) do sev[#sev + 1] = s:upper() end
        local cats = {}
        for _, id in ipairs(spec.categories) do cats[#cats + 1] = Taxonomy.category_by_id[id].label end
        local words = table.concat(Query.textWords(spec.text), " ")
        local items = {
            { text = _("Apply and search"), bold = true, callback = function()
                UIManager:close(menu)
                opts.on_apply(spec)
            end },
            { text = _("Keywords: ") .. summaryOr(words), callback = function()
                Common.prompt{
                    title = _("Keywords"), input = words, hint = _("e.g. ssrf metadata"),
                    description = _("All words must match. Leave empty to clear."),
                    on_ok = function(text)
                        spec.text = (#Query.textWords(text) > 0) and text or nil
                        menu:switchItemTable(nil, rows(), 2)
                    end,
                }
            end },
            { text = _("Severity: ") .. summaryOr(table.concat(sev, ", ")), callback = function()
                Picker.multi{ title = _("Severity"), options = severityOptions(), selected = spec.severities,
                    on_change = function() menu:switchItemTable(nil, rows(), 3) end }
            end },
            { text = _("Category: ") .. summaryOr(table.concat(cats, ", ")), callback = function()
                Picker.multi{ title = _("Vulnerability category"), options = categoryOptions(),
                    selected = spec.categories, on_change = function() menu:switchItemTable(nil, rows(), 4) end }
            end },
            { text = _("Weakness (CWE): ") .. ((#spec.weaknesses > 0) and (#spec.weaknesses .. " " .. _("selected")) or _("any")),
              callback = function()
                Picker.multi{ title = _("Weakness (CWE)"), options = weaknessOptions(), selected = spec.weaknesses,
                    on_change = function() menu:switchItemTable(nil, rows(), 5) end }
            end },
            { text = _("Program: ") .. summaryOr(table.concat(spec.programs, ", ")), callback = function()
                Filters.askProgram(plugin, opts.app, spec.programs[1], function(handle)
                    spec.programs = handle and { handle } or {}
                    menu:switchItemTable(nil, rows(), 6)
                end)
            end },
            { text = _("Reward: ") .. summaryOr(Query.bountyLabel(spec)), callback = function()
                Filters.pickReward(spec, function() menu:switchItemTable(nil, rows(), 7) end)
            end },
            { text = _("Year disclosed: ") .. (spec.year and tostring(spec.year) or _("any")), callback = function()
                Picker.single{ title = _("Year disclosed"), options = yearOptions(), current = spec.year or "any",
                    on_pick = function(id)
                        spec.year = (id ~= "any") and id or nil
                        menu:switchItemTable(nil, rows(), 8)
                    end }
            end },
            { text = _("Sort: ") .. Query.sortOf(spec).label, callback = function()
                Picker.single{ title = _("Sort by"), options = sortOptions(), current = spec.sort,
                    on_pick = function(id) spec.sort = id; menu:switchItemTable(nil, rows(), 9) end }
            end },
            { text = _("Reset all filters"), callback = function()
                spec = Query.new()
                menu:switchItemTable(nil, rows(), 1)
            end },
            { text = _("Different filters are combined with AND; several choices inside one filter with OR."),
              select_enabled = false },
        }
        return items
    end

    menu = Menu:new{
        title = _("Filters"),
        item_table = rows(),
        is_borderless = true,
        is_popout = false,
        title_bar_fm_style = true,
        covers_fullscreen = true,
        width = Screen:getWidth(),
        height = Screen:getHeight(),
    }
    UIManager:show(menu)
end

-- Ask for a program handle, verify it exists on HackerOne, then hand back the canonical handle.
-- on_done(handle|nil): nil means "cleared". Used by the editor and the Programs menu entry.
function Filters.askProgram(plugin, app, current, on_done, on_found)
    Common.prompt{
        title = _("Program handle"),
        description = _("The name in the program URL, e.g. gitlab or shopify (hackerone.com/<handle>). Leave empty to clear."),
        input = current or "",
        hint = "gitlab",
        on_ok = function(text)
            local handle = (text or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
            if handle == "" then return on_done(nil) end
            if not Query.validHandle(handle) then
                return Common.toast(_("Program handles use only letters, digits, dot, dash and underscore."), 5)
            end
            Common.whenOnline(function()
                Common.busy(_("Checking program…"), function()
                    return app.service:lookupProgram(handle)
                end, function(program, err)
                    if not program then
                        if err and err.kind == "not_found" then
                            return Common.toast(_("No public program with that handle."), 5)
                        end
                        return Common.showError(err)
                    end
                    if on_found then on_found(program) end
                    on_done(program.handle)
                end)
            end)
        end,
    }
end

function Filters.pickReward(spec, on_done)
    local current = "any"
    if spec.bounty_min or spec.bounty_max then current = spec.bounty_max and "custom" or spec.bounty_min end
    Picker.single{
        title = _("Reward"), options = REWARD_PRESETS, current = current,
        on_pick = function(id)
            if id == "any" then
                spec.bounty_min, spec.bounty_max = nil, nil
                return on_done()
            elseif id == "custom" then
                Common.prompt{
                    title = _("Minimum reward (USD)"), input_type = "number",
                    description = _("Digits only. Leave empty for no minimum."),
                    on_ok = function(min_text)
                        local lo, ok1 = parseMoney(min_text)
                        if not ok1 then return Common.toast(_("Please enter whole dollars, digits only."), 4) end
                        Common.prompt{
                            title = _("Maximum reward (USD)"), input_type = "number",
                            description = _("Digits only. Leave empty for no maximum."),
                            on_ok = function(max_text)
                                local hi, ok2 = parseMoney(max_text)
                                if not ok2 then return Common.toast(_("Please enter whole dollars, digits only."), 4) end
                                if lo and hi and lo > hi then
                                    return Common.toast(_("The minimum is above the maximum."), 4)
                                end
                                spec.bounty_min, spec.bounty_max = lo, hi
                                on_done()
                            end,
                        }
                    end,
                }
                return
            end
            spec.bounty_min, spec.bounty_max = id, nil
            on_done()
        end,
    }
end

return Filters
