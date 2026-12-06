-- Structured errors. Functions in PwnReader return `value, err` where err is built here.
local Errors = {}

Errors.KIND = {
    OFFLINE = "offline",
    NETWORK = "network",
    TIMEOUT = "timeout",
    TLS = "tls",
    RATE_LIMITED = "rate_limited",
    NOT_FOUND = "not_found",
    HTTP = "http",
    TOO_LARGE = "too_large",
    INVALID_RESPONSE = "invalid_response",
    API_CHANGED = "api_changed",
    INVALID_INPUT = "invalid_input",
    FORBIDDEN_URL = "forbidden_url",
    STORAGE = "storage",
    UNSUPPORTED = "unsupported",
}

function Errors.new(kind, message, extra)
    local e = { kind = kind, message = message or kind, is_pwnreader_error = true }
    if extra then
        for k, v in pairs(extra) do e[k] = v end
    end
    return e
end

function Errors.is(e)
    return type(e) == "table" and e.is_pwnreader_error == true
end

-- Human-readable one-liner, safe to show in an InfoMessage.
function Errors.describe(e)
    if not Errors.is(e) then return tostring(e) end
    local K = Errors.KIND
    if e.kind == K.OFFLINE then return "No network connection." end
    if e.kind == K.TIMEOUT then return "The connection timed out." end
    if e.kind == K.TLS then return "Secure connection failed: " .. e.message end
    if e.kind == K.RATE_LIMITED then
        return (e.service or "HackerOne") .. " is rate limiting requests. Try again in a minute."
    end
    if e.kind == K.NOT_FOUND then return "Not found (the report may no longer be public)." end
    if e.kind == K.API_CHANGED then
        return "HackerOne's response format changed. PwnReader needs an update."
    end
    if e.kind == K.TOO_LARGE then return "The response was too large and was discarded." end
    return e.message
end

return Errors
