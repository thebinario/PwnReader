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
