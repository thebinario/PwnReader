-- Transactional install / rollback of the plugin code folder.
--
-- The running code folder is never modified in place. A complete copy of the new version is
-- prepared next to it (`pwnreader.koplugin.new`; names not ending in ".koplugin" are ignored by
-- KOReader's plugin loader), then swapped with two renames inside the same directory:
--   current -> pwnreader.koplugin.old,   .new -> current
-- Rename failure at either step restores the previous folder. Personal data lives in the data
-- directory and is never touched here. The swap is "confirmed" only after the new version starts
-- (see Installer:recover).
local Errors = require("pwnreader/core/errors")
local Fs = require("pwnreader/core/fs")
local Backup = require("pwnreader/services/backup_service")
local K = Errors.KIND

local Installer = {}
Installer.__index = Installer

-- o: fs, plugin_dir, data_dir, state (UpdateState), backups (Backup), version, data_schema, now
function Installer.new(o)
    local self = setmetatable({}, Installer)
    for k, v in pairs(o) do self[k] = v end
    self.now = o.now or os.time
    self.new_dir = o.plugin_dir .. ".new"
    self.old_dir = o.plugin_dir .. ".old"
    return self
end

local function fail(kind, msg) return nil, Errors.new(kind, msg) end

-- Swap `replacement` into `current`'s place; the previous folder ends up at `old`.
function Installer:swap(replacement)
    local fs = self.fs
    local rok, rerr = Fs.removeTree(fs, self.old_dir)
    if not rok then return nil, rerr end
    if not fs.rename(self.plugin_dir, self.old_dir) then
        return fail(K.STORAGE, "cannot move the installed plugin aside; nothing was changed")
    end
    if not fs.rename(replacement, self.plugin_dir) then
        if not fs.rename(self.old_dir, self.plugin_dir) then
            return fail(K.STORAGE, "CRITICAL: could not restore the previous plugin; see docs/OTA_UPDATES.md (manual recovery)")
        end
        return fail(K.STORAGE, "cannot put the new version in place; the previous version was restored")
    end
    return true
end

function Installer:checkSpace(needed)
    local free = self.fs.free(self.data_dir)
    if free and free < needed then
        return fail(K.STORAGE, string.format("not enough free space (need about %d KB)", math.ceil(needed / 1024)))
    end
    return true
end

local function code_size(self, dir) return Fs.totalSize(self.fs, dir) or 0 end

-- Install the package staged at `staging_code` (a directory holding the new plugin folder contents).
-- target: { version, data_schema }
function Installer:install(staging_code, target)
    local fs = self.fs
    if self.plugin_dir:match("[^/]+$") ~= "pwnreader.koplugin" then
        return fail(K.UNSUPPORTED, "the plugin is not installed as 'pwnreader.koplugin'; refusing to update")
    end
    local complete, missing = Backup.looksComplete(fs, staging_code)
    if not complete then return fail(K.INVALID_RESPONSE, "staged package is incomplete (" .. missing .. ")") end
    if target.data_schema < self.data_schema then
        return fail(K.UNSUPPORTED, "this update would downgrade the data format; refusing")
    end

    local size = code_size(self, staging_code)
    local ok, err = self:checkSpace(size * 3 + 256 * 1024)
    if not ok then return nil, err end

    -- 1. Backup of the working version (required for the transaction, even if the user keeps none).
    local bok, berr = self.backups:create(self.version, self.plugin_dir, self.data_schema)
    if not bok then return nil, berr end

    -- 2. Prepare a full copy beside the plugin folder (copy, not rename: avoids cross-device moves).
    local rok, rerr = Fs.removeTree(fs, self.new_dir)
    if not rok then return nil, rerr end
    local cok, cerr = Fs.copyTree(fs, staging_code, self.new_dir)
    if not cok then Fs.removeTree(fs, self.new_dir); return nil, cerr end
    local vok, missing2 = Backup.looksComplete(fs, self.new_dir)
    if not vok then Fs.removeTree(fs, self.new_dir); return fail(K.STORAGE, "copied package is incomplete (" .. missing2 .. ")") end

    -- 3. Record intent, swap, record result.
    self.state:update({ phase = "swapping", action = "install", from = self.version, to = target.version })
    local sok, serr = self:swap(self.new_dir)
    if not sok then
        self.state:update({ phase = "failed", error = serr.message })
        Fs.removeTree(fs, self.new_dir)
        return nil, serr
    end
    self.state:update({ phase = "restart_pending", action = "install", from = self.version, to = target.version,
        installed_at = self.now() })
    return { from = self.version, to = target.version }
end

-- Restore the most recent backup. The version being replaced is itself backed up first.
function Installer:rollback()
    local fs = self.fs
    local list = self.backups:list()
    local pick
    for _, b in ipairs(list) do
        if b.version ~= self.version then pick = b; break end
    end
    if not pick then return fail(K.NOT_FOUND, "no previous version is available to restore") end
    if pick.data_schema > self.data_schema then
        return fail(K.UNSUPPORTED, "the saved version uses a newer data format; refusing to roll back")
    end
    local size = code_size(self, pick.path)
    local ok, err = self:checkSpace(size * 3 + 256 * 1024)
    if not ok then return nil, err end

    local bok, berr = self.backups:create(self.version, self.plugin_dir, self.data_schema)
    if not bok then return nil, berr end
    local rok, rerr = Fs.removeTree(fs, self.new_dir)
    if not rok then return nil, rerr end
    local cok, cerr = Fs.copyTree(fs, pick.path, self.new_dir)
    if not cok then Fs.removeTree(fs, self.new_dir); return nil, cerr end
    local vok, missing = Backup.looksComplete(fs, self.new_dir)
    if not vok then Fs.removeTree(fs, self.new_dir); return fail(K.STORAGE, "backup is incomplete (" .. missing .. ")") end

    self.state:update({ phase = "swapping", action = "rollback", from = self.version, to = pick.version })
    local sok, serr = self:swap(self.new_dir)
    if not sok then
        self.state:update({ phase = "failed", error = serr.message })
        Fs.removeTree(fs, self.new_dir)
        return nil, serr
    end
    self.state:update({ phase = "restart_pending", action = "rollback", from = self.version, to = pick.version,
        installed_at = self.now() })
    self.backups:prune(2)
    return { from = self.version, to = pick.version }
end

-- Called when the plugin starts. Confirms a finished install/rollback once the new code is the
-- code that is running, and cleans up after an interrupted one. Returns a description or nil.
function Installer:recover(keep_backup)
    local fs = self.fs
    local st = self.state:get()
    local result
    if st.phase == "restart_pending" and st.to == self.version then
        Fs.removeTree(fs, self.old_dir)
        Fs.removeTree(fs, self.new_dir)
        Fs.removeTree(fs, self.data_dir .. "/update")
        self.state:update({ phase = "confirmed", confirmed_version = self.version, confirmed_at = self.now() })
        self.backups:prune(keep_backup and 2 or 0)
        result = { confirmed = self.version, action = st.action, from = st.from }
    elseif st.phase == "swapping" then
        -- Interrupted: if the swap did not complete, the running code is still the old one.
        if fs.mode(self.new_dir) then Fs.removeTree(fs, self.new_dir) end
        self.state:update({ phase = "interrupted" })
        result = { interrupted = true }
    end
    return result
end

return Installer
