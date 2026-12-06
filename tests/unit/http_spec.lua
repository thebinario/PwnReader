local Http = require("pwnreader/core/http")

-- Scripted transport: each call pops the next response/err from `script`.
local function make(script, opts)
    local calls, sleeps = {}, {}
    local o = { transport = function(req)
        calls[#calls + 1] = req
        local step = table.remove(script, 1)
        assert(step, "transport called more often than scripted")
        if step.err then return nil, step.err end
        return step
    end, sleep = function(s) sleeps[#sleeps + 1] = s end }
    for k, v in pairs(opts or {}) do o[k] = v end
    return Http.new(o), calls, sleeps
end
local function netErr(kind) return { kind = kind or "network", message = "x", is_pwnreader_error = true } end

describe("Http.parseUrl", function()
    it("accepts plain https URLs", function()
        local p = Http.parseUrl("https://HackerOne.com/graphql?x=1#frag")
        eq(p.host, "hackerone.com"); eq(p.path, "/graphql?x=1")
    end)
    it("rejects http, userinfo, odd ports, whitespace and junk", function()
        falsy(Http.parseUrl("http://hackerone.com/"))
        falsy(Http.parseUrl("https://user:pw@hackerone.com/"))
        falsy(Http.parseUrl("https://hackerone.com:8443/"))
        falsy(Http.parseUrl("https://hacker one.com/"))
        falsy(Http.parseUrl("javascript:alert(1)"))
        falsy(Http.parseUrl("https://hackerone.com/\r\nX: y"))
        falsy(Http.parseUrl(nil))
    end)
end)

describe("Http.hostAllowed", function()
    it("matches host and subdomains but not look-alikes", function()
        local a = { "hackerone.com" }
        truthy(Http.hostAllowed("hackerone.com", a))
        truthy(Http.hostAllowed("api.hackerone.com", a))
        falsy(Http.hostAllowed("evilhackerone.com", a))
        falsy(Http.hostAllowed("hackerone.com.evil.net", a))
    end)
end)

describe("Http:request", function()
    it("returns the response on 200", function()
        local http = make({ { status = 200, headers = {}, body = "ok" } })
        eq(http:get("https://hackerone.com/x").body, "ok")
    end)

    it("refuses hosts outside the allowlist without touching the network", function()
        local http, calls = make({})
        local r, err = http:get("https://example.com/")
        falsy(r); eq(err.kind, "forbidden_url"); eq(#calls, 0)
    end)

    it("retries network errors with exponential backoff then gives up", function()
        local http, calls, sleeps = make({ { err = netErr() }, { err = netErr() }, { err = netErr() } })
        local r, err = http:get("https://hackerone.com/")
        falsy(r); eq(err.kind, "network"); eq(#calls, 3)
        eq(sleeps[1], 1); eq(sleeps[2], 2)
    end)

    it("recovers when a retry succeeds", function()
        local http, calls = make({ { err = netErr("timeout") }, { status = 200, headers = {}, body = "b" } })
        eq(http:get("https://hackerone.com/").body, "b"); eq(#calls, 2)
    end)

    it("honours Retry-After on 429 (capped) and reports rate_limited when exhausted", function()
        local script = {}
        for i = 1, 3 do script[i] = { status = 429, headers = { ["retry-after"] = "999" }, body = "" } end
        local http, _, sleeps = make(script)
        local r, err = http:get("https://hackerone.com/")
        falsy(r); eq(err.kind, "rate_limited"); eq(err.status, 429)
        eq(sleeps[1], 30, "Retry-After must be capped at max_delay")
    end)

    it("uses a small Retry-After as given", function()
        local http, _, sleeps = make({ { status = 429, headers = { ["retry-after"] = "3" }, body = "" },
            { status = 200, headers = {}, body = "z" } })
        eq(http:get("https://hackerone.com/").body, "z"); eq(sleeps[1], 3)
    end)

    it("never retries oversized responses or TLS failures", function()
        local http, calls = make({ { err = netErr("too_large") } })
        eq(select(2, http:get("https://hackerone.com/")).kind, "too_large"); eq(#calls, 1)
        local http2, calls2 = make({ { err = netErr("tls") } })
        eq(select(2, http2:get("https://hackerone.com/")).kind, "tls"); eq(#calls2, 1)
    end)

    it("maps 404 to not_found without retrying and other 4xx to http", function()
        local http, calls = make({ { status = 404, headers = {}, body = "" } })
        eq(select(2, http:get("https://hackerone.com/")).kind, "not_found"); eq(#calls, 1)
        local http2 = make({ { status = 403, headers = {}, body = "" } })
        eq(select(2, http2:get("https://hackerone.com/")).kind, "http")
    end)

    it("retries 5xx", function()
        local http, calls = make({ { status = 502, headers = {}, body = "" }, { status = 200, headers = {}, body = "k" } })
        eq(http:get("https://hackerone.com/").body, "k"); eq(#calls, 2)
    end)

    it("follows same-host redirects, including relative ones", function()
        local http, calls = make({
            { status = 302, headers = { location = "/b" }, body = "" },
            { status = 200, headers = {}, body = "done" } })
        eq(http:get("https://hackerone.com/a").body, "done")
        eq(calls[2].url, "https://hackerone.com/b")
    end)

    it("blocks redirects to disallowed hosts and to http", function()
        local http = make({ { status = 301, headers = { location = "https://evil.example/x" }, body = "" } })
        eq(select(2, http:get("https://hackerone.com/")).kind, "forbidden_url")
        local http2 = make({ { status = 301, headers = { location = "http://hackerone.com/x" }, body = "" } })
        eq(select(2, http2:get("https://hackerone.com/")).kind, "forbidden_url")
    end)

    it("stops redirect loops", function()
        local script = {}
        for i = 1, 6 do script[i] = { status = 302, headers = { location = "/loop" }, body = "" } end
        local http = make(script)
        contains(select(2, http:get("https://hackerone.com/")).message, "redirects")
    end)

    it("passes the size limit and POST body to the transport", function()
        local http, calls = make({ { status = 200, headers = {}, body = "" } })
        http:post("https://hackerone.com/graphql", "{}", { ["content-type"] = "application/json" }, 1234)
        eq(calls[1].max_bytes, 1234); eq(calls[1].method, "POST"); eq(calls[1].body, "{}")
    end)
end)
