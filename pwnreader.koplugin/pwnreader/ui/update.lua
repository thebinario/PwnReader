-- Settings > Software Update: check GitHub Releases, download + verify, install, roll back.
-- Everything is user-initiated and confirmed; nothing installs silently. Built only from KOReader's
-- native widgets (ButtonDialog, ConfirmBox, TextViewer, InfoMessage).
local UIManager = require("ui/uimanager")
local ButtonDialog = require("ui/widget/buttondialog")
local ConfirmBox = require("ui/widget/confirmbox")
local TextViewer = require("ui/widget/textviewer")
local Device = require("device")
local Config = require("pwnreader/config")
local Common = require("pwnreader/ui/common")
local _ = require("gettext")

local UpdateUI = {}

local function formatSize(bytes)
    if not bytes then return _("unknown") end
    if bytes >= 1024 * 1024 then return string.format("%.1f MB", bytes / 1024 / 1024) end
    return string.format("%.0f KB", math.max(1, bytes / 1024))
end

local STATUS_TEXT = {
    available = _("Update available"),
    current = _("Up to date"),
    older = _("Installed version is newer than the latest release"),
    none = _("No release found"),
    not_installable = _("A newer release exists but cannot be installed in-app"),
}

function UpdateUI.statusText(state)
    if state.phase == "restart_pending" then return _("Restart KOReader to finish the update") end
    return state.status and STATUS_TEXT[state.status] or _("Not checked yet")
end

local function describe(state, backups)
    local lines = { _("Installed") .. ": v" .. Config.VERSION }
    local latest = state.latest
    if latest then
        lines[#lines + 1] = _("Latest") .. ": v" .. latest.version .. (latest.prerelease and (" (" .. _("pre-release") .. ")") or "")
    else
        lines[#lines + 1] = _("Latest") .. ": " .. _("unknown")
    end
    lines[#lines + 1] = _("Last checked") .. ": " .. (state.last_checked and os.date("%Y-%m-%d %H:%M", state.last_checked) or _("never"))
    lines[#lines + 1] = _("Status") .. ": " .. UpdateUI.statusText(state)
    if state.status == "available" and latest then
        lines[#lines + 1] = ""
        lines[#lines + 1] = _("Download size") .. ": " .. formatSize(latest.size)
    end
    if state.status == "not_installable" and latest and latest.reason then
        lines[#lines + 1] = latest.reason
    end
    if backups and backups[1] then
        lines[#lines + 1] = ""
        lines[#lines + 1] = _("Previous version saved") .. ": v" .. backups[1].version
    end
    return table.concat(lines, "\n")
end

local function offerRestart(app_module)
    app_module.restart_pending = true
    local can_restart = type(Device.canRestart) == "function" and Device:canRestart()
    if can_restart then
        UIManager:show(ConfirmBox:new{
            text = _("PwnReader was changed on disk. Restart KOReader now to start using it?"),
            ok_text = _("Restart"), cancel_text = _("Later"),
            ok_callback = function() UIManager:restartKOReader() end,
        })
    else
        Common.toast(_("Done. Restart KOReader to start using the new PwnReader."), 6)
    end
end

-- The user-initiated actions, shared by the Software Update dialog and the Updates tab.
-- hooks = { refresh = function() (re-render after state changed), dismiss = function() (close the host UI) }
function UpdateUI.actions(plugin, hooks)
    local app_module = require("pwnreader/app")
    local up = app_module.updater()

    local function check()
        Common.whenOnline(function()
            Common.busy(_("Checking for updates…"), function() return up.update:check() end, function(result, err)
                if not result then return Common.showError(err) end
                hooks.refresh()
            end)
        end)
    end

    local function install()
        local staged = up.update.staged
        if not staged then return end
        if not up.installer then return Common.toast(_("This installation cannot be updated in-app."), 5) end
        UIManager:show(ConfirmBox:new{
            text = string.format(_("Install PwnReader v%s?\n\nv%s will be backed up first and can be restored. Your downloads, favorites and history are not touched. KOReader must restart afterwards."),
                staged.version, Config.VERSION),
            ok_text = _("Install"),
            ok_callback = function()
                Common.busy(_("Installing…"), function() return up.installer:install(staged.code_dir, staged) end,
                    function(result, err)
                        if not result then return Common.showError(err) end
                        up.update:cleanup()
                        hooks.dismiss()
                        offerRestart(app_module)
                    end)
            end,
        })
    end

    local function download()
        local rel = up.update.release
        if not rel then return check() end
        Common.whenOnline(function()
            Common.busy(_("Downloading and verifying…"), function() return up.update:download() end, function(staged, err)
                if not staged then return Common.showError(err) end
                Common.toast(_("Download verified (SHA-256). Ready to install."), 4)
                hooks.refresh()
            end)
        end)
    end

    local function restore()
        local list = up.backups:list()
        local target
        for _i, b in ipairs(list) do if b.version ~= Config.VERSION then target = b; break end end
        if not target then return Common.toast(_("No previous version is available."), 4) end
        if not up.installer then return Common.toast(_("This installation cannot be updated in-app."), 5) end
        UIManager:show(ConfirmBox:new{
            text = string.format(_("Restore PwnReader v%s?\n\nThe current v%s is backed up first. Your data is not touched. KOReader must restart afterwards."),
                target.version, Config.VERSION),
            ok_text = _("Restore"),
            ok_callback = function()
                Common.busy(_("Restoring…"), function() return up.installer:rollback() end, function(result, err)
                    if not result then return Common.showError(err) end
                    hooks.dismiss()
                    offerRestart(app_module)
                end)
            end,
        })
    end

    local function showNotes()
        local latest = up.state:get().latest
        if not latest then return Common.toast(_("Check for updates first."), 3) end
        UIManager:show(TextViewer:new{
            title = "PwnReader v" .. latest.version,
            text = (latest.notes ~= "" and latest.notes or _("No release notes were published.")),
        })
    end

    return { check = check, install = install, download = download, restore = restore, notes = showNotes }
end

function UpdateUI.show(plugin)
    local app_module = require("pwnreader/app")
    local up = app_module.updater()
    local dialog

    local function reopen()
        if dialog then UIManager:close(dialog) end
        UpdateUI.show(plugin)
    end
    local act = UpdateUI.actions(plugin, { refresh = reopen, dismiss = function()
        if dialog then UIManager:close(dialog) end
    end })

    local state = up.state:get()
    local backups = up.backups:list()
    local rows = { { { text = _("Check for updates"), callback = act.check } } }
    -- Nothing to install or download while a finished install waits for KOReader to restart.
    local awaiting_restart = app_module.restart_pending or state.phase == "restart_pending"
    if not awaiting_restart and up.update.staged then
        rows[#rows + 1] = { { text = _("Install update"), callback = act.install } }
    elseif not awaiting_restart and state.status == "available" and state.latest and state.latest.installable then
        rows[#rows + 1] = { { text = _("Download update"), callback = act.download } }
    end
    if state.latest and state.latest ~= false then
        rows[#rows + 1] = { { text = _("Release notes"), callback = act.notes } }
    end
    for _i, b in ipairs(backups) do
        if b.version ~= Config.VERSION then
            rows[#rows + 1] = { { text = _("Restore previous version") .. " (v" .. b.version .. ")", callback = act.restore } }
            break
        end
    end
    rows[#rows + 1] = { { text = _("Close"), callback = function() UIManager:close(dialog) end } }

    dialog = ButtonDialog:new{ title = _("Software Update") .. "\n\n" .. describe(state, backups), buttons = rows }
    UIManager:show(dialog)
end

-- Silent startup check: respects the interval, never enables Wi-Fi, never installs.
-- Returns a message to show when an update is available, else nil.
function UpdateUI.backgroundCheck()
    local NetworkMgr = require("ui/network/manager")
    local app_module = require("pwnreader/app")
    local up = app_module.updater()
    if not up.state:settings().check_on_startup then return nil end
    if not NetworkMgr:isConnected() then return nil end
    if not up.update:checkDue(Config.UPDATE.CHECK_INTERVAL) then return nil end
    local result = up.update:check()
    if result and result.status == "available" and result.release then
        return string.format(_("PwnReader v%s is available (Settings > Software Update)."), result.release.version)
    end
    return nil
end

UpdateUI.describe, UpdateUI.formatSize = describe, formatSize
return UpdateUI
