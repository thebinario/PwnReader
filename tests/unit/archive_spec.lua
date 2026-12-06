local Archive = require("pwnreader/core/archive")
local Zip = require("pwnreader/core/zip")
local Pkg = require("helpers.releasepkg")

local function u32le(n) return string.char(n % 256, math.floor(n / 256) % 256, math.floor(n / 65536) % 256, math.floor(n / 16777216) % 256) end
local function patch(s, pos, bytes) return s:sub(1, pos - 1) .. bytes .. s:sub(pos + #bytes) end
local function find(s, sig, from) return s:find(sig, from or 1, true) end

local function good() return Pkg.zip(Pkg.pluginFiles("0.4.0")) end

describe("Archive.parse", function()
    it("reads a valid STORE archive and verifies content", function()
        local data = good()
        local entries = assert(Archive.parse(data))
        truthy(#entries >= 6)
        local by = {}
        for _, e in ipairs(entries) do by[e.name] = e end
        eq(Archive.read(data, by["pwnreader.koplugin/main.lua"]), "-- main 0.4.0\nreturn {}\n")
    end)

    it("rejects garbage, truncation and trailing data", function()
        local e = select(2, Archive.parse("not a zip at all, definitely"))
        eq(e.kind, "invalid_response")
        local data = good()
        truthy(select(2, Archive.parse(data:sub(1, #data - 10))))
        truthy(select(2, Archive.parse(data .. "x")))
        truthy(select(2, Archive.parse("")))
        truthy(select(2, Archive.parse(nil)))
    end)

    it("rejects ZIP Slip, absolute, backslash, hidden and odd names", function()
        for _, name in ipairs({ "../evil.lua", "pwnreader.koplugin/../../evil.lua", "/etc/passwd",
            "C:/evil.lua", "pwnreader.koplugin" .. string.char(92) .. "x.lua", "pwnreader.koplugin/.hidden.lua",
            "pwnreader.koplugin//x.lua", "pwnreader.koplugin/a b.lua", "x/./y.lua", "", string.rep("a", 300) }) do
            eq(Archive.safeName(name), false, name)
        end
        eq(Archive.safeName("pwnreader.koplugin/pwnreader/core/http.lua"), true)
        eq(Archive.safeName("pwnreader.koplugin/LICENSE"), true)
    end)

    it("rejects a name that is unsafe inside a real archive", function()
        local z = Zip.new(1)
        z:add("pwnreader.koplugin/aa.lua", "x")
        local data = z:finish()
        local evil = data:gsub("pwnreader.koplugin/aa.lua", "pwnreader.koplugin/..lua", 2)
        local _, err = Archive.parse(evil)
        eq(err.kind, "invalid_response")
    end)

    it("rejects compressed, encrypted and duplicate entries", function()
        local data = good()
        local cd = find(data, "PK\1\2")
        eq(Archive.parse(patch(data, cd + 10, "\8\0")), nil)       -- method DEFLATE
        eq(Archive.parse(patch(data, cd + 8, "\1\0")), nil)        -- encrypted flag
        local z = Zip.new(1)
        z:add("pwnreader.koplugin/a.lua", "1"); z:add("pwnreader.koplugin/A.lua", "2")
        eq(Archive.parse(z:finish()), nil)
    end)

    it("rejects symlinks and special files by unix mode", function()
        local data = good()
        local cd = find(data, "PK\1\2")
        -- host = Unix(3) and mode 0120777 (symlink) in the high 16 bits of the external attributes
        local mutated = patch(data, cd + 5, "\3")
        mutated = patch(mutated, cd + 38, u32le(0xA1FF * 65536))
        eq(Archive.parse(mutated), nil)
        local ok = patch(patch(data, cd + 5, "\3"), cd + 38, u32le(0x81A4 * 65536))
        truthy(Archive.parse(ok))
    end)

    it("rejects size lies, local/central mismatches and CRC errors on read", function()
        local data = good()
        local cd = find(data, "PK\1\2")
        eq(Archive.parse(patch(data, cd + 24, u32le(5))), nil)                      -- usize != csize
        eq(Archive.parse(patch(data, cd + 42, u32le(3))), nil)                      -- bad local offset
        local entries = assert(Archive.parse(data))
        local tampered = data:gsub("%-%- main 0%.4%.0", "-- main 9.9.9", 1)
        local _, err = Archive.read(tampered, entries[1])
        local alt = {}
        for _, e in ipairs(entries) do if e.name:find("main.lua", 1, true) then alt = e end end
        _, err = Archive.read(tampered, alt)
        eq(err.kind, "invalid_response")
    end)

    it("enforces size and count limits", function()
        local big = Pkg.zip(Pkg.pluginFiles("0.4.0", { extra = { ["pwnreader/big.lua"] = string.rep("x", 2000) } }))
        local _, err = Archive.parse(big, { max_entry_bytes = 1000 })
        eq(err.kind, "too_large")
        _, err = Archive.parse(big, { max_total_bytes = 1000 })
        eq(err.kind, "too_large")
        _, err = Archive.parse(big, { max_zip_bytes = 100 })
        eq(err.kind, "too_large")
        eq(Archive.parse(big, { max_entries = 2 }), nil)
    end)
end)

describe("Archive.validateLayout", function()
    local function layout(files, root)
        local entries = assert(Archive.parse(Pkg.zip(files, root)))
        return Archive.validateLayout(entries, { root = "pwnreader.koplugin", required = {
            "main.lua", "_meta.lua", "pwnreader/config.lua", "pwnreader/app.lua", "LICENSE" } })
    end
    it("accepts the real layout", function() truthy(layout(Pkg.pluginFiles("0.4.0"))) end)
    it("rejects unexpected file types and development paths", function()
        eq(layout(Pkg.pluginFiles("0.4.0", { extra = { ["run.sh"] = "rm -rf /" } })), nil)
        eq(layout(Pkg.pluginFiles("0.4.0", { extra = { ["pwnreader/data.json"] = "{}" } })), nil)
        eq(layout(Pkg.pluginFiles("0.4.0", { extra = { ["tests/a.lua"] = "x" } })), nil)
        eq(layout(Pkg.pluginFiles("0.4.0", { extra = { ["lib/libx.so"] = "ELF" } })), nil)
    end)
    it("rejects a missing required file and the wrong top folder", function()
        eq(layout(Pkg.pluginFiles("0.4.0", { remove = { "main.lua" } })), nil)
        eq(layout(Pkg.pluginFiles("0.4.0", { remove = { "LICENSE" } })), nil)
        eq(layout(Pkg.pluginFiles("0.4.0"), "other.koplugin"), nil)
    end)
end)
