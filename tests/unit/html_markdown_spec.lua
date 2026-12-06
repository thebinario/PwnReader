local H = require("pwnreader/domain/html_markdown")

describe("HTML -> Markdown (untrusted input)", function()
    it("converts the common structure", function()
        local md = H.convert([[<h2>Title</h2><p>Hello <strong>bold</strong> and <em>it</em> with <code>x &lt; y</code>.</p>
            <ul><li>one</li><li>two</li></ul><ol><li>a</li><li>b</li></ol><blockquote>quoted</blockquote>
            <pre><code>line1
  line2 &amp; more</code></pre><p>See <a href="https://example.com/a?b=1">the link</a>.</p>]])
        contains(md, "## Title"); contains(md, "**bold**"); contains(md, "*it*"); contains(md, "`x < y`")
        contains(md, "- one"); contains(md, "- two"); contains(md, "1. a"); contains(md, "2. b")
        contains(md, "> quoted"); contains(md, "```\nline1\n  line2 & more\n```")
        contains(md, "[the link](https://example.com/a?b=1)")
    end)

    it("drops scripts, styles, frames and forms together with their content", function()
        local md = H.convert([[<p>keep</p><script>alert(1)</script><style>p{x:y}</style><iframe src="https://evil"></iframe>
            <form><input value="secret"></form><noscript>ns</noscript><svg><text>svgtext</text></svg><p>end</p>]])
        contains(md, "keep"); contains(md, "end")
        for _, bad in ipairs({ "alert", "p{x:y}", "evil", "secret", "svgtext", "ns" }) do eq(md:find(bad, 1, true), nil, bad) end
    end)

    it("only keeps http(s) links and images; javascript:/data: URLs vanish but the text stays", function()
        local md = H.convert([[<a href="javascript:alert(1)">click</a> <a href="data:text/html,x">d</a>
            <a href="HTTPS://ok.example/x">ok</a> <img src="data:image/png;base64,AAAA" alt="bad">
            <img src="https://img.example/a.png" alt="pic [x]"> <a href="https://x.example/a b">sp</a>]])
        eq(md:find("javascript", 1, true), nil); eq(md:find("data:", 1, true), nil)
        contains(md, "click"); contains(md, "[image: pic x](https://img.example/a.png)")
        eq(md:find("a b", 1, true), nil)
    end)

    it("decodes entities safely (numeric, hex, named) and strips control characters", function()
        eq(H.decodeEntities("&amp;&lt;&gt;&quot;&#39;&#x41;&#66;&hellip;&unknown;"), "&<>\"'AB…&unknown;")
        eq(H.decodeEntities("&#0;&#1;&#xD800;&#99999999;"), "")
        local md = H.convert("<p>a\0b\1c</p>")
        eq(md, "abc")
    end)

    it("is bounded and survives malformed markup", function()
        local big = string.rep("<p>x</p>", 100000)
        truthy(#H.convert(big, 1000) <= 1000)
        for _, junk in ipairs({ "<", "<<<>>>", "<p", "<a href='", "<!--", "<![CDATA[", "</p></p></div>", "<script>", string.rep("<div>", 5000) }) do
            truthy(type(H.convert(junk)) == "string")
        end
        eq(H.convert(nil), ""); eq(H.convert(42), "")
        eq(H.convert(""), "")
    end)

    it("does not let unterminated skip tags swallow later safe content incorrectly", function()
        eq(H.convert("<script>x</script><p>after</p>"), "after")
        eq(H.convert("<p>before</p><script>never closed"), "before")
    end)
end)
