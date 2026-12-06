-- Builds an EPUB 2 container (single XHTML chapter) from a normalized report.
local Zip = require("pwnreader/core/zip")
local Html = require("pwnreader/exporters/html")
local Markdown = require("pwnreader/exporters/markdown")
local Report = require("pwnreader/domain/report")

local Epub = {}
local esc = Markdown.escape

local CSS = [[
body { font-family: serif; line-height: 1.35; margin: 0; }
h1 { font-size: 1.4em; } h2 { font-size: 1.2em; margin-top: 1.2em; }
h3, h4, h5, h6 { font-size: 1.05em; }
pre { font-family: monospace; font-size: 0.85em; white-space: pre-wrap; border: 1px solid #888; padding: 0.4em; }
code { font-family: monospace; font-size: 0.9em; }
p.codelabel { font-family: monospace; font-size: 0.7em; font-weight: bold; margin: 0.9em 0 0.1em 0; page-break-after: avoid; }
pre.code { border: 0; border-left: 3px solid #666; padding: 0.3em 0.5em; hyphens: none; text-align: left; }
pre.code code { hyphens: none; }
pre { hyphens: none; }
blockquote { margin: 0.5em 0 0.5em 1em; padding-left: 0.6em; border-left: 2px solid #888; }
table { border-collapse: collapse; } th, td { border: 1px solid #888; padding: 0.2em 0.4em; text-align: left; }
table.meta th { white-space: nowrap; }
]]

local function container()
    return [[<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>]]
end

local function uid(r) return "urn:pwnreader:" .. r.provider .. ":" .. r.id end

local function opf(r)
    local date = Report.shortDate(r.disclosed_at)
    return table.concat({
        '<?xml version="1.0" encoding="UTF-8"?>\n',
        '<package xmlns="http://www.idpf.org/2007/opf" unique-identifier="uid" version="2.0">\n',
        '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">\n',
        "<dc:title>", esc(r.title), "</dc:title>\n",
        "<dc:creator>", esc(r.author or r.program or "HackerOne"), "</dc:creator>\n",
        "<dc:publisher>HackerOne</dc:publisher>\n",
        "<dc:language>en</dc:language>\n",
        '<dc:identifier id="uid">', esc(uid(r)), "</dc:identifier>\n",
        date and ("<dc:date>" .. date .. "</dc:date>\n") or "",
        "</metadata>\n",
        '<manifest>\n',
        '<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>\n',
        '<item id="content" href="content.xhtml" media-type="application/xhtml+xml"/>\n',
        '<item id="css" href="style.css" media-type="text/css"/>\n',
        "</manifest>\n",
        '<spine toc="ncx"><itemref idref="content"/></spine>\n',
        "</package>",
    })
end

local function ncx(r)
    return table.concat({
        '<?xml version="1.0" encoding="UTF-8"?>\n',
        '<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">\n',
        '<head><meta name="dtb:uid" content="', esc(uid(r)), '"/></head>\n',
        "<docTitle><text>", esc(r.title), "</text></docTitle>\n",
        '<navMap><navPoint id="n1" playOrder="1"><navLabel><text>', esc(r.title),
        '</text></navLabel><content src="content.xhtml"/></navPoint></navMap>\n',
        "</ncx>",
    })
end

local function page(r, opts)
    return table.concat({
        '<?xml version="1.0" encoding="UTF-8"?>\n',
        '<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.1//EN" "http://www.w3.org/TR/xhtml11/DTD/xhtml11.dtd">\n',
        '<html xmlns="http://www.w3.org/1999/xhtml" xml:lang="en"><head>\n',
        "<title>", esc(r.title), "</title>\n",
        '<link rel="stylesheet" type="text/css" href="style.css"/>\n',
        "</head><body>\n", Html.renderBody(r, opts), "\n</body></html>",
    })
end

-- Returns the EPUB file contents as a string.
function Epub.build(r, opts)
    assert(type(r) == "table" and r.id and r.title, "report required")
    local zip = Zip.new(opts and opts.mtime)
    zip:add("mimetype", "application/epub+zip") -- must be first and uncompressed
    zip:add("META-INF/container.xml", container())
    zip:add("OEBPS/content.opf", opf(r))
    zip:add("OEBPS/toc.ncx", ncx(r))
    zip:add("OEBPS/content.xhtml", page(r, opts))
    zip:add("OEBPS/style.css", CSS)
    return zip:finish()
end

return Epub
