-- Device transport: LuaSocket + LuaSec with TLS verification enforced by PwnReader itself.
--
-- Why not just ssl.https.request? KOReader only began shipping LuaSec with verification on by
-- default in late 2026 (koreader-base a85fba9e97). Older builds use LuaSec's upstream default
-- `verify = "none"`, which would silently accept forged certificates. This transport therefore
-- always requests `verify = "peer"`, supplies a CA bundle, and performs its own hostname check.
-- If no CA bundle can be found it FAILS CLOSED; it never falls back to an unverified connection.
--
-- Pattern adapted from LuaSec's ssl/https.lua (MIT, (C) 2009-2023 PUC-Rio).
-- Requires KOReader runtime modules; not loadable in plain Lua (see tests/helpers for stubs).
local Errors = require("pwnreader/core/errors")
local K = Errors.KIND

local M = {}

local CA_CANDIDATES = {
    "data/ca-bundle.crt",                       -- KOReader bundle (cwd = KOReader dir)
    "/etc/ssl/certs/ca-certificates.crt",
    "/etc/pki/tls/certs/ca-bundle.crt",
    "/etc/ssl/cert.pem",
}

local function fileExists(path)
    local f = io.open(path, "rb")
    if f then f:close() return true end
    return false
end

function M.findCaFile()
    local ok, ssl = pcall(require, "ssl")
    if ok and type(ssl) == "table" and type(ssl.get_system_ca) == "function" then
        local ok2, file = pcall(ssl.get_system_ca)
        if ok2 and type(file) == "string" and fileExists(file) then return file end
    end
    for _, p in ipairs(CA_CANDIDATES) do
        if fileExists(p) then return p end
    end
    return nil
end

-- Match a certificate DNS name (possibly "*.example.com") against a host name.
function M.matchHostname(host, pattern)
    host, pattern = host:lower(), pattern:lower()
    if pattern:sub(1, 2) == "*." then
        local rest = pattern:sub(3)
        if not rest:find(".", 1, true) then return false end -- reject "*.com"
        local first, tail = host:match("^([^.]+)%.(.+)$")
        return first ~= nil and tail == rest
    end
    return host == pattern
end

-- Verify the peer certificate covers `host`. SAN dNSNames win; CN only if no SAN present.
local function checkHostname(sock, host)
    local cert = sock:getpeercertificate()
    if not cert then return nil, "no peer certificate" end
    local ok_ext, exts = pcall(cert.extensions, cert)
    local san = ok_ext and type(exts) == "table" and exts["2.5.29.17"]
    if san and san.dNSName then
        for _, name in ipairs(san.dNSName) do
            if M.matchHostname(host, name) then return true end
        end
        return nil, "hostname does not match certificate"
    end
    local ok_sub, subject = pcall(cert.subject, cert)
    if ok_sub and type(subject) == "table" then
        for _, v in ipairs(subject) do
            if v.name == "commonName" then
                if M.matchHostname(host, v.value) then return true end
                break
            end
        end
    end
    return nil, "hostname does not match certificate"
end
M._checkHostname = checkHostname

local function secureCreate(cafile, timeout)
    local socket = require("socket")
    local ssl = require("ssl")
    local try = socket.try
    local params = {
        mode = "client",
        protocol = "any",
        options = { "all", "no_sslv2", "no_sslv3", "no_tlsv1" },
        verify = "peer",
        cafile = cafile,
    }
    return function()
        local conn = {}
        conn.sock = try(socket.tcp())
        local settimeout = getmetatable(conn.sock).__index.settimeout
        function conn:settimeout()
            return settimeout(self.sock, timeout)
        end
        function conn:connect(host, port)
            try(self.sock:connect(host, port))
            self.sock = try(ssl.wrap(self.sock, params))
            self.sock:sni(host)
            self.sock:settimeout(timeout)
            try(self.sock:dohandshake())
            try(checkHostname(self.sock, host))
            for name, method in pairs(getmetatable(self.sock).__index) do
                if type(method) == "function" then
                    conn[name] = function(c, ...) return method(c.sock, ...) end
                end
            end
            return 1
        end
        return conn
    end
end

local function classify(err)
    local s = tostring(err or "")
    if s == "too_large" then return Errors.new(K.TOO_LARGE, "response too large") end
    if s:find("timeout", 1, true) or s == "wantread" or s == "wantwrite" then
        return Errors.new(K.TIMEOUT, s)
    end
    if s:find("certificate", 1, true) or s:find("hostname", 1, true) or s:find("handshake", 1, true) then
        return Errors.new(K.TLS, s)
    end
    return Errors.new(K.NETWORK, s)
end

-- opts: { user_agent = string }
function M.new(opts)
    opts = opts or {}
    return function(req)
        local cafile = M.findCaFile()
        if not cafile then
            return nil, Errors.new(K.TLS, "no CA certificate bundle found; refusing unverified TLS")
        end

        local http = require("socket.http")
        local ltn12 = require("ltn12")
        local socketutil = require("socketutil")

        local chunks, total, max = {}, 0, req.max_bytes
        local function sink(chunk)
            if chunk then
                total = total + #chunk
                if total > max then return nil, "too_large" end
                chunks[#chunks + 1] = chunk
            end
            return 1
        end

        local headers = { ["user-agent"] = opts.user_agent or "PwnReader" }
        for k, v in pairs(req.headers or {}) do headers[k:lower()] = v end
        local source
        if req.body then
            headers["content-length"] = tostring(#req.body)
            source = ltn12.source.string(req.body)
        end

        socketutil:set_timeout(req.block_timeout, req.total_timeout)
        local ok, code, resp_headers = http.request({
            url = req.url,
            method = req.method,
            headers = headers,
            source = source,
            sink = sink,
            create = secureCreate(cafile, req.block_timeout),
            redirect = false,
        })
        socketutil:reset_timeout()

        if not ok then return nil, classify(code) end
        if type(code) ~= "number" then return nil, classify(code) end
        return { status = code, headers = resp_headers or {}, body = table.concat(chunks) }
    end
end

return M
