-- Thin wrapper over KOReader's `json` module so decoding never throws and always validates.
local Errors = require("pwnreader/core/errors")

local M = {}

function M.decode(str)
    if type(str) ~= "string" or str == "" then
        return nil, Errors.new(Errors.KIND.INVALID_RESPONSE, "empty response body")
    end
    local JSON = require("json")
    local ok, result = pcall(JSON.decode, str)
    if not ok or type(result) ~= "table" then
        return nil, Errors.new(Errors.KIND.INVALID_RESPONSE, "response is not valid JSON")
    end
    return result
end

function M.encode(value)
    local JSON = require("json")
    local ok, result = pcall(JSON.encode, value)
    if not ok or type(result) ~= "string" then
        return nil, Errors.new(Errors.KIND.INVALID_INPUT, "value cannot be encoded as JSON")
    end
    return result
end

return M
