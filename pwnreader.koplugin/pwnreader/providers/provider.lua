-- Provider interface. Concrete providers override what they support and report it honestly
-- through getCapabilities(); unsupported operations return an `unsupported` error.
local Errors = require("pwnreader/core/errors")

local Provider = {}
Provider.__index = Provider

Provider.OPERATIONS = {
    "getLatestReports", "getReport", "searchReports",
    "getCategories", "getReportsByCategory", "getReportsByProgram",
}

function Provider.extend(name)
    local cls = setmetatable({ name = name }, { __index = Provider })
    cls.__index = cls
    return cls
end

local function unsupported(self, op)
    return nil, Errors.new(Errors.KIND.UNSUPPORTED, self.name .. " does not support " .. op)
end

for _, op in ipairs(Provider.OPERATIONS) do
    Provider[op] = function(self) return unsupported(self, op) end
end

function Provider:getCapabilities()
    return {}
end

return Provider
