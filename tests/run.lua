-- Minimal dependency-free test runner. Usage: luajit tests/run.lua [spec-substring]
local root = arg and arg[0] and arg[0]:gsub("[/\\]tests[/\\]run%.lua$", ""):gsub("^tests[/\\]run%.lua$", ".") or "."
if rawget(_G, "PWN_ROOT") then root = PWN_ROOT end
package.path = root .. "/tests/?.lua;" .. package.path
local env = require("helpers.env")
env.setup(root)

local stats = { pass = 0, fail = 0, failures = {} }
local current = {}

function describe(name, fn)
    current[#current + 1] = name
    fn()
    current[#current] = nil
end

function it(name, fn)
    local full = table.concat(current, " > ") .. " > " .. name
    local ok, err = xpcall(fn, function(e) return debug.traceback(tostring(e), 2) end)
    if ok then stats.pass = stats.pass + 1
    else
        stats.fail = stats.fail + 1
        stats.failures[#stats.failures + 1] = full .. "\n" .. err
    end
end

local function show(v) return type(v) == "string" and string.format("%q", v) or tostring(v) end
function eq(actual, expected, msg)
    if actual ~= expected then
        error((msg and (msg .. ": ") or "") .. "expected " .. show(expected) .. ", got " .. show(actual), 2)
    end
end
function truthy(v, msg) if not v then error(msg or "expected truthy value", 2) end end
function falsy(v, msg) if v then error(msg or ("expected falsy, got " .. show(v)), 2) end end
function contains(haystack, needle, msg)
    if type(haystack) ~= "string" or not haystack:find(needle, 1, true) then
        error((msg or "expected string to contain") .. " " .. show(needle) .. " in " .. show(haystack):sub(1, 300), 2)
    end
end
function lacks(haystack, needle, msg)
    if type(haystack) == "string" and haystack:find(needle, 1, true) then
        error((msg or "expected string NOT to contain") .. " " .. show(needle), 2)
    end
end

local filter = (arg and arg[1]) or rawget(_G, "PWN_FILTER")
local specs = require("all_specs")
for _, spec in ipairs(specs) do
    if not filter or spec:find(filter, 1, true) then require(spec) end
end

print(string.format("%d passed, %d failed", stats.pass, stats.fail))
for _, f in ipairs(stats.failures) do print("\nFAIL: " .. f) end
if rawget(_G, "PWN_RESULT") then PWN_RESULT(stats.pass, stats.fail) end
if stats.fail > 0 and os.exit and not rawget(_G, "PWN_HOST") then os.exit(1) end
