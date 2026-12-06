-- HTTP client policy layer: URL validation, host allowlist, redirects, retry with exponential
-- backoff, HTTP 429/Retry-After handling and response size limits.
--
-- The actual socket work is delegated to an injectable `transport` function so this logic is
-- unit-testable off-device. The device transport lives in core/transport.lua.
--
-- transport(req) -> resp | nil, err
--   req  = { method, url, headers, body, max_bytes, block_timeout, total_timeout }
--   resp = { status = number, headers = {lowercase name -> string}, body = string }
--   err  = Errors.new(kind, message)   (kind: network | timeout | tls | too_large)
local Errors = require("pwnreader/core/errors")
local K = Errors.KIND

local Http = {}
Http.__index = Http

local DEFAULTS = {
    max_retries = 2,
    base_delay = 1,
    max_delay = 30,
    max_redirects = 3,
    max_bytes = 2 * 1024 * 1024,
    allowed_hosts = { "hackerone.com" },
}

function Http.new(opts)
    assert(type(opts) == "table" and type(opts.transport) == "function", "transport required")
    local self = setmetatable({}, Http)
    for k, v in pairs(DEFAULTS) do self[k] = v end
    for k, v in pairs(opts) do self[k] = v end
    self.sleep = opts.sleep or function() end
    return self
end

-- Parse an absolute https URL. Returns table or nil, err.
function Http.parseUrl(url)
    if type(url) ~= "string" or #url > 4096 or url:find("[%c%s]") then
        return nil, Errors.new(K.FORBIDDEN_URL, "malformed URL")
    end
    local scheme, authority, rest = url:match("^(%a[%w+.-]*)://([^/?#]*)(.*)$")
    if not scheme then
        return nil, Errors.new(K.FORBIDDEN_URL, "malformed URL")
    end
    scheme = scheme:lower()
    if scheme ~= "https" then
        return nil, Errors.new(K.FORBIDDEN_URL, "only https URLs are allowed")
    end
    if authority:find("@", 1, true) then
        return nil, Errors.new(K.FORBIDDEN_URL, "credentials in URL are not allowed")
    end
    local host, port = authority:match("^([^:]+):(%d+)$")
    host = (host or authority):lower()
    if host == "" or not host:match("^[%w.-]+$") then
        return nil, Errors.new(K.FORBIDDEN_URL, "invalid host")
    end
    if port and port ~= "443" then
        return nil, Errors.new(K.FORBIDDEN_URL, "non-standard port not allowed")
    end
    local path = rest:gsub("#.*$", "")
    if path == "" then path = "/" end
    if path:sub(1, 1) == "?" then path = "/" .. path end
    return { scheme = scheme, host = host, path = path, url = "https://" .. host .. path }
end

-- `exact`: only the listed hosts themselves (no subdomains), used by the updater.
function Http.hostAllowed(host, allowed, exact)
    for _, a in ipairs(allowed) do
        if host == a or (not exact and host:sub(-(#a + 1)) == "." .. a) then return true end
    end
    return false
end

-- Resolve a Location header against the URL it came from.
function Http.resolveLocation(base, location)
    if location:match("^%a[%w+.-]*://") then return location end
    if location:sub(1, 2) == "//" then return "https:" .. location end
    if location:sub(1, 1) == "/" then return "https://" .. base.host .. location end
    return nil
end

local function backoff(self, attempt)
    return math.min(self.base_delay * (2 ^ attempt), self.max_delay)
end

local function retryAfter(self, headers)
    local v = headers and headers["retry-after"]
    local n = v and tonumber(v)
    if n and n >= 0 then return math.min(n, self.max_delay) end
    return nil
end

-- Perform a request applying all policies. Returns resp or nil, err.
function Http:request(req)
    local parsed, perr = Http.parseUrl(req.url)
    if not parsed then return nil, perr end

    local redirects = 0
    local attempt = 0
    local last_err

    while true do
        if not Http.hostAllowed(parsed.host, self.allowed_hosts, self.exact_hosts) then
            return nil, Errors.new(K.FORBIDDEN_URL, "host not allowed: " .. parsed.host)
        end

        local resp, terr = self.transport({
            method = req.method or "GET",
            url = parsed.url,
            headers = req.headers or {},
            body = req.body,
            max_bytes = req.max_bytes or self.max_bytes,
            block_timeout = self.block_timeout,
            total_timeout = self.total_timeout,
        })

        local retry_delay
        if not resp then
            last_err = terr or Errors.new(K.NETWORK, "request failed")
            if last_err.kind == K.TOO_LARGE or last_err.kind == K.TLS then
                return nil, last_err -- never retried
            end
            retry_delay = backoff(self, attempt)
        else
            local status = resp.status
            if status >= 300 and status < 400 and status ~= 304 then
                local loc = resp.headers and resp.headers["location"]
                if not loc then
                    return nil, Errors.new(K.HTTP, "redirect without Location", { status = status })
                end
                redirects = redirects + 1
                if redirects > self.max_redirects then
                    return nil, Errors.new(K.HTTP, "too many redirects", { status = status })
                end
                local target = Http.resolveLocation(parsed, loc)
                if not target then
                    return nil, Errors.new(K.FORBIDDEN_URL, "unsupported redirect target")
                end
                parsed, perr = Http.parseUrl(target)
                if not parsed then return nil, perr end
                -- A redirect does not consume a retry; loop with the new target.
                goto continue
            elseif status >= 200 and status < 300 then
                return resp
            elseif status == 429 or status == 503 then
                local ra = retryAfter(self, resp.headers)
                last_err = Errors.new(status == 429 and K.RATE_LIMITED or K.HTTP,
                    "HTTP " .. status, { status = status, retry_after = ra })
                retry_delay = ra or backoff(self, attempt)
            elseif status >= 500 then
                last_err = Errors.new(K.HTTP, "HTTP " .. status, { status = status })
                retry_delay = backoff(self, attempt)
            elseif status == 404 or status == 410 then
                return nil, Errors.new(K.NOT_FOUND, "HTTP " .. status, { status = status })
            else
                return nil, Errors.new(K.HTTP, "HTTP " .. status, { status = status })
            end
        end

        if attempt >= self.max_retries then
            return nil, last_err
        end
        attempt = attempt + 1
        self.sleep(retry_delay)
        ::continue::
    end
end

function Http:get(url, headers, max_bytes)
    return self:request({ method = "GET", url = url, headers = headers, max_bytes = max_bytes })
end

function Http:post(url, body, headers, max_bytes)
    return self:request({ method = "POST", url = url, body = body, headers = headers, max_bytes = max_bytes })
end

return Http
