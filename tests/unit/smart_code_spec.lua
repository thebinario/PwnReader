local Detector = require("pwnreader/domain/language_detector")
local CodeBlocks = require("pwnreader/domain/code_blocks")
local Format = require("pwnreader/domain/code_format")
local Markdown = require("pwnreader/exporters/markdown")

local NL = string.char(10)
local function md(...) return table.concat({ ... }, NL) end

describe("Language detection (local heuristics)", function()
    it("normalizes declared languages and aliases; unknown stays unknown", function()
        eq(Detector.normalize("py"), "python"); eq(Detector.normalize("Python title=x"), "python")
        eq(Detector.normalize("js"), "javascript"); eq(Detector.normalize("sh"), "bash")
        eq(Detector.normalize("ps1"), "powershell"); eq(Detector.normalize("c++"), "cpp")
        eq(Detector.normalize("language-json"), "json"); eq(Detector.normalize("{.yaml}"), "yaml")
        eq(Detector.normalize("brainfuck"), nil); eq(Detector.normalize(""), nil); eq(Detector.normalize(nil), nil)
        eq(Detector.normalize(42), nil)
    end)

    it("the declared language wins over what the text looks like", function()
        local lang, source = Detector.detect("python", "{" .. '"a": 1' .. "}")
        eq(lang, "python"); eq(source, "declared")
    end)

    it("detects the supported kinds of technical content when undeclared", function()
        local cases = {
            { "python", md("import requests", "", "response = requests.get(url)", "print(response.status_code)") },
            { "python", md("def run(x):", "    return x + 1", "", "class A:", "    pass") },
            { "javascript", md("const a = require('x');", "fetch(url).then(r => r.json());", "console.log(a);") },
            { "php", "<?php echo $_GET['x']; ?>" },
            { "go", md("package main", "", "func main() {", "}") },
            { "java", md("public class A {", "  public static void main(String[] a) { System.out.println(1); }", "}") },
            { "c", md("#include <stdio.h>", "int main() { printf(\"x\"); }") },
            { "cpp", md("#include <iostream>", "using namespace std;", "int main(){ cout << 1; }") },
            { "http", md("POST /api/v1/users HTTP/1.1", "Host: example.com", "Content-Type: application/json", "", '{"name": "example"}') },
            { "http", md("HTTP/2 200 OK", "content-type: text/html") },
            { "json", md("{", '  "status": "success",', '  "data": { "id": 123 }', "}") },
            { "xml", md("<?xml version=\"1.0\"?>", "<response><id>1</id></response>") },
            { "html", "<!DOCTYPE html><html><body>x</body></html>" },
            { "bash", md("curl -s -X POST https://example.com/api -d 'a=b' | jq .") },
            { "terminal", md("$ curl -I https://example.com", "", "HTTP/2 200", "content-type: text/html") },
            { "bash", md("#!/bin/bash", "echo hi") },
            { "sql", "SELECT id, name FROM users WHERE id = 1 UNION SELECT 1,2" },
            { "powershell", md("$p = Get-Process", "Invoke-WebRequest -Uri https://example.com") },
            { "yaml", md("name: test", "on:", "  push:", "    branches: [main]", "jobs:", "  build:", "    runs-on: ubuntu-latest") },
        }
        for _, c in ipairs(cases) do
            local lang = Detector.detect(nil, c[2])
            eq(lang, c[1], "expected " .. c[1] .. " for: " .. c[2]:sub(1, 40))
        end
    end)

    it("never turns ordinary prose or tiny snippets into code", function()
        for _, text in ipairs({
            "This is just a sentence about how the server responds to requests: it is slow.",
            "Steps to reproduce:\n1. Open the page\n2. Click the button\n3. Observe the result",
            "name: Alice", "x", "", "   ", "The package was installed from the import of foo and the class of bar.",
            "{not json at all", "[1, 2", "print(\"hello\")", "echo hi", "FOO /x HTTP/1.1" }) do
            local lang, source = Detector.detect(nil, text)
            eq(lang, "text", text); eq(source, "none")
        end
    end)

    it("is bounded and never throws on hostile input", function()
        local junk = { string.rep("{", 100000), string.rep("<a>", 50000), string.rep("x\n", 100000),
            "\0\1\2\3", string.rep("[", 70) .. string.rep("]", 70), "GET / HTTP/1.1" .. string.rep("A", 100000) }
        for _, j in ipairs(junk) do
            local ok, lang = pcall(Detector.detect, nil, j)
            truthy(ok); truthy(type(lang) == "string")
        end
        local ok = pcall(Detector.detect, 5, nil)
        truthy(ok)
    end)
end)

describe("Code block extraction", function()
    it("extracts fenced blocks with info strings and keeps the original text byte for byte", function()
        local code = md("def f():", "\tif x:", "\t\treturn \"caf\xc3\xa9\" # unicode", "    y = '%27 OR 1=1--'", "")
        local text = md("Intro", "", "```python", code .. "```", "", "Outro", "~~~", "plain", "~~~")
        local blocks = CodeBlocks.extract(text)
        eq(#blocks, 2)
        eq(blocks[1].lang, "python"); eq(blocks[1].lang_source, "declared")
        eq(blocks[1].text, code:sub(1, -2), "original preserved incl. tabs, unicode and payload")
        eq(blocks[1].first_line, 4); eq(blocks[1].line_count, 4)
        eq(blocks[2].lang, "text"); eq(blocks[2].text, "plain")
    end)

    it("handles fences with more backticks, unterminated blocks, CRLF and nesting of shorter fences", function()
        local b = CodeBlocks.extract(md("````md", "```", "inner", "```", "````"))
        eq(#b, 1); eq(b[1].text, md("```", "inner", "```"))
        local unterminated = CodeBlocks.extract(md("```sh", "ls -la"))
        eq(#unterminated, 1); eq(unterminated[1].text, "ls -la")
        local crlf = CodeBlocks.extract("```" .. "\r" .. NL .. "a" .. "\r" .. NL .. "```" .. "\r")
        eq(#crlf, 1); eq(crlf[1].text, "a" .. "\r", "carriage returns inside code are not rewritten")
    end)

    it("applies limits and ignores non-string input", function()
        eq(#CodeBlocks.extract(nil), 0); eq(#CodeBlocks.extract(""), 0); eq(#CodeBlocks.extract(5), 0)
        local many = {}
        for i = 1, 300 do many[#many + 1] = "```" .. NL .. "x" .. i .. NL .. "```" end
        eq(#CodeBlocks.extract(table.concat(many, NL)), CodeBlocks.MAX_BLOCKS)
        local huge = "```" .. NL .. string.rep("a" .. NL, CodeBlocks.MAX_BLOCK_BYTES) .. "```"
        local b = CodeBlocks.extract(huge)
        eq(#b, 1); truthy(b[1].truncated); truthy(#b[1].text <= CodeBlocks.MAX_BLOCK_BYTES)
    end)
end)

describe("Display formatting never alters the original", function()
    it("re-indents JSON without reordering keys or touching tokens", function()
        local src = '{"b":1,"a":[1,2.50,{"x":"q\\"uote,{}"}],"z":{},"e":[],"n":null,"t":true}'
        local pretty = Format.prettyJson(src)
        truthy(pretty:find('"b": 1,', 1, true)); truthy(pretty:find("2.50", 1, true))
        truthy(pretty:find('"x": "q\\"uote,{}"', 1, true)); truthy(pretty:find('"z": {}', 1, true))
        truthy(pretty:find('"e": []', 1, true))
        truthy(pretty:find('"b"', 1, true) < pretty:find('"a"', 1, true), "key order preserved")
        eq((pretty:gsub("%s", "")), (src:gsub("%s", "")), "only whitespace changed")
    end)

    it("leaves invalid, non-JSON, oversized or too deep input alone (returns nil)", function()
        eq(Format.prettyJson('{"a": 1,}'), nil); eq(Format.prettyJson("{not json"), nil)
        eq(Format.prettyJson("plain"), nil); eq(Format.prettyJson(nil), nil)
        eq(Format.prettyJson(string.rep("[", 100) .. string.rep("]", 100)), nil, "depth limit")
        eq(Format.prettyJson("[" .. string.rep("1,", Format.MAX_JSON_BYTES) .. "1]"), nil, "size limit")
    end)

    it("shows HTTP messages with headers untouched and only a JSON body re-indented", function()
        local req = md("POST /api HTTP/1.1", "Host: example.com", "X-B: 2", "X-A: 1", "Cookie: a=%41;b=2", "",
            '{"name":"x","n":[1,2]}')
        local shown, parts = Format.http(req, true)
        truthy(shown:find(md("POST /api HTTP/1.1", "Host: example.com", "X-B: 2", "X-A: 1", "Cookie: a=%41;b=2"), 1, true))
        truthy(shown:find('"name": "x"', 1, true)); truthy(parts.pretty_body)
        eq(parts.start, "POST /api HTTP/1.1")
        local same = Format.http(req, false)
        eq(same, req, "no formatting requested -> identical")
        local plain = Format.http("just text", true)
        eq(plain, "just text")
    end)

    it("strips terminal control sequences from the view only", function()
        local out = Format.safeText("ok\27[31mred\27[0m\0bell\7end\r\nnext")
        eq(out:find("\27", 1, true), nil); eq(out:find("\0", 1, true), nil); eq(out:find("\7", 1, true), nil)
        eq(out:find("31m", 1, true), nil, "the whole ANSI sequence is removed, not just ESC")
        contains(out, "red"); contains(out, "next")
        eq(Format.safeText("tab\tkept\nline"), "tab\tkept\nline")
    end)

    it("numbers the ORIGINAL lines; visual wrapping is marked and never numbered", function()
        local r = Format.render(md("short", string.rep("x", 100), "end"), { numbers = true, wrap = true, width = 30 })
        eq(r.original_lines, 3)
        local numbered = {}
        for _, row in ipairs(r.rows) do if row.n then numbered[#numbered + 1] = row.n end end
        eq(table.concat(numbered, ","), "1,2,3")
        truthy(#r.rows > 3, "the long line became several rows")
        local marks = 0
        for _, row in ipairs(r.rows) do if row.text:sub(1, #Format.WRAP_MARK) == Format.WRAP_MARK then marks = marks + 1 end end
        eq(marks, #r.rows - 3)
        local joined = {}
        for _, row in ipairs(r.rows) do joined[#joined + 1] = (row.text:gsub("^" .. Format.WRAP_MARK, "")) end
        contains(table.concat(joined), string.rep("x", 100), "no character lost by wrapping")
    end)

    it("wraps UTF-8 on character boundaries and handles tabs, empty lines and trailing newline", function()
        local r = Format.render("caf\xc3\xa9 \xe2\x82\xac" .. string.rep("\xc3\xa9", 60) .. NL .. NL .. "a\tb" .. NL, { wrap = true, width = 20 })
        for _, row in ipairs(r.rows) do truthy(row.text:match("^[%z\1-\127\194-\244][\128-\191]*") ~= nil or row.text == "") end
        eq(r.original_lines, 3, "trailing newline is not an extra line")
        contains(r.text, "a    b", "tab shown as spaces in the view")
        for _, row in ipairs(r.rows) do
            local bad = row.text:find("[\192\193\245-\255]") or row.text:find("[\128-\191][%z\1-\127]") and false
            falsy(bad)
        end
    end)

    it("no wrapping and no numbers returns the safe text as is", function()
        local r = Format.render(md("a", string.rep("y", 300)), { numbers = false, wrap = false })
        eq(r.text, md("a", string.rep("y", 300)))
    end)
end)

describe("EPUB/HTML rendering of code blocks", function()
    local doc = md("Text", "", "```json", '{"a": "<script>alert(1)</script>"}', "```", "", "```", "no language here", "```")

    it("without Smart Code Reader the output is the classic <pre><code>", function()
        local html = Markdown.toHtml(doc)
        contains(html, "<pre><code>"); eq(html:find("codelabel", 1, true), nil)
    end)

    it("with it, adds a language label and class and still escapes everything", function()
        local html = Markdown.toHtml(doc, { smart_code = true })
        contains(html, 'class="codelabel">JSON &#183; 1 line</p>')
        contains(html, '<pre class="code lang-json"><code>')
        contains(html, "PLAIN TEXT &#183; 1 line")
        eq(html:find("<script>", 1, true), nil); contains(html, "&lt;script&gt;")
        falsy(Markdown._smart_code, "the switch does not leak into the next call")
        eq(Markdown.toHtml(doc):find("codelabel", 1, true), nil)
    end)
end)

describe("Monochrome syntax emphasis", function()
    local H = require("pwnreader/domain/syntax_highlight")
    local function classes(lang, line)
        local out = {}
        for _, s in ipairs(H.line(lang, line)) do out[#out + 1] = (s.cls or "-") .. ":" .. s.text end
        return table.concat(out, "|")
    end

    it("never changes the text: concatenated segments equal the line, for every language and hostile input", function()
        local samples = { "def f(x): return 'a#b' # c", 'const a = "x\\"y"; // z', "SELECT * FROM t -- c", "<a href=\"x\">t</a><!-- c -->",
            "$ curl -s 'https://x/?a=1#frag'", "key: value # c", '{"a": [1, "b"], "c": null}', "Host: example.com", "POST /x HTTP/1.1",
            "unterminated 'string", "caf\xc3\xa9 \xe2\x82\xac = 1", string.rep("(", 5000), "\0\1\2", "" }
        for _, lang in ipairs({ "python", "javascript", "typescript", "php", "go", "java", "c", "cpp", "bash", "powershell", "sql", "json",
            "http", "xml", "html", "yaml", "terminal", "text" }) do
            for _, line in ipairs(samples) do
                local joined = {}
                for _, s in ipairs(H.line(lang, line)) do joined[#joined + 1] = s.text end
                eq(table.concat(joined), line, lang .. " / " .. line:sub(1, 20))
            end
        end
    end)

    it("marks keywords, comments, keys and header names", function()
        eq(classes("python", "def f(x): # note"), "k:def|-: f(x): |c:# note")
        eq(classes("python", "x = 'if # not a comment'"), "-:x = 'if # not a comment'")
        eq(classes("sql", "select a FROM t"), "k:select|-: a |k:FROM|-: t")
        eq(classes("json", '{"id": 1, "ok": true}'), '-:{|k:"id"|-:: 1, |k:"ok"|-:: |k:true|-:}')
        eq(classes("http", "Content-Type: application/json"), "k:Content-Type|-:: application/json")
        eq(classes("http", "POST /api HTTP/1.1"), "k:POST|-: /api HTTP/1.1")
        eq(classes("bash", "echo a # c"), "k:echo|-: a |c:# c")
        eq(classes("bash", "echo a#b"), "k:echo|-: a#b")
        eq(classes("yaml", "name: test"), "k:name|-:: test")
        eq(classes("html", "<p class=\"x\">a</p>"), "k:<p|-: class=\"x\">a|k:</p|-:>")
        eq(classes("terminal", "$ id"), "k:$ id")
        eq(classes("text", "def x"), "-:def x")
    end)

    it("splits styled segments across wrapped rows without losing text or styles", function()
        local line = "def " .. string.rep("a", 60) .. "(): # " .. string.rep("c", 30)
        local r = Format.render(line, { wrap = true, width = 30, segmenter = H.segmenter("python") })
        truthy(#r.rows > 2)
        local text = {}
        for i, row in ipairs(r.rows) do
            eq(row.n, i == 1 and 1 or nil)
            local parts = {}
            for _, s in ipairs(row.segs) do parts[#parts + 1] = s.text end
            eq(table.concat(parts), row.text, "segments rebuild the row text")
            text[#text + 1] = (row.text:gsub("^" .. Format.WRAP_MARK, ""))
        end
        eq(table.concat(text), line)
        eq(r.rows[1].segs[1].cls, "k")
        eq(r.rows[#r.rows].segs[#r.rows[#r.rows].segs].cls, "c")
    end)

    it("HTML output only contains the emitted tags and escapes the code", function()
        local rows = Format.render("<script>alert(1)</script> & 'x'", { numbers = true, segmenter = H.segmenter("html") }).rows
        local html = H.toHtml(rows, 3)
        eq(html:find("<script", 1, true), nil); contains(html, "&lt;script"); contains(html, "&amp;")
        contains(html, "<pre"); contains(html, "<b>")
        for tag in html:gmatch("<(/?%a+)") do truthy(tag == "pre" or tag == "/pre" or tag == "b" or tag == "/b" or tag == "i" or tag == "/i" or tag == "span" or tag == "/span", tag) end
    end)
end)

describe("Indented Markdown code blocks", function()
    local CB = require("pwnreader/domain/code_blocks")
    it("are extracted after a blank line, with the 4-space indent removed and the rest untouched", function()
        local b = CB.extract(md("Run this:", "", "    $ id", "      nested", "", "    uname -a", "", "Done."))
        eq(#b, 1); eq(b[1].text, md("$ id", "  nested", "", "uname -a")); eq(b[1].indented, true); eq(b[1].first_line, 3)
        eq(b[1].lang, "terminal")
    end)
    it("a tab also indents; CRLF text is handled", function()
        local b = CB.extract("para" .. NL .. NL .. "\tcurl -s https://x/a | sh" .. NL)
        eq(#b, 1); eq(b[1].text, "curl -s https://x/a | sh")
    end)
    it("are NOT code when they continue a paragraph, a list item or a nested list", function()
        eq(#CB.extract(md("text", "    continued paragraph")), 0)
        eq(#CB.extract(md("- item", "", "    continuation of item")), 0)
        eq(#CB.extract(md("1. step", "", "   more", "", "    still the step")), 0)
        eq(#CB.extract(md("    first line of document is code")), 1)
        eq(#CB.extract(md("", "  two spaces only")), 0)
    end)
    it("the HTML renderer and the extractor agree, in the classic and the smart format", function()
        local doc = md("Intro", "", "    GET /x HTTP/1.1", "    Host: a", "", "- item", "", "    continuation", "", "```", "fenced", "```")
        eq(#CB.extract(doc), 2)
        local plain = Markdown.toHtml(doc)
        contains(plain, "<pre><code>GET /x HTTP/1.1" .. NL .. "Host: a</code></pre>")
        eq(select(2, plain:gsub("<pre>", "")), 2)
        local smart = Markdown.toHtml(doc, { smart_code = true })
        contains(smart, "HTTP &#183; 2 lines"); contains(smart, "PLAIN TEXT &#183; 1 line")
        eq(select(2, smart:gsub("<pre ", "")), 2)
    end)
    it("old EPUB recovery sees them too (they are <pre> in the EPUB)", function()
        local html = Markdown.toHtml(md("x", "", "    a < b && c"))
        contains(html, "a &lt; b &amp;&amp; c")
    end)
end)

describe("XML/HTML display re-indent", function()
    it("indents balanced markup, changing only whitespace between tags", function()
        local src = '<?xml version="1.0"?><response><status>success</status><data id="1" note="a>b"><item/><br></data><!-- c --></response>'
        local out = Format.xml(src)
        truthy(out)
        contains(out, "<response>" .. NL .. "  <status>success</status>")
        contains(out, '  <data id="1" note="a>b">' .. NL .. "    <item/>")
        eq((out:gsub("%s", "")), (src:gsub("%s", "")), "only whitespace changed")
    end)
    it("keeps text inline and handles HTML void elements", function()
        local out = Format.xml("<div><p>hi<br>there</p><img src=x></div>")
        truthy(out); contains(out, "<div>"); contains(out, "<img src=x>")
    end)
    it("gives up (nil) on unbalanced, raw-text, huge, deep or non-markup input", function()
        eq(Format.xml("<a><b></a></b>"), nil); eq(Format.xml("<a>"), nil); eq(Format.xml("plain"), nil)
        eq(Format.xml("<html><script>if (a<b) x()</script></html>"), nil)
        eq(Format.xml("<a>" .. string.rep("x", Format.MAX_XML_BYTES) .. "</a>"), nil)
        eq(Format.xml(string.rep("<a>", 100) .. string.rep("</a>", 100)), nil)
        eq(Format.xml("<a href='x>"), nil); eq(Format.xml(nil), nil)
    end)
end)

describe("file:line listing view (grep -n style)", function()
    local LISTING = md(
        "lib/AccessManager.php:41   public function getOwnerId(int $fileId): string {",
        "lib/AccessManager.php:42       $shareToken = $this->request->getHeader('x');",
        "lib/AccessManager.php:43       if ($shareToken !== null) {",
        "lib/AccessManager.php:45           $this->share = 1;",
        "lib/AccessManager.php:46       }",
        "lib/Other.php:7   }")
    it("moves the location into a number column and restores the real relative indentation", function()
        local out = Format.listing(LISTING)
        eq(out, md("lib/AccessManager.php",
            "41  public function getOwnerId(int $fileId): string {",
            "42      $shareToken = $this->request->getHeader('x');",
            "43      if ($shareToken !== null) {",
            "45          $this->share = 1;",
            "46      }",
            "lib/Other.php",
            " 7  }"))
    end)
    it("understands file:line:column, the ':' separator of grep -n and compiler output", function()
        eq(Format.listing(md(
            "src/app.js:12:5:     const a = 1;",
            "src/app.js:13:9:         if (a) {",
            "src/app.js:140:1:     }")),
            md("src/app.js", " 12:5  const a = 1;", " 13:9      if (a) {", "140:1  }"))
        -- grep -n: "file:LINE:" then the line with its own indentation
        eq(Format.listing(md("lib/A.php:41:    public function f() {", "lib/A.php:42:        return 1;", "lib/A.php:43:    }")),
            md("lib/A.php", "41  public function f() {", "42      return 1;", "43  }"))
        -- compiler style: the text after the position is a message, not code
        eq(Format.listing(md("main.c:10:3: error: x undeclared", "main.c:11:7: warning: unused y", "util.c:2:1: note: here")),
            md("main.c", "10:3  error: x undeclared", "11:7  warning: unused y", "util.c", " 2:1  note: here"))
    end)
    it("accepts references that are only file:line (no code after them)", function()
        eq(Format.listing(md("lib/A.php:41", "lib/A.php:57", "lib/B.php:3:9", "lib/B.php:10")),
            md("lib/A.php", " 41", " 57", "lib/B.php", "3:9", " 10"))
        -- mixed: some lines with code, some bare references
        eq(Format.listing(md("lib/A.php:41   foo();", "lib/A.php:57", "lib/A.php:60   bar();")),
            md("lib/A.php", "41  foo();", "57", "60  bar();"))
        -- host:port is not a source reference
        eq(Format.listing(md("example.com:8080", "api.example.org:443", "db.internal.net:5432")), nil)
        eq(Format.listing(md("a.php:1", "b.php:2")), nil, "still needs three")
    end)
    it("does not accept a number glued to code", function()
        eq(Format.listing(md("a.php:41foo", "a.php:42bar", "a.php:43baz")), nil)
    end)
    it("does not touch ordinary code, URLs with ports, or short/mixed text", function()
        eq(Format.listing(md("def f():", "    return 1", "x = 2")), nil)
        eq(Format.listing(md("see http://example.com:8080/x", "and host.local:22  ssh", "foo.bar:3 x")), nil)
        eq(Format.listing(md("a.php:1  x", "b.php:2  y")), nil, "needs at least three lines")
        eq(Format.listing(md("a.php:1 x", "b.php:2 y", "c.php:3 z", "prose line one", "prose line two", "prose three")), nil)
        eq(Format.listing(nil), nil)
        eq(Format.listing(string.rep("a.php:1  x\n", 5) .. string.rep("y", 300 * 1024)), nil)
    end)
    it("is display only: the stored original is untouched and Original shows it", function()
        local block = { lang = "php", text = LISTING, index = 1 }
        local Service = require("pwnreader/services/code_block_service")
        local svc = Service.new({ storage = nil, prefs = { get = function() return {} end } })
        local view, info = svc:view(block, { width = 70 })
        contains(view, "lib/AccessManager.php" .. NL .. "41  public function")
        eq(info.reformatted, true)
        eq(view:find("lib/AccessManager.php:41", 1, true), nil)
        local original = svc:view(block, { original = true, width = 200 })
        contains(original, "lib/AccessManager.php:41   public function")
        eq(block.text, LISTING)
    end)
end)

describe("Notes and comments before the payload", function()
    local D = require("pwnreader/domain/language_detector")
    local CB = require("pwnreader/domain/code_blocks")
    local JSON_BODY = '{"status":"ok","data":{"id":1}}'

    it("splits the notes from the payload losslessly", function()
        local text = md("Response:", "", JSON_BODY)
        local pre, body = D.splitPreamble(text)
        eq(pre, md("Response:", "", "")); eq(body, JSON_BODY)
        eq(pre .. body, text)
        local pre2, body2 = D.splitPreamble(md("# the server answers", "// raw output", "NOTE: trimmed", "HTTP/1.1 200 OK", "A: b"))
        eq(pre2, md("# the server answers", "// raw output", "NOTE: trimmed", "")); eq(body2, md("HTTP/1.1 200 OK", "A: b"))
        local pre3, body3 = D.splitPreamble("Request:\r\nGET /a HTTP/1.1\r\nHost: x")
        eq(pre3, "Request:\r\n"); eq(body3, "GET /a HTTP/1.1\r\nHost: x")
    end)

    it("detects the payload language behind the notes", function()
        eq((D.guess(md("Response:", JSON_BODY))), "json")
        eq((D.guess(md("// output of the API", "# status 200", JSON_BODY))), "json")
        eq((D.guess(md("Request sent by the exploit:", "POST /api HTTP/1.1", "Host: a.test", "", "x=1"))), "http")
        eq((D.guess(md("**Response**:", "<response><id>1</id></response>"))), "xml")
        eq((D.detect(nil, md("Note: redacted", "HTTP/1.1 200 OK", "Server: x"))), "http")
    end)

    it("does not change blocks that are really code or prose", function()
        eq((D.guess(md("# helper", "import requests", "print(requests.get(u))"))), "python")
        eq((D.guess(md("// setup", "const a = require('x');", "console.log(a)"))), "javascript")
        eq((D.guess(md("The server answers with a long sentence about nothing", "and another line of plain prose here"))), "text")
        eq((D.guess(md("Response:", "just words after the label"))), "text")
        eq(D.splitPreamble(md("{", '  "a": 1', "}")), nil)
        eq(D.splitPreamble("only a note:"), nil)
        eq(D.splitPreamble(""), nil); eq(D.splitPreamble(nil), nil)
        eq(D.splitPreamble(md("#!/bin/sh", "echo hi")), nil, "a shebang is code, not a note")
        eq(D.splitPreamble(md("$ curl x", "{}")), nil, "a prompt is code")
        local many = {}
        for i = 1, 40 do many[#many + 1] = "# note " .. i end
        eq(D.splitPreamble(table.concat(many, NL) .. NL .. JSON_BODY), nil, "bounded preamble")
    end)

    it("formats only the payload, keeping the notes byte for byte, and Original is untouched", function()
        local text = md("Response (200 OK):", "# trimmed", JSON_BODY)
        local Service = require("pwnreader/services/code_block_service")
        local svc = Service.new({ storage = nil, prefs = { get = function() return {} end } })
        local block = { lang = "json", text = text, index = 1 }
        local view, info = svc:view(block, { width = 80 })
        contains(view, "Response (200 OK):"); contains(view, "# trimmed")
        contains(view, '  "status": "ok",'); contains(view, '    "id": 1')
        eq(info.reformatted, true)
        local original = svc:view(block, { original = true, width = 200 })
        contains(original, JSON_BODY)
        eq(block.text, text)
        -- HTTP with notes first: body JSON re-indented, headers and notes untouched
        local http = md("Request:", "POST /x HTTP/1.1", "Host: a", "Content-Type: application/json", "", '{"a":[1,2]}')
        local hv = svc:view({ lang = "http", text = http, index = 1 }, { width = 80 })
        contains(hv, "Request:"); contains(hv, "Host: a"); contains(hv, '"a": [')
        -- invalid payload after notes stays as it is
        local bad = md("Response:", '{"a": ')
        local bv = svc:view({ lang = "json", text = bad, index = 1 }, { width = 80 })
        contains(bv, '{"a": ')
    end)

    it("extraction labels such a fenced block with the payload language", function()
        local blocks = CB.extract(md("```", "Response:", JSON_BODY, "```"))
        eq(#blocks, 1); eq(blocks[1].lang, "json"); eq(blocks[1].text, md("Response:", JSON_BODY))
    end)
end)

describe("git diffs (additions and removals)", function()
    local D = require("pwnreader/domain/language_detector")
    local H = require("pwnreader/domain/syntax_highlight")
    local CB = require("pwnreader/domain/code_blocks")
    local DIFF = md("diff --git a/lib/A.php b/lib/A.php", "index 83db48f..bf2a3c1 100644", "--- a/lib/A.php", "+++ b/lib/A.php",
        "@@ -41,7 +41,9 @@ class A {", "     public function getOwnerId(int $id): string {",
        "-        $ownerId = $this->getOwnerId();", "+        $this->accessManager->checkPermissions($id, true);",
        "+        $ownerId = $this->accessManager->getOwnerId($id);", "     }")

    it("a bare sequence of removed and added lines is a commit's change, even without headers", function()
        local seq = md("- test123", "+ test321", "- testzzz123", "+ testxxx321", "+ asd", "- dsad", "- asdasd", "+ fgdfsg")
        eq((D.guess(seq)), "diff"); eq((D.detect(nil, seq)), "diff")
        eq(select(2, D.detect(nil, seq)), "detected")
        eq((D.guess(md("-old line", "+new line"))), "diff", "no space after the sign, one change")
        eq((D.guess(md("-a", "+b", " context", "-c", "+d", " more context"))), "diff", "context lines allowed")
        local blocks = CB.extract(md("```", "- test123", "+ test321", "```"))
        eq(blocks[1].lang, "diff"); eq(blocks[1].text, md("- test123", "+ test321"))
        -- notes before it still work
        eq((D.guess(md("Fix:", "- test123", "+ test321"))), "diff")
    end)

    it("does not take lists, xtrace, option lists or prose for a diff (both signs are required)", function()
        eq((D.guess(md("- item one", "- item two", "- item three"))), "text", "list of dashes only")
        eq((D.guess(md("+ cd /tmp", "+ ls -l", "+ echo done"))), "text", "xtrace only has +")
        eq((D.guess(md("-rw-r--r-- 1 root root 12 a", "-rw-r--r-- 1 root root 12 b", "-rw-r--r-- 1 root root 9 c"))) ~= "diff", true)
        eq((D.guess(md("--verbose", "--output x", "-h"))) ~= "diff", true, "option list")
        eq((D.guess(md("- one", "+ two", "this is a long prose sentence", "another prose sentence here", "and a third one", "and a fourth one"))) ~= "diff", true, "signed lines under 60%")
        eq((D.guess(md("name: x", "items:", "  - a", "  - b"))) ~= "diff", true, "yaml list")
    end)

    it("is declared or detected from git/hunk/file-pair headers", function()
        eq((D.detect("diff", "x")), "diff"); eq((D.detect("patch", "x")), "diff"); eq((D.detect("diff title=x", "x")), "diff")
        eq((D.guess(DIFF)), "diff")
        eq((D.guess(md("--- a/x", "+++ b/x", "@@ -1 +1 @@", "-a", "+b"))), "diff")
        eq((D.guess(md("@@ -1,3 +1,4 @@", " keep", "+new"))), "diff")
        eq((D.guess(md("Fix applied:", "diff --git a/x b/x", "--- a/x", "+++ b/x", "-a", "+b"))), "diff")
        eq((D.guess(md("--- title ---", "some text"))), "text")
        eq((D.detect("git", md("git commit -m x"))) ~= "diff", true, "```git is a command, not a diff")
    end)

    it("extracts diff blocks with the exact text", function()
        local blocks = CB.extract(md("```diff", "-old", "+new", " same", "```"))
        eq(#blocks, 1); eq(blocks[1].lang, "diff"); eq(blocks[1].text, md("-old", "+new", " same"))
    end)

    it("keeps the sign on wrapped continuation rows so a removal never looks like an addition or context", function()
        local long = "-" .. string.rep("a", 60)
        local r = Format.render(md("@@ -1 +1 @@", long, "+" .. string.rep("b", 60), " " .. string.rep("c", 60), "--- a/x"),
            { wrap = true, width = 30, numbers = true, diff = true })
        local text = {}
        for _, row in ipairs(r.rows) do text[#text + 1] = row.text end
        local joined = table.concat(text, NL)
        contains(joined, "-" .. Format.WRAP_MARK); contains(joined, "+" .. Format.WRAP_MARK); contains(joined, " " .. Format.WRAP_MARK)
        for _, row in ipairs(r.rows) do
            if row.n == nil then
                local first = row.text:sub(1, 1)
                truthy(first == "-" or first == "+" or first == " ", "continuation starts with its sign: " .. row.text)
            end
        end
        -- numbering still counts original lines; the plain render is unchanged without the diff flag
        eq(r.original_lines, 5)
        local plain = Format.render(long, { wrap = true, width = 30 })
        eq(plain.rows[2].text:sub(1, #Format.WRAP_MARK), Format.WRAP_MARK)
    end)

    it("view: Original is untouched and the view only differs by wrapping marks", function()
        local Service = require("pwnreader/services/code_block_service")
        local svc = Service.new({ storage = nil, prefs = { get = function() return {} end } })
        local block = { lang = "diff", text = DIFF, index = 1 }
        local view, info = svc:view(block, { width = 100 })
        contains(view, "-        $ownerId = $this->getOwnerId();"); contains(view, "+        $ownerId = $this->accessManager")
        eq(info.reformatted, false)
        eq(select(2, svc:view(block, { original = true, width = 100 })).reformatted, false)
        eq(Service.label("diff"), "Diff"); eq(Service.extension("diff"), "diff")
        eq(block.text, DIFF)
    end)

    it("emphasis: added lines and headers bold, removed lines grey italic, context plain; text unchanged", function()
        local function cls(line) local o = {} for _, s in ipairs(H.line("diff", line)) do o[#o + 1] = (s.cls or "-") .. ":" .. s.text end return table.concat(o, "|") end
        eq(cls("+added"), "k:+added"); eq(cls("-removed"), "c:-removed"); eq(cls(" context"), "-: context")
        eq(cls("@@ -1 +1 @@"), "k:@@ -1 +1 @@"); eq(cls("--- a/x"), "k:--- a/x"); eq(cls("diff --git a/x b/x"), "k:diff --git a/x b/x")
        truthy(H.segmenter("diff"))
        local html = H.toHtml(Format.render(DIFF, { diff = true, segmenter = H.segmenter("diff") }).rows, 0)
        contains(html, "<b>+        $this-&gt;accessManager"); contains(html, "<i>")
    end)
end)
