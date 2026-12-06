-- GitHub Releases provider for the native updater (public, unauthenticated REST API).
-- https://docs.github.com/en/rest/releases/releases
--
-- Only the assets PwnReader's own pipeline publishes are ever selected, by exact name and exact
-- download URL under the configured repository. "Source code" archives, other assets, branches
-- and drafts are never considered. All metadata is plain JSON data; nothing is executed.
local Errors = require("pwnreader/core/errors")
local Json = require("pwnreader/core/json")
local Semver = require("pwnreader/core/semver")
local K = Errors.KIND

local GitHub = {}
GitHub.__index = GitHub

function GitHub.new(http, opts)
    assert(http, "http required")
    local self = setmetatable({}, GitHub)
    self.http = http
    self.repo = opts.repo
    assert(type(self.repo) == "string" and self.repo:match("^[%w_.-]+/[%w_.-]+$"), "invalid repository")
    self.api_base = opts.api_base or "https://api.github.com"
    self.max_api_bytes = opts.max_api_bytes or 1024 * 1024
    self.max_notes_chars = opts.max_notes_chars or 6000
    self.max_zip_bytes = opts.max_zip_bytes or 4 * 1024 * 1024
    self.max_meta_bytes = opts.max_meta_bytes or 64 * 1024
    return self
end

local HEADERS = { ["Accept"] = "application/vnd.github+json", ["X-GitHub-Api-Version"] = "2022-11-28" }

function GitHub.assetNames(version)
    local zip = "PwnReader-v" .. version .. ".zip"
    return { zip = zip, sha256 = zip .. ".sha256", manifest = "release-manifest.json" }
end

function GitHub:downloadUrl(tag, name)
    return string.format("https://github.com/%s/releases/download/%s/%s", self.repo, tag, name)
end

local function apiError(err)
    if err and err.status == 403 then
        return Errors.new(K.RATE_LIMITED, "GitHub refused the request (rate limit or access policy).",
            { service = "GitHub", status = 403 })
    elseif err and err.kind == K.RATE_LIMITED then
        err.service = "GitHub"
    end
    return err
end

-- Normalise one release object. Returns release | nil, err (structurally invalid), never throws.
function GitHub:parseRelease(obj)
    if type(obj) ~= "table" or type(obj.tag_name) ~= "string" then
        return nil, Errors.new(K.API_CHANGED, "unexpected release format")
    end
    local tag = obj.tag_name
    if tag:sub(1, 1) ~= "v" then return nil, Errors.new(K.API_CHANGED, "unexpected tag: " .. tag:sub(1, 40)) end
    local sv = Semver.parse(tag)
    if not sv then return nil, Errors.new(K.API_CHANGED, "tag is not a SemVer version: " .. tag:sub(1, 40)) end
    if obj.draft == true then return nil, Errors.new(K.API_CHANGED, "draft release ignored") end

    local rel = {
        tag = tag,
        version = sv.text,
        semver = sv,
        name = type(obj.name) == "string" and obj.name:sub(1, 120) or tag,
        published_at = type(obj.published_at) == "string" and obj.published_at:sub(1, 40) or nil,
        prerelease = obj.prerelease == true or Semver.isPrerelease(sv),
        notes = type(obj.body) == "string" and obj.body or "",
        assets = {},
    }
    if #rel.notes > self.max_notes_chars then
        rel.notes = rel.notes:sub(1, self.max_notes_chars) .. "\n[...]"
    end

    local want = GitHub.assetNames(rel.version)
    local by_name = {}
    for _, a in ipairs(type(obj.assets) == "table" and obj.assets or {}) do
        if type(a) == "table" and type(a.name) == "string" then by_name[a.name] = a end
    end
    for key, name in pairs(want) do
        local a = by_name[name]
        if a then
            local expected = self:downloadUrl(tag, name)
            local size = tonumber(a.size)
            local digest = type(a.digest) == "string" and a.digest:match("^sha256:(%x+)$")
            if digest and #digest ~= 64 then digest = nil end
            if a.browser_download_url == expected and size and size > 0 and size == math.floor(size)
                and (a.state == nil or a.state == "uploaded") then
                rel.assets[key] = {
                    name = name, url = expected, size = size, digest = digest and digest:lower() or nil,
                }
            end
        end
    end
    local missing = {}
    for _, key in ipairs({ "zip", "sha256", "manifest" }) do
        if not rel.assets[key] then missing[#missing + 1] = want[key] end
    end
    if #missing > 0 then
        rel.installable = false
        rel.reason = "release is missing: " .. table.concat(missing, ", ")
    elseif rel.assets.zip.size > self.max_zip_bytes then
        rel.installable = false
        rel.reason = "package is larger than the allowed maximum"
    elseif rel.assets.sha256.size > self.max_meta_bytes or rel.assets.manifest.size > self.max_meta_bytes then
        rel.installable = false
        rel.reason = "metadata files are larger than allowed"
    else
        rel.installable = true
    end
    return rel
end

-- Latest release. include_prereleases=false uses GET /releases/latest (GitHub excludes drafts and
-- pre-releases there); true lists releases and picks the highest SemVer. Returns release, or
-- nil, nil when the repository has no suitable release, or nil, err.
function GitHub:latest(include_prereleases)
    local base = string.format("%s/repos/%s/releases", self.api_base, self.repo)
    if not include_prereleases then
        local resp, err = self.http:get(base .. "/latest", HEADERS, self.max_api_bytes)
        if not resp then
            if err and err.kind == K.NOT_FOUND then return nil, nil end
            return nil, apiError(err)
        end
        local obj, jerr = Json.decode(resp.body)
        if not obj then return nil, jerr end
        local rel, perr = self:parseRelease(obj)
        if not rel then return nil, perr end
        if rel.prerelease then return nil, nil end
        return rel
    end
    local resp, err = self.http:get(base .. "?per_page=20", HEADERS, self.max_api_bytes)
    if not resp then return nil, apiError(err) end
    local list, jerr = Json.decode(resp.body)
    if not list then return nil, jerr end
    local best
    for _, obj in ipairs(list) do
        local rel = self:parseRelease(obj)
        if rel and (not best or Semver.compare(rel.semver, best.semver) > 0) then best = rel end
    end
    return best
end

-- Download one of the release's selected assets. Only URLs this provider built are accepted.
function GitHub:download(asset)
    if type(asset) ~= "table" or type(asset.url) ~= "string"
        or asset.url:sub(1, #self.repo + 20) ~= "https://github.com/" .. self.repo .. "/" then
        return nil, Errors.new(K.FORBIDDEN_URL, "asset is not from the configured repository")
    end
    local resp, err = self.http:get(asset.url, nil, asset.size + 1024)
    if not resp then return nil, apiError(err) end
    return resp.body
end

return GitHub
