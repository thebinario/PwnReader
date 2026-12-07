-- Monochrome syntax emphasis for the Code Viewer: line-based tokenizers that mark keywords (bold), comments
-- (italic, grey) and, for JSON/YAML/HTTP, keys / header names (bold). No colours, nothing multi-line (block
-- comments and triple-quoted strings are shown without emphasis), and it only ever LABELS text: the text itself
-- is never changed. Approach inspired by Prism/highlight.js "token classes" (no code reused).
local H = {}

local function set(list) local s = {} for _, w in ipairs(list) do s[w] = true end return s end

local LANGS = {
    python = { kw = set{ "def", "class", "import", "from", "as", "return", "if", "elif", "else", "for", "while", "in", "not", "and", "or",
        "try", "except", "finally", "with", "lambda", "pass", "break", "continue", "raise", "yield", "global", "None", "True", "False", "async", "await", "is" }, comment = "#" },
    javascript = { kw = set{ "const", "let", "var", "function", "return", "if", "else", "for", "while", "do", "new", "class", "extends", "import", "from",
        "export", "default", "try", "catch", "finally", "throw", "await", "async", "typeof", "instanceof", "in", "of", "null", "undefined", "true", "false", "this", "switch", "case", "break", "continue" }, comment = "//" },
    php = { kw = set{ "function", "return", "if", "else", "elseif", "foreach", "for", "while", "echo", "class", "new", "public", "private", "protected", "static",
        "namespace", "use", "try", "catch", "throw", "null", "true", "false", "require", "include" }, comment = "//" },
    go = { kw = set{ "func", "package", "import", "return", "if", "else", "for", "range", "var", "const", "type", "struct", "interface", "go", "defer", "select", "switch", "case", "nil", "true", "false", "map", "chan" }, comment = "//" },
    java = { kw = set{ "public", "private", "protected", "static", "void", "class", "interface", "extends", "implements", "new", "return", "if", "else", "for", "while",
        "try", "catch", "finally", "throw", "throws", "import", "package", "final", "null", "true", "false", "this", "int", "long", "String", "boolean" }, comment = "//" },
    c = { kw = set{ "int", "char", "void", "long", "short", "unsigned", "struct", "enum", "typedef", "return", "if", "else", "for", "while", "do", "switch", "case", "break",
        "continue", "sizeof", "static", "const", "NULL", "include", "define" }, comment = "//" },
    bash = { kw = set{ "if", "then", "else", "elif", "fi", "for", "while", "do", "done", "case", "esac", "function", "in", "export", "local", "return", "exit", "echo", "sudo" }, comment = "#" },
    powershell = { kw = set{ "if", "else", "elseif", "foreach", "for", "while", "function", "param", "return", "try", "catch", "finally", "throw", "switch", "break", "continue" }, comment = "#", icase = true },
    sql = { kw = set{ "select", "from", "where", "and", "or", "not", "insert", "into", "values", "update", "set", "delete", "drop", "table", "create", "union", "all", "join",
        "left", "right", "inner", "outer", "on", "group", "by", "order", "having", "limit", "offset", "as", "null", "like", "in", "between", "sleep", "exec" }, comment = "--", icase = true },
    yaml = { kw = set{ "true", "false", "null" }, comment = "#" },
}
LANGS.typescript = LANGS.javascript
LANGS.cpp = LANGS.c
LANGS.terminal = LANGS.bash
LANGS.json = { kw = set{ "true", "false", "null" } }

local function utf8chars(s)
    local out = {}
    for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do out[#out + 1] = ch end
    return out
end

-- Returns an array of { text = "...", cls = nil | "k" | "c" } covering the whole line.
function H.line(lang, line)
    if #line > 2000 then return { { text = line } } end
    local segs = {}
    local function add(text, cls)
        if text == "" then return end
        local last = segs[#segs]
        if last and last.cls == cls then last.text = last.text .. text else segs[#segs + 1] = { text = text, cls = cls } end
    end

    if lang == "diff" then
        -- bold = added lines and headers, grey italic = removed; context plain. The +/- sign carries the meaning too.
        if line:match("^@@") or line:match("^diff ") or line:match("^index ") or line:match("^%-%-%- ") or line:match("^%+%+%+ ") then
            add(line, "k")
        elseif line:sub(1, 1) == "+" then add(line, "k")
        elseif line:sub(1, 1) == "-" then add(line, "c")
        else add(line) end
        return segs
    end
    if lang == "http" then
        local name, rest = line:match("^([%w%-]+)(:.*)$")
        if name then add(name, "k"); add(rest) return segs end
        local method, tail = line:match("^(%u+)(%s+%S+%s+HTTP/[%d%.]+.*)$")
        if method then add(method, "k"); add(tail) return segs end
        if line:match("^HTTP/[%d%.]+%s+%d%d%d") then add(line, "k") return segs end
        add(line) return segs
    elseif lang == "xml" or lang == "html" then
        local pos = 1
        while pos <= #line do
            local s, e = line:find("^<!%-%-.-%-%->", pos)
            if not s then s, e = line:find("^<!%-%-.*$", pos) end
            if s then add(line:sub(s, e), "c"); pos = e + 1
            else
                local ts, te = line:find("^</?[%a!?][%w:%-]*", pos)
                if ts then add(line:sub(ts, te), "k"); pos = te + 1
                else add(line:sub(pos, pos)); pos = pos + 1 end
            end
        end
        return segs
    elseif lang == "terminal" then
        local prompt, cmd = line:match("^(%$ )(.*)$")
        if prompt then add(prompt, "k"); add(cmd, "k") return segs end
    elseif lang == "yaml" then
        local indent, dash, key, rest = line:match("^(%s*)(%-?%s*)([%w_%.%-]+)(:.*)$")
        if key and not line:match("^%s*#") then add(indent .. dash); add(key, "k"); add(rest) return segs end
    end

    local cfg = LANGS[lang]
    if not cfg then add(line) return segs end
    local chars = utf8chars(line)
    local i, n = 1, #chars
    local json_keys = lang == "json"
    while i <= n do
        local c = chars[i]
        if cfg.comment and (c .. (chars[i + 1] or "")) == cfg.comment:sub(1, 2) and #cfg.comment == 2 then
            add(table.concat(chars, "", i), "c"); break
        elseif cfg.comment and #cfg.comment == 1 and c == cfg.comment and (lang ~= "bash" and lang ~= "terminal" or i == 1 or chars[i - 1]:match("%s")) then
            add(table.concat(chars, "", i), "c"); break
        elseif c == '"' or c == "'" or (c == "`" and lang ~= "bash") then
            local j = i + 1
            while j <= n and chars[j] ~= c do if chars[j] == "\\" then j = j + 1 end j = j + 1 end
            local text = table.concat(chars, "", i, math.min(j, n))
            local k = j + 1
            while k <= n and chars[k]:match("%s") do k = k + 1 end
            add(text, json_keys and chars[k] == ":" and "k" or nil)
            i = j + 1
        elseif c:match("[%a_]") then
            local j = i
            while j <= n and chars[j]:match("[%w_]") do j = j + 1 end
            local word = table.concat(chars, "", i, j - 1)
            add(word, cfg.kw[cfg.icase and word:lower() or word] and "k" or nil)
            i = j
        else
            add(c); i = i + 1
        end
    end
    return segs
end

-- Plain-text fallback segmenter: a single unstyled segment.
function H.segmenter(lang)
    if not LANGS[lang] and lang ~= "http" and lang ~= "xml" and lang ~= "html" and lang ~= "diff" then return nil end
    return function(line) return H.line(lang, line) end
end

local function esc(s)
    return (s:gsub("[&<>]", { ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;" }))
end

-- Rows (from code_format.render with a segmenter) -> an HTML document body for TextViewer's html mode.
-- Only <pre>, <b>, <i> and <span style="color:#555"> are ever emitted; all text is escaped.
function H.toHtml(rows, numbers_gutter)
    local out = { '<pre style="margin:0">' }
    for _, row in ipairs(rows) do
        if numbers_gutter and numbers_gutter > 0 then
            local label = row.n and string.format("%" .. (numbers_gutter - 2) .. "d", row.n) or (" "):rep(numbers_gutter - 2)
            out[#out + 1] = '<span style="color:#555">' .. label .. "  </span>"
        end
        for _, seg in ipairs(row.segs or { { text = row.text } }) do
            local t = esc(seg.text)
            if seg.cls == "k" then out[#out + 1] = "<b>" .. t .. "</b>"
            elseif seg.cls == "c" then out[#out + 1] = '<i><span style="color:#555">' .. t .. "</span></i>"
            else out[#out + 1] = t end
        end
        out[#out + 1] = "\n"
    end
    out[#out + 1] = "</pre>"
    return table.concat(out)
end

return H
