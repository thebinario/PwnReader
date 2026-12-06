-- TEST-ONLY factory for fake releases: plugin trees, STORE ZIPs, manifests, GitHub JSON, fake HTTP.
local Zip = require("pwnreader/core/zip")
local Sha256 = require("pwnreader/core/sha256")
local Json = require("helpers.json")

local M = { REPO = "thebinario/PwnReader" }

function M.pluginFiles(version, opts)
    opts = opts or {}
    local schema = opts.data_schema or 1
    local f = {
        ["main.lua"] = "-- main " .. version .. "\nreturn {}\n",
        ["_meta.lua"] = 'return {\n    name = "pwnreader",\n    version = "' .. version .. '",\n}\n',
        ["pwnreader/config.lua"] = 'local VERSION = "' .. version .. '"\nreturn {\n    VERSION = VERSION,\n    DATA_SCHEMA = '
            .. schema .. ',\n}\n',
        ["pwnreader/app.lua"] = "return {}\n",
        ["pwnreader/core/http.lua"] = "return {}\n",
        ["LICENSE"] = "MIT\n",
    }
    for k, v in pairs(opts.extra or {}) do f[k] = v end
    for _, k in ipairs(opts.remove or {}) do f[k] = nil end
    return f
end

function M.zip(files, root)
    root = root or "pwnreader.koplugin"
    local names = {}
    for n in pairs(files) do names[#names + 1] = n end
    table.sort(names)
    local z = Zip.new(1767225600)
    for _, n in ipairs(names) do z:add(root .. "/" .. n, files[n]) end
    return z:finish()
end

-- Build a release. Returns { tag, version, zip, manifest, checksum, api (GitHub JSON object), assets = {url->body} }
function M.release(version, opts)
    opts = opts or {}
    local tag = "v" .. version
    local zip = opts.zip or M.zip(opts.files or M.pluginFiles(version, opts), opts.root)
    local sha = opts.sha or Sha256.hex(zip)
    local zip_name = "PwnReader-v" .. version .. ".zip"
    local manifest = opts.manifest or {
        schema = 1, plugin = "pwnreader", version = version, zip = zip_name, sha256 = sha, size = #zip,
        data_schema = opts.data_schema or 1,
    }
    local manifest_json = opts.manifest_json or Json.encode(manifest)
    local checksum = opts.checksum or (sha .. "  " .. zip_name .. "\n")
    local base = "https://github.com/" .. M.REPO .. "/releases/download/" .. tag .. "/"
    local assets, list = {}, {}
    local function add(name, body, extra)
        assets[base .. name] = body
        local a = { name = name, size = #body, browser_download_url = base .. name, state = "uploaded" }
        for k, v in pairs(extra or {}) do a[k] = v end
        list[#list + 1] = a
    end
    if not opts.no_zip then add(zip_name, zip, { digest = opts.digest }) end
    if not opts.no_checksum then add(zip_name .. ".sha256", checksum) end
    if not opts.no_manifest then add("release-manifest.json", manifest_json) end
    for _, a in ipairs(opts.extra_assets or {}) do list[#list + 1] = a end
    local api = {
        tag_name = tag, name = "PwnReader " .. tag, body = opts.body or ("Notes for " .. version),
        published_at = "2026-12-06T00:00:00Z", prerelease = opts.prerelease or false, draft = opts.draft or false,
        assets = list,
    }
    return { tag = tag, version = version, zip = zip, manifest = manifest, checksum = checksum, api = api, assets = assets }
end

-- Fake HTTP: routes[url] = body | { err = Error } | function(url) -> body|nil, err
function M.http(routes)
    local h = { calls = {} }
    function h:get(url, headers, max_bytes)
        self.calls[#self.calls + 1] = { url = url, max = max_bytes }
        local r = routes[url]
        if type(r) == "function" then r = r(url) end
        if r == nil then return nil, { kind = "not_found", message = "HTTP 404", status = 404, is_pwnreader_error = true } end
        if type(r) == "table" and r.err then return nil, r.err end
        if max_bytes and #r > max_bytes then
            return nil, { kind = "too_large", message = "too large", is_pwnreader_error = true }
        end
        return { status = 200, headers = {}, body = r }
    end
    return h
end

function M.apiUrl(path) return "https://api.github.com/repos/" .. M.REPO .. "/releases" .. (path or "") end

return M
