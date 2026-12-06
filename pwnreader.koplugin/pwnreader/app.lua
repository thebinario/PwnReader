-- Composition root (device only): wires transport, HTTP policy, provider, storage and services.
local Config = require("pwnreader/config")

local App = {}
local instance
local updater
local plugin_dir
local started = false

-- Set once by main.lua (KOReader's loader gives each plugin its folder as `self.path`).
function App.setPluginDir(path) plugin_dir = path end
function App.pluginDir() return plugin_dir end

-- After an install/rollback the new code is on disk but the old code is still running; further
-- lazy module loads could mix versions, so the UI asks for a restart instead.
App.restart_pending = false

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
    local service = ReportService.new(HackerOne.new(http), library, storage)

    -- Other report sources: their own HTTP policy (exact hosts only), contacted only when enabled.
    local source_http = Http.new({
        transport = Transport.new({ user_agent = Config.USER_AGENT }),
        sleep = function(s) require("socket").sleep(s) end,
        max_retries = Config.HTTP.MAX_RETRIES, base_delay = Config.HTTP.BASE_DELAY,
        max_delay = Config.HTTP.MAX_DELAY, max_redirects = Config.HTTP.MAX_REDIRECTS,
        block_timeout = Config.HTTP.BLOCK_TIMEOUT, total_timeout = Config.HTTP.TOTAL_TIMEOUT,
        allowed_hosts = Config.SOURCE_HOSTS, exact_hosts = true,
    })
    local providers = { ghsa = require("pwnreader/providers/ghsa").new(source_http) }
    local FeedProvider = require("pwnreader/providers/feed")
    for _, c in ipairs(Config.SOURCES) do
        if c.url then
            providers[c.id] = FeedProvider.new(source_http, { id = c.id, name = c.name, url = c.url, max_bytes = c.max_bytes })
        end
    end
    local sources = require("pwnreader/services/source_service").new{
        catalog = Config.SOURCES, providers = providers, storage = storage, hackerone = service,
    }
    service:setSources(sources)
    instance = {
        sources = sources,
        storage = storage,
        library = library,
        personal = require("pwnreader/services/personal_service").new(storage),
        prefs = require("pwnreader/services/preferences_service").new(storage),
        service = service,
    }
    return instance
end

-- Native updater (device only). Built lazily; building it performs no network access.
function App.updater()
    if updater then return updater end
    local DataStorage = require("datastorage")
    local Http = require("pwnreader/core/http")
    local Transport = require("pwnreader/core/transport")
    local Fs = require("pwnreader/core/fs")
    local GitHub = require("pwnreader/providers/github")
    local UpdateState = require("pwnreader/services/update_state")
    local Backup = require("pwnreader/services/backup_service")
    local Installer = require("pwnreader/services/installer_service")
    local Update = require("pwnreader/services/update_service")
    local U = Config.UPDATE

    local fs = Fs.device()
    local data_dir = DataStorage:getDataDir() .. "/" .. Config.DATA_SUBDIR
    Fs.mkdirs(fs, data_dir)
    local http = Http.new({
        transport = Transport.new({ user_agent = Config.USER_AGENT }),
        sleep = function(s) require("socket").sleep(s) end,
        max_retries = Config.HTTP.MAX_RETRIES, base_delay = Config.HTTP.BASE_DELAY,
        max_delay = Config.HTTP.MAX_DELAY, max_redirects = Config.HTTP.MAX_REDIRECTS,
        block_timeout = Config.HTTP.BLOCK_TIMEOUT, total_timeout = Config.HTTP.TOTAL_TIMEOUT,
        allowed_hosts = U.HOSTS, exact_hosts = true, max_bytes = U.MAX_API_BYTES,
    })
    local github = GitHub.new(http, {
        repo = U.REPO, api_base = U.API_BASE, max_api_bytes = U.MAX_API_BYTES, max_notes_chars = U.MAX_NOTES_CHARS,
        max_zip_bytes = U.MAX_ZIP_BYTES, max_meta_bytes = U.MAX_META_BYTES,
    })
    local state = UpdateState.new(fs, data_dir, U.DEFAULT_SETTINGS)
    local backups = Backup.new({ fs = fs, root = data_dir .. "/backup" })
    updater = {
        fs = fs, state = state, backups = backups, data_dir = data_dir,
        update = Update.new({
            github = github, fs = fs, state = state, settings = function() return state:settings() end,
            version = Config.VERSION, data_schema = Config.DATA_SCHEMA, data_dir = data_dir,
            max_zip_bytes = U.MAX_ZIP_BYTES,
        }),
        installer = plugin_dir and Installer.new({
            fs = fs, plugin_dir = plugin_dir, data_dir = data_dir, state = state, backups = backups,
            version = Config.VERSION, data_schema = Config.DATA_SCHEMA,
        }) or nil,
    }
    return updater
end

-- Runs once per KOReader process, from the plugin's init. Never raises; returns a message for the
-- user when something worth knowing happened (an update was confirmed, data needs attention).
function App.startup()
    if started then return nil end
    started = true
    local message
    local ok = pcall(function()
        local up = App.updater()
        local migration, merr = require("pwnreader/services/migration_service").run(
            require("pwnreader/core/storage").new(up.data_dir), Config.DATA_SCHEMA)
        if not migration then message = require("pwnreader/core/errors").describe(merr) end
        if up.installer then
            local r = up.installer:recover(up.state:settings().keep_backup)
            if r and r.confirmed then message = "PwnReader " .. (r.action == "rollback" and "restored to v" or "updated to v") .. r.confirmed end
        end
    end)
    if not ok then return nil end
    return message
end

return App
