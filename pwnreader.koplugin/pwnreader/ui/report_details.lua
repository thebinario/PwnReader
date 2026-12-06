-- Report details dialog: metadata, preview and download / open / remove actions.
local UIManager = require("ui/uimanager")
local TextViewer = require("ui/widget/textviewer")
local ConfirmBox = require("ui/widget/confirmbox")
local Report = require("pwnreader/domain/report")
local Common = require("pwnreader/ui/common")
local _ = require("gettext")

local ReportDetails = {}

local PREVIEW_CHARS = 1200

local function buildText(r)
    local lines = {}
    local function add(label, value)
        if value and value ~= "" then lines[#lines + 1] = label .. ": " .. tostring(value) end
    end
    add(_("Program"), r.program or r.program_handle)
    add(_("Severity"), r.severity and r.severity:upper())
    add(_("Weakness"), r.category)
    add(_("CWE"), r.cwe)
    add(_("Bounty"), Report.formatBounty(r))
    add(_("Reporter"), r.author)
    add(_("Disclosed"), Report.shortDate(r.disclosed_at))
    add(_("Original"), r.url)
    if r.attachments and #r.attachments > 0 then
        add(_("Attachments (not downloaded)"), #r.attachments)
    end
    lines[#lines + 1] = ""
    if r.summary then
        lines[#lines + 1] = _("Summary") .. ":"
        lines[#lines + 1] = r.summary
        lines[#lines + 1] = ""
    end
    if r.content then
        local preview = r.content:sub(1, PREVIEW_CHARS)
        if #r.content > PREVIEW_CHARS then preview = preview .. "\n…" end
        lines[#lines + 1] = _("Preview") .. ":"
        lines[#lines + 1] = preview
    else
        lines[#lines + 1] = _("No public report body is available.")
    end
    return table.concat(lines, "\n")
end

-- Show details for `report` (list-level data). Fetches the full document when online.
-- opts: { on_open = fn, on_changed = fn }
function ReportDetails.show(plugin, app, report, opts)
    opts = opts or {}
    if report.content or app.library:isDownloaded(report.id) then
        return ReportDetails._display(plugin, app, report, opts)
    end
    Common.whenOnline(function()
        Common.busy(_("Loading report…"), function()
            return app.service:details(report.id)
        end, function(detail, err)
            if not detail then return Common.showError(err) end
            ReportDetails._display(plugin, app, Report.merge(report, detail), opts)
        end)
    end)
end

function ReportDetails._display(plugin, app, report, opts)
    local viewer
    local downloaded = app.library:isDownloaded(report.id)
    local function reopen() ReportDetails._display(plugin, app, report, opts) end

    local row = {}
    if downloaded then
        row[#row + 1] = { text = _("Open"), callback = function()
            UIManager:close(viewer)
            if app.personal then app.personal:recordOpened(report) end
            Common.openBook(plugin, app.library:epubPath(report.id), opts.on_open)
        end }
        row[#row + 1] = { text = _("Remove download"), callback = function()
            UIManager:show(ConfirmBox:new{
                text = _("Remove this downloaded report?"),
                ok_text = _("Remove"),
                ok_callback = function()
                    local ok, err = app.service:remove(report.id)
                    if not ok then return Common.showError(err) end
                    UIManager:close(viewer)
                    if opts.on_changed then opts.on_changed() end
                    reopen()
                end,
            })
        end }
    elseif report.content then
        row[#row + 1] = { text = _("Download"), callback = function()
            Common.busy(_("Saving report…"), function()
                return app.service:download(report.id, report)
            end, function(path, err)
                if not path then return Common.showError(err) end
                UIManager:close(viewer)
                if opts.on_changed then opts.on_changed() end
                reopen()
            end)
        end }
    end

    local second = {}
    if app.personal then
        second[#second + 1] = { text = app.personal:isFavorite(report.id) and _("Remove favorite") or _("Favorite"),
            callback = function()
                local err = select(2, app.personal:toggleFavorite(report))
                if err then return Common.showError(err) end
                UIManager:close(viewer)
                if opts.on_changed then opts.on_changed() end
                reopen()
            end }
        if downloaded then
            second[#second + 1] = { text = app.personal:isFinished(report.id) and _("Mark unread") or _("Mark as read"),
                callback = function()
                    local err = select(2, app.personal:markFinished(report, not app.personal:isFinished(report.id)))
                    if err then return Common.showError(err) end
                    UIManager:close(viewer)
                    if opts.on_changed then opts.on_changed() end
                    reopen()
                end }
        end
    end
    -- Smart Code Reader: code blocks from the loaded content, or the originals saved with the download.
    local blocks = {}
    if app.code then
        if report.content then blocks = app.code.analyze(report.content)
        elseif downloaded then blocks = app.code:loadBlocks(report.id) or {} end
    end
    if #blocks > 0 then
        second[#second + 1] = { text = string.format(_("Code blocks (%d)"), #blocks), callback = function()
            UIManager:close(viewer)
            require("pwnreader/ui/code_viewer").open(app, report, blocks, 1)
        end }
    end
    second[#second + 1] = { text = _("Close"), callback = function() UIManager:close(viewer) end }

    viewer = TextViewer:new{
        title = report.title,
        text = buildText(report),
        buttons_table = { row, second },
    }
    UIManager:show(viewer)
end

return ReportDetails
