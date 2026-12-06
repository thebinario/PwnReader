-- Hardened ZIP *reader* for update packages (STORE method only).
--
-- Releases are built uncompressed on purpose (scripts/release_tools.py), so the updater needs no
-- inflate implementation and no dependency on KOReader's ffi/archiver (whose API changed between
-- versions, see docs/REFERENCES.md). Anything unusual is rejected rather than interpreted:
-- encryption, other compression methods, ZIP64, multi-disk, symlinks, unsafe names, duplicates,
-- trailing garbage, size lies. Nothing in the archive is ever executed.
local Errors = require("pwnreader/core/errors")
local Zip = require("pwnreader/core/zip")
local K = Errors.KIND

local Archive = {}

local DEFAULT_LIMITS = {
    max_zip_bytes = 4 * 1024 * 1024,
    max_entries = 200,
    max_entry_bytes = 1024 * 1024,
    max_total_bytes = 5 * 1024 * 1024,
    max_name = 200,
}
Archive.DEFAULT_LIMITS = DEFAULT_LIMITS

local function bad(msg) return nil, Errors.new(K.INVALID_RESPONSE, "invalid update package: " .. msg) end

local function u16(s, p) local a, b = s:byte(p, p + 1); return a + b * 256 end
local function u32(s, p) local a, b, c, d = s:byte(p, p + 3); return a + b * 256 + c * 65536 + d * 16777216 end

-- A name is safe when it is a relative path of plain segments from a conservative charset.
function Archive.safeName(name, max_name)
    if type(name) ~= "string" or name == "" or #name > (max_name or DEFAULT_LIMITS.max_name) then return false end
    if name:sub(1, 1) == "/" or name:find("\\", 1, true) or name:find("%.%.") then return false end
    if not name:match("^[%w%._%-/]+$") then return false end
    for seg in (name .. "/"):gmatch("([^/]*)/") do
        if seg == "" or seg == "." or seg:sub(1, 1) == "." then
            -- A trailing "/" (directory entry) yields one empty last segment; reject all other empties.
            if not (seg == "" and name:sub(-1) == "/") then return false end
        end
    end
    return true
end

-- Parse the central directory. Returns entries ({name,size,crc,offset,data_start}) or nil, err.
function Archive.parse(data, limits)
    limits = setmetatable(limits or {}, { __index = DEFAULT_LIMITS })
    if type(data) ~= "string" then return bad("not data") end
    if #data > limits.max_zip_bytes then return nil, Errors.new(K.TOO_LARGE, "update package exceeds the size limit") end
    if #data < 22 then return bad("too small to be a ZIP file") end

    local eocd
    for p = #data - 21, math.max(1, #data - 21 - 65535), -1 do
        if data:sub(p, p + 3) == "PK\5\6" then eocd = p; break end
    end
    if not eocd then return bad("no end-of-central-directory record") end
    local disk, cd_disk = u16(data, eocd + 4), u16(data, eocd + 6)
    local n_here, n_total = u16(data, eocd + 8), u16(data, eocd + 10)
    local cd_size, cd_off, comment = u32(data, eocd + 12), u32(data, eocd + 16), u16(data, eocd + 20)
    if disk ~= 0 or cd_disk ~= 0 or n_here ~= n_total then return bad("multi-disk archives are not supported") end
    if n_total == 0xFFFF or cd_size == 0xFFFFFFFF or cd_off == 0xFFFFFFFF then return bad("ZIP64 is not supported") end
    if eocd + 21 + comment ~= #data then return bad("unexpected trailing data") end
    if n_total == 0 or n_total > limits.max_entries then return bad("unexpected number of entries") end
    if cd_off + cd_size > eocd - 1 then return bad("corrupt central directory") end

    local entries, seen, total = {}, {}, 0
    local p = cd_off + 1
    for _ = 1, n_total do
        if p + 45 > #data or data:sub(p, p + 3) ~= "PK\1\2" then return bad("corrupt central directory entry") end
        local made_by_host = data:byte(p + 5)
        local flags, method = u16(data, p + 8), u16(data, p + 10)
        local crc, csize, usize = u32(data, p + 16), u32(data, p + 20), u32(data, p + 24)
        local nlen, elen, clen = u16(data, p + 28), u16(data, p + 30), u16(data, p + 32)
        local ext_attr, lho = u32(data, p + 38), u32(data, p + 42)
        local name = data:sub(p + 46, p + 45 + nlen)
        if #name ~= nlen then return bad("truncated entry name") end
        p = p + 46 + nlen + elen + clen

        if not Archive.safeName(name, limits.max_name) then return bad("unsafe entry name") end
        if seen[name:lower()] then return bad("duplicate entry: " .. name) end
        seen[name:lower()] = true
        if flags % 2 == 1 then return bad("encrypted entries are not supported") end
        if method ~= 0 then return bad("compressed entries are not supported (expected STORE)") end
        if csize ~= usize then return bad("entry sizes disagree") end
        if made_by_host == 3 then
            local ftype = math.floor(ext_attr / 65536 / 4096) % 16 -- S_IFMT >> 12 (0x8 file, 0xA symlink, 0x4 dir)
            if ftype ~= 0 and ftype ~= 8 and ftype ~= 4 then return bad("special files are not allowed: " .. name) end
        end
        local is_dir = name:sub(-1) == "/"
        if is_dir and usize ~= 0 then return bad("directory with content") end
        if usize > limits.max_entry_bytes then return nil, Errors.new(K.TOO_LARGE, "entry too large: " .. name) end
        total = total + usize
        if total > limits.max_total_bytes then return nil, Errors.new(K.TOO_LARGE, "package expands beyond the limit") end

        -- Verify the local header agrees with the central directory, and locate the data.
        local l = lho + 1
        if l + 29 > #data or data:sub(l, l + 3) ~= "PK\3\4" then return bad("corrupt local header") end
        local lnlen, lelen = u16(data, l + 26), u16(data, l + 28)
        if data:sub(l + 30, l + 29 + lnlen) ~= name then return bad("local header name mismatch") end
        local data_start = l + 30 + lnlen + lelen
        if data_start + usize - 1 > cd_off then return bad("entry data overlaps the directory") end
        entries[#entries + 1] = {
            name = name, size = usize, crc = crc, data_start = data_start, is_dir = is_dir,
        }
    end
    if p - 1 ~= cd_off + cd_size then return bad("central directory size mismatch") end
    return entries
end

-- Entry content, with CRC-32 verification.
function Archive.read(data, entry)
    local content = data:sub(entry.data_start, entry.data_start + entry.size - 1)
    if #content ~= entry.size then return bad("truncated entry: " .. entry.name) end
    if Zip.crc32(content) ~= entry.crc then return bad("checksum mismatch in entry: " .. entry.name) end
    return content
end

-- Layout policy for a PwnReader release: everything under <root>/, Lua sources plus LICENSE only,
-- required files present, nothing from development.
function Archive.validateLayout(entries, opts)
    local root = opts.root .. "/"
    local required = {}
    for _, r in ipairs(opts.required or {}) do required[root .. r] = false end
    local forbidden = { tests = true, fixtures = true, docs = true, scripts = true, dist = true, [".git"] = true }
    for _, e in ipairs(entries) do
        local n = e.name
        if n:sub(1, #root) ~= root then return bad("entry outside " .. opts.root .. "/: " .. n) end
        if not e.is_dir then
            local rest = n:sub(#root + 1)
            if not (rest:match("%.lua$") or (rest == "LICENSE")) then return bad("unexpected file type: " .. n) end
            for seg in rest:gmatch("([^/]+)/") do
                if forbidden[seg] then return bad("development path in package: " .. n) end
            end
            if required[n] ~= nil then required[n] = true end
        end
    end
    for path, found in pairs(required) do
        if not found then return bad("missing required file: " .. path) end
    end
    return true
end

return Archive
