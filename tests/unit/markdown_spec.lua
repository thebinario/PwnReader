local Markdown = require("pwnreader/exporters/markdown")
local Html = require("pwnreader/exporters/html")

local function html(md) return Markdown.toHtml(md) end

-- Very small well-formedness check: tags balance and every '<' starts a known tag.
local VOID = { br = true, hr = true }
local function wellFormed(s)
    local stack = {}
    for closing, name, rest in s:gmatch("<(/?)([%w]+)([^>]*)>") do
        if closing == "/" then
            if stack[#stack] ~= name then return false, "mismatch at </" .. name .. "> (open: " .. tostring(stack[#stack]) .. ")" end
            stack[#stack] = nil
        elseif not (VOID[name] and rest:find("/$")) then
            stack[#stack + 1] = name
        end
    end
    if #stack > 0 then return false, "unclosed " .. stack[#stack] end
    local stripped = s:gsub("<[^>]*>", "")
    if stripped:find("<", 1, true) or stripped:find(">", 1, true) then return false, "raw angle bracket in text" end
    if stripped:find("&[^a-z#]") or stripped:find("&%w+[^;%w]") then return false, "bare ampersand" end
    return true
end

describe("Markdown blocks", function()
    it("renders headings shifted below the title level", function()
        eq(html("# A"), "<h2>A</h2>"); eq(html("###### F"), "<h6>F</h6>"); contains(html("#### D"), "<h5>")
    end)
    it("renders paragraphs with soft breaks", function()
        eq(html("a\nb\n\nc"), "<p>a<br/>b</p>\n<p>c</p>")
    end)
    it("renders fenced code verbatim and escaped", function()
        local out = html("```bash\ncurl -H 'X: <y>' && echo **no**\n```")
        eq(out, "<pre><code>curl -H 'X: &lt;y&gt;' &amp;&amp; echo **no**</code></pre>")
    end)
    it("does not close a fence early on a shorter marker, and survives EOF without closing", function()
        contains(html("```\nunterminated <b>"), "&lt;b&gt;")
    end)
    it("renders lists", function()
        eq(html("- a\n- b"), "<ul><li>a</li><li>b</li></ul>")
        eq(html("1. a\n2) b"), "<ol><li>a</li><li>b</li></ol>")
    end)
    it("renders blockquotes and rules", function()
        contains(html("> quoted"), "<blockquote><p>quoted</p></blockquote>")
        eq(html("---"), "<hr/>")
    end)
    it("renders tables", function()
        local out = html("| A | B |\n|---|---|\n| 1 | 2 |")
        contains(out, "<th>A</th><th>B</th>"); contains(out, "<td>1</td><td>2</td>")
    end)
end)

describe("Markdown inline", function()
    it("handles emphasis and code spans", function()
        eq(html("**b** *i* ~~s~~ `c`"), "<p><strong>b</strong> <em>i</em> <del>s</del> <code>c</code></p>")
    end)
    it("does not italicize snake_case identifiers", function()
        eq(html("use my_var_name here"), "<p>use my_var_name here</p>")
    end)
    it("keeps markup inside code spans literal", function()
        eq(html("`a*b*c`"), "<p><code>a*b*c</code></p>")
    end)
    it("renders http(s) links and autolinks", function()
        contains(html("[x](https://a.test/p?q=1&r=2)"), '<a href="https://a.test/p?q=1&amp;r=2">x</a>')
        contains(html("see https://a.test/x."), '<a href="https://a.test/x">https://a.test/x</a>.')
    end)
    it("turns images into links and never emits <img>", function()
        local out = html("![shot](https://a.test/i.png)")
        contains(out, '<a href="https://a.test/i.png">[image: shot]</a>'); lacks(out, "<img")
    end)
end)

describe("Markdown sanitization", function()
    it("escapes raw HTML, scripts and event handlers", function()
        local out = html('<script>alert(1)</script><img src=x onerror=alert(1)><iframe src="//e"></iframe>')
        lacks(out, "<script"); lacks(out, "<img"); lacks(out, "<iframe")
        contains(out, "&lt;script&gt;")
        truthy(wellFormed(out))
    end)
    it("drops dangerous URL schemes", function()
        for _, u in ipairs({ "javascript:alert(1)", "data:text/html;base64,AAAA", "file:///etc/passwd", "vbscript:x" }) do
            local out = html("[click](" .. u .. ")")
            lacks(out, "href="); lacks(out, "javascript:alert")
        end
        eq(Markdown.safeUrl("https://ok.test/a b"), nil)
    end)
    it("escapes quotes so attributes cannot be broken out of", function()
        local out = html('[x](https://a.test/"onmouseover="alert(1))')
        lacks(out, 'onmouseover="')
    end)
    it("ignores placeholder control characters in the input", function()
        eq(html("a\1" .. "1\2b"), "<p>a1b</p>")
    end)
    it("always produces well-formed XHTML for hostile input", function()
        local nasty = {
            "<<<>>>&&& ** __ ~~ `` ` [ ]( ) ![]() |||", "| a |\n|---|\n", "> > > <b>", "- <u>x\n  - y\n    - z",
            "```\n```\n```", "[a](b)[c](d)**[e](f)**", "*a **b* c**", string.rep("*", 50),
        }
        for _, md in ipairs(nasty) do
            local ok, why = wellFormed(html(md))
            truthy(ok, tostring(why) .. " for input: " .. md)
        end
    end)
end)

describe("Html.renderBody", function()
    it("renders metadata, summary, content and attachment names only", function()
        local out = Html.renderBody({
            id = "1", provider = "hackerone", title = "T & <x>", url = "https://hackerone.com/reports/1",
            program = "Prog", severity = "high", bounty = 500, currency = "USD", author = "al",
            disclosed_at = "2026-01-02T00:00:00Z", content = "# Steps\nrun it", summary = "short",
            attachments = { { name = "poc<1>.sh", size = 2048 } },
        })
        contains(out, "<h1>T &amp; &lt;x&gt;</h1>"); contains(out, "<th>Severity</th><td>HIGH</td>")
        contains(out, "$500"); contains(out, "2026-01-02"); contains(out, "<h2>Steps</h2>")
        contains(out, "poc&lt;1&gt;.sh (2 KB)"); truthy(wellFormed(out))
    end)
    it("says so when no body is available", function()
        contains(Html.renderBody({ id = "1", provider = "h", title = "t" }), "No public report body")
    end)
end)
