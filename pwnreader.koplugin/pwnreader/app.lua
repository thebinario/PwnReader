-- Composition root (device only): wires transport, HTTP policy, provider, storage and services.
local Config = require("pwnreader/config")

local App = {}
local instance

function App.get()
    if instance then return instance end
    local DataStorage = require("datastorage")
    local Http = require("pwnreader/core/http")
    local Transport = require("pwnreader/core/transport")
    local Storage = require("pwnreader/core/storage")
    local HackerOne = require("pwnreader/providers/hackerone")
    local Library = require("pwnreader/services/library_service")
    local ReportService = require("pwnreader/services/report_service")

    local storage = Storage.new(DataStorage:getDataDir() .. "/" .. Config.DATA_SUBDIR)
    local http = Http.new({
        transport = Transport.new({ user_agent = Config.USER_AGENT }),
        sleep = function(s) require("socket").sleep(s) end,
        max_retries = Config.HTTP.MAX_RETRIES,
        base_delay = Config.HTTP.BASE_DELAY,
        max_delay = Config.HTTP.MAX_DELAY,
        max_redirects = Config.HTTP.MAX_REDIRECTS,
        block_timeout = Config.HTTP.BLOCK_TIMEOUT,
        total_timeout = Config.HTTP.TOTAL_TIMEOUT,
        allowed_hosts = Config.ALLOWED_HOSTS,
    })
    local library = Library.new(storage)
    instance = {
        storage = storage,
        library = library,
        service = ReportService.new(HackerOne.new(http), library, storage),
    }
    return instance
end

return App
