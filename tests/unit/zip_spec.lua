local Zip = require("pwnreader/core/zip")
local Epub = require("pwnreader/exporters/epub")

local function u16(s, p) return s:byte(p) + s:byte(p + 1) * 256 end
local function u32(s, p) return u16(s, p) + u16(s, p + 2) * 65536 end

describe("Zip", function()
    it("computes standard CRC-32", function()
        eq(Zip.crc32("123456789"), 0xCBF43926)
        eq(Zip.crc32(""), 0)
    end)
    it("writes a structurally valid archive", function()
        local z = Zip.new(1700000000)
        z:add("mimetype", "application/epub+zip")
        z:add("a/b.txt", "hello")
        local data = z:finish()
        eq(data:sub(1, 4), "PK\3\4")
        eq(data:sub(31, 38), "mimetype")
        eq(data:sub(-22, -19), "PK\5\6")
        eq(u16(data, #data - 22 + 11), 2, "entry count")
        local cd_off = u32(data, #data - 22 + 17)
        eq(data:sub(cd_off + 1, cd_off + 4), "PK\1\2")
    end)
    it("rejects unsafe entry names", function()
        local z = Zip.new()
        for _, n in ipairs({ "../x", "/abs", "", "a\\b" }) do
            falsy(pcall(z.add, z, n, "d"), n)
        end
    end)
end)

describe("Epub.build", function()
    local report = { id = "1", provider = "hackerone", title = 'T <b> & "q"', url = "https://hackerone.com/reports/1",
        content = "## Hi\n\ntext", program = "P", severity = "high", author = "a" }
    it("starts with an uncompressed mimetype entry", function()
        local data = Epub.build(report, { mtime = 1700000000 })
        eq(data:sub(1, 4), "PK\3\4")
        eq(data:sub(31, 38), "mimetype")
        eq(data:sub(39, 58), "application/epub+zip")
    end)
    it("escapes the title in metadata and contains all parts", function()
        local data = Epub.build(report)
        contains(data, "OEBPS/content.opf"); contains(data, "OEBPS/toc.ncx"); contains(data, "OEBPS/content.xhtml")
        contains(data, "T &lt;b&gt; &amp; &quot;q&quot;")
        lacks(data, "<dc:title>T <b>")
    end)
end)
