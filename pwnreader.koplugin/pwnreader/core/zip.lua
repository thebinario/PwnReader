-- Minimal ZIP writer (STORE method only), enough to build valid EPUB containers.
--
-- Why not ffi/archiver? Its API changed between KOReader releases (ffi/zipwriter up to v2024.11,
-- ffi/archiver from v2025.08, see docs/REFERENCES.md). Report text is small, so uncompressed
-- entries are acceptable and keep the exporter version-independent and unit-testable.
local bit = require("bit")
local band, bxor, rshift = bit.band, bit.bxor, bit.rshift

local Zip = {}
Zip.__index = Zip

local crc_table = {}
for i = 0, 255 do
    local c = i
    for _ = 1, 8 do
        if band(c, 1) == 1 then c = bxor(rshift(c, 1), 0xEDB88320) else c = rshift(c, 1) end
    end
    crc_table[i] = c
end

function Zip.crc32(data)
    local c = 0xFFFFFFFF
    for i = 1, #data do
        c = bxor(crc_table[band(bxor(c, data:byte(i)), 0xFF)], rshift(c, 8))
    end
    return bxor(c, 0xFFFFFFFF) % 4294967296
end

local function u16(n) return string.char(n % 256, math.floor(n / 256) % 256) end
local function u32(n)
    return string.char(n % 256, math.floor(n / 256) % 256,
        math.floor(n / 65536) % 256, math.floor(n / 16777216) % 256)
end

local function dosTime(ts)
    local t = os.date("!*t", ts)
    if t.year < 1980 then t.year = 1980 end
    local time = t.hour * 2048 + t.min * 32 + math.floor(t.sec / 2)
    local date = (t.year - 1980) * 512 + t.month * 32 + t.day
    return time, date
end

function Zip.new(mtime)
    local self = setmetatable({}, Zip)
    self.parts, self.entries, self.offset = {}, {}, 0
    self.time, self.date = dosTime(mtime or os.time())
    return self
end

local function validName(name)
    return type(name) == "string" and name ~= "" and #name < 256
        and not name:find("^/") and not name:find("%.%.") and not name:find("[%z\\]")
end

function Zip:add(name, data)
    assert(validName(name), "invalid zip entry name")
    assert(type(data) == "string", "zip entry data must be a string")
    local crc = Zip.crc32(data)
    local header = table.concat({
        "PK\3\4", u16(20), u16(0x0800), u16(0), u16(self.time), u16(self.date),
        u32(crc), u32(#data), u32(#data), u16(#name), u16(0), name,
    })
    self.entries[#self.entries + 1] = { name = name, crc = crc, size = #data, offset = self.offset }
    self.parts[#self.parts + 1] = header
    self.parts[#self.parts + 1] = data
    self.offset = self.offset + #header + #data
end

function Zip:finish()
    local cd_start = self.offset
    local cd = {}
    for _, e in ipairs(self.entries) do
        cd[#cd + 1] = table.concat({
            "PK\1\2", u16(20), u16(20), u16(0x0800), u16(0), u16(self.time), u16(self.date),
            u32(e.crc), u32(e.size), u32(e.size), u16(#e.name), u16(0), u16(0),
            u16(0), u16(0), u32(0), u32(e.offset), e.name,
        })
    end
    local cd_data = table.concat(cd)
    local eocd = table.concat({
        "PK\5\6", u16(0), u16(0), u16(#self.entries), u16(#self.entries),
        u32(#cd_data), u32(cd_start), u16(0),
    })
    self.parts[#self.parts + 1] = cd_data
    self.parts[#self.parts + 1] = eocd
    local out = table.concat(self.parts)
    self.parts = {}
    return out
end

return Zip
