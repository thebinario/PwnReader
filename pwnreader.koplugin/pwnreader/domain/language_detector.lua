-- Language identification for code blocks, fully local. The language declared by the source (Markdown
-- info string / HTML class) always wins; heuristics only run when it is missing or unknown, and they are
-- deliberately conservative: when nothing scores clearly, the block stays "text" (plain monospace).
-- Strategy inspired by highlight.js/Pygments "guess" scoring (no code reused).
local Json = require("pwnreader/core/json")

local D = {}

D.LANGUAGES = { "python", "javascript", "typescript", "php", "go", "java", "cpp", "c", "bash", "powershell",
    "sql", "http", "json", "xml", "html", "yaml", "terminal", "diff", "text" }
local KNOWN = {}
for _, l in ipairs(D.LANGUAGES) do KNOWN[l] = true end

local ALIASES = {
    py = "python", python3 = "python", py3 = "python", js = "javascript", node = "javascript", jsx = "javascript",
    mjs = "javascript", ts = "typescript", tsx = "typescript", sh = "bash", shell = "bash", zsh = "bash",
    console = "bash", ["shell-session"] = "bash", ps1 = "powershell", pwsh = "powershell", ps = "powershell",
    ["c++"] = "cpp", cc = "cpp", cxx = "cpp", ["h"] = "c", yml = "yaml", htm = "html", xhtml = "html",
    request = "http", response = "http", httpie = "http", golang = "go", jsonc = "json", json5 = "json",
    plaintext = "text", txt = "text", plain = "text", none = "text", output = "terminal", log = "terminal",
    patch = "diff", udiff = "diff", mysql = "sql", postgresql = "sql", sqlite = "sql", svg = "xml", rss = "xml",
}

-- Normalise a declared language token ("```Python title=x") to one of D.LANGUAGES, or nil when unknown.
function D.normalize(declared)
    if type(declared) ~= "string" then return nil end
    local tok = declared:lower():match("^%s*{?%.?([%w%+%-#_]+)")
    if not tok then return nil end
    tok = tok:gsub("^language%-", ""):gsub("^lang%-", "")
    tok = ALIASES[tok] or tok
    return KNOWN[tok] and tok or nil
end

local HTTP_METHODS = { GET = 1, POST = 1, PUT = 1, DELETE = 1, PATCH = 1, HEAD = 1, OPTIONS = 1, TRACE = 1, CONNECT = 1 }
local SHELL_CMDS = { "curl", "wget", "nmap", "sqlmap", "git", "cat", "echo", "ls", "cd", "sudo", "grep", "chmod", "nc",
    "ncat", "ssh", "docker", "export", "python", "python3", "node", "npm", "pip", "ffuf", "gobuster", "nikto", "msfconsole",
    "openssl", "dig", "nslookup", "ping", "whoami", "id", "uname", "find", "sed", "awk", "tar", "unzip", "base64", "xxd",
    "mkdir", "rm", "cp", "mv", "touch", "kubectl", "aws", "ruby", "perl", "php", "java", "go", "make", "burpsuite" }
local CMD_SET = {}
for _, c in ipairs(SHELL_CMDS) do CMD_SET[c] = true end

local function lines(text, limit)
    local out = {}
    for l in (text .. "\n"):gmatch("(.-)\r?\n") do
        out[#out + 1] = l
        if #out >= limit then break end
    end
    return out
end

local function firstNonEmpty(ls)
    for _, l in ipairs(ls) do if l:match("%S") then return l end end
end

local function count(ls, pat)
    local n = 0
    for _, l in ipairs(ls) do if l:match(pat) then n = n + 1 end end
    return n
end

-- Notes, comments and labels that authors put BEFORE a payload ("Response:", "# the server answers", "// output",
-- "Note: ..."). Conservative: a line only counts when it is blank, a comment, or a short label/sentence ending in ":".
local function preambleLine(l)
    if not l:match("%S") then return true end
    local t = l:gsub("^%s+", ""):gsub("%s+$", "")
    if t:match("^//") or t:match("^/%*.*%*/$") or t:match("^<!%-%-.*%-%->$") or t:match("^%-%- ") then return true end
    if t:match("^#") and not t:match("^#!") and not t:match("^#include") and not t:match("^#%[") then return true end
    if t:match("^%*%*[^*]+%*%*:?$") then return true end
    if #t <= 120 and t:sub(-1) == ":" and not t:match("^[%$>]") and not t:match("[{}<>\"=;|]") then return true end
    if t:match("^[Nn]otes?:%s") or t:match("^NOTE:%s") then return true end
    return false
end

D.MAX_PREAMBLE_LINES = 30

-- Splits "notes before the payload" from the payload. Returns preamble (with its trailing newline), body; or nil when
-- the text has no such leading notes. The preamble needs at least one non-blank line; the body must start with
-- something that is not itself a note. Pure text slicing: preamble .. body == text, always.
function D.splitPreamble(text)
    if type(text) ~= "string" then return nil end
    local pos, n, seen = 1, 0, false
    while pos <= #text and n <= D.MAX_PREAMBLE_LINES do
        local nl = text:find("\n", pos, true)
        local line = text:sub(pos, (nl or #text + 1) - 1):gsub("\r$", "")
        if not preambleLine(line) then break end
        if line:match("%S") then seen = true end
        if not nl then return nil end
        pos = nl + 1
        n = n + 1
    end
    if not seen or n > D.MAX_PREAMBLE_LINES or pos > #text or not text:sub(pos):match("%S") then return nil end
    return text:sub(1, pos - 1), text:sub(pos)
end

-- Returns language, confidence ("high"|"low"). Never errors.
function D.guess(text)
    if type(text) ~= "string" or not text:match("%S") then return "text", "low" end
    -- Notes before a structured payload: the payload decides (only when it is JSON, HTTP or markup).
    local pre, body = D.splitPreamble(text)
    if pre then
        local lang, confidence = D.guess(body)
        if lang == "json" or lang == "http" or lang == "diff" then if confidence == "high" then return lang, "high" end
        elseif lang == "xml" or lang == "html" then return lang, "high" end
    end
    local sample = #text > 20000 and text:sub(1, 20000) or text
    local ls = lines(sample, 200)
    local first = firstNonEmpty(ls) or ""
    local trimmed = first:gsub("^%s+", "")

    -- HTTP request / response
    local method = trimmed:match("^(%u+)%s+%S+%s+HTTP/[%d%.]+%s*$")
    if (method and HTTP_METHODS[method]) or trimmed:match("^HTTP/[%d%.]+%s+%d%d%d") then return "http", "high" end

    -- Unified diff / git patch: a git header, a hunk header, or a ---/+++ file pair.
    for i, l in ipairs(ls) do
        if l:match("^diff %-%-git ") or l:match("^@@ %-%d+,?%d* %+%d+,?%d* @@") then return "diff", "high" end
        if l:match("^%-%-%- %S") and (ls[i + 1] or ""):match("^%+%+%+ %S") then return "diff", "high" end
    end
    -- A bare sequence of removed (-) and added (+) lines is a commit's change even without any header
    -- ("- old" / "+ new", with or without a space after the sign). Needs BOTH signs, so a Markdown/YAML list of "-"
    -- items, shell xtrace ("+ cmd") or "-rw-r--r--" listings alone never qualify, and the signed lines must make up at
    -- least 60% of the non-blank lines (the rest may be context lines).
    local plus, minus, nonblank = 0, 0, 0
    for _, l in ipairs(ls) do
        if l:match("%S") then
            nonblank = nonblank + 1
            local sign = l:sub(1, 1)
            if sign == "+" and not l:match("^%+%+") then plus = plus + 1
            elseif sign == "-" and not l:match("^%-%-") then minus = minus + 1 end
        end
    end
    if plus >= 1 and minus >= 1 and (plus + minus) * 5 >= nonblank * 3 then return "diff", "high" end

    -- JSON (valid), tried before anything that looks at braces
    if trimmed:match("^[%[{]") and #sample < 400000 then
        local ok = Json.decode(text)
        if ok ~= nil then return "json", "high" end
    end

    -- Markup
    local lowhead = text:sub(1, 400):lower()
    if lowhead:match("^%s*<%?xml") then return "xml", "high" end
    if lowhead:match("^%s*<!doctype%s+html") or lowhead:match("^%s*<html") then return "html", "high" end
    if lowhead:match("^%s*<%?php") then return "php", "high" end
    if trimmed:match("^<[%a][%w:%-]*[^>]*>") and text:match("</[%a][%w:%-]*>%s*$") then return "xml", "low" end

    -- Shebang / prompt-driven shell
    if first:match("^#!.*[/ ]b?a?sh") or first:match("^#!.*zsh") then return "bash", "high" end
    if first:match("^#!.*python") then return "python", "high" end
    if first:match("^#!.*node") then return "javascript", "high" end
    if first:match("^#!.*php") then return "php", "high" end
    local prompts = count(ls, "^%$ %S") + count(ls, "^# %S[^#]*%s%-%-?%a")
    if prompts >= 1 and count(ls, "^%$ ") >= 1 then return "terminal", "high" end

    local score = { python = 0, javascript = 0, typescript = 0, go = 0, java = 0, cpp = 0, c = 0, sql = 0, yaml = 0,
        powershell = 0, bash = 0 }
    for _, l in ipairs(ls) do
        local t = l:gsub("^%s+", "")
        -- python
        if t:match("^import [%w_%.]+") or t:match("^from [%w_%.]+ import ") then score.python = score.python + 2 end
        if t:match("^def [%w_]+%(.-%)%s*:") or t:match("^class [%w_]+.-:%s*$") then score.python = score.python + 2 end
        if t:match("^print%(") or t:match("^if __name__ ==") or t:match("^elif .-:%s*$") or t:match("^with .- as .-:%s*$") then score.python = score.python + 1 end
        if t:match("^for [%w_, ]+ in .-:%s*$") or t:match("^try:%s*$") or t:match("^except.-:%s*$") then score.python = score.python + 1 end
        -- javascript / typescript
        if t:match("^const [%w_{}, ]+ =") or t:match("^let [%w_]+ =") or t:match("^var [%w_]+ =") then score.javascript = score.javascript + 2 end
        if t:match("function%s*[%w_]*%(") or t:match("=>%s*[{%(]?") then score.javascript = score.javascript + 1 end
        if t:match("console%.log%(") or t:match("document%.") or t:match("window%.") or t:match("require%(") or t:match("fetch%(") then score.javascript = score.javascript + 1 end
        if t:match("^interface [%w_]+") or t:match("^type [%w_]+ =") or t:match(":%s*string[;,%)=%s]") or t:match(":%s*number[;,%)=%s]") then score.typescript = score.typescript + 2 end
        -- go
        if t:match("^package [%w_]+%s*$") or t:match("^func [%w_%(]") or t:match("^import %(") or t:match(":=") and t:match("%a") then score.go = score.go + 1 end
        if t:match("^package [%w_]+%s*$") or t:match("^func [%w_]*%(") then score.go = score.go + 2 end
        -- java
        if t:match("^public class ") or t:match("^public static void main") or t:match("System%.out%.print") or t:match("^import java%.") then score.java = score.java + 2 end
        -- c / c++
        if t:match("^#include%s*[<\"]") then score.c = score.c + 2 end
        if t:match("^int main%s*%(") or t:match("printf%(") then score.c = score.c + 1 end
        if t:match("std::") or t:match("^using namespace ") or t:match("cout%s*<<") then score.cpp = score.cpp + 2 end
        -- sql
        local up = t:upper()
        if up:match("^SELECT%s.+%sFROM%s") or up:match("^INSERT%s+INTO%s") or up:match("^UPDATE%s+[%w_]+%s+SET%s") or up:match("^DELETE%s+FROM%s")
            or up:match("^DROP%s+TABLE") or up:match("%sUNION%s+SELECT%s") or up:match("^CREATE%s+TABLE") then score.sql = score.sql + 2 end
        -- powershell
        if t:match("^[%u][%a]+%-[%u][%a]+") or t:match("^%$[%w_]+%s*=") or t:match("Invoke%-[%u]") or t:match("%-ExecutionPolicy") then score.powershell = score.powershell + 2 end
        -- yaml
        if t:match("^[%w_%-]+:%s*$") or t:match("^[%w_%-]+:%s+[^%s{]") or t:match("^%-%s+[%w_%-]+:%s") then score.yaml = score.yaml + 1 end
        -- bash
        local word = t:match("^([%w_%-%.]+)%s")
        if word and CMD_SET[word] and (t:match("%s%-%-?[%w]") or t:match("https?://") or t:match("|") or t:match("&&") or t:match(">")) then score.bash = score.bash + 2 end
        if t:match("^for %w+ in .-; do") or t:match("^if %[ .- %]; then") or t:match("^echo ") or t:match("^export [%w_]+=") then score.bash = score.bash + 1 end
    end
    if score.yaml < 3 or count(ls, "[{};]%s*$") > 1 then score.yaml = 0 end
    if score.typescript > 0 and score.javascript > 0 then score.typescript = score.typescript + score.javascript end
    if score.cpp > 0 then score.cpp = score.cpp + score.c end
    local best, best_s, second_s = "text", 0, 0
    for lang, s in pairs(score) do
        if s > best_s then second_s = best_s; best, best_s = lang, s elseif s > second_s then second_s = s end
    end
    -- Need a clear, non-trivial winner; otherwise it is plain text (never guess on prose).
    if best_s >= 2 and best_s > second_s then return best, best_s >= 4 and "high" or "low" end
    return "text", "low"
end

-- declared: info-string/class (may be nil). Returns language, source ("declared"|"detected"|"none").
function D.detect(declared, text)
    local d = D.normalize(declared)
    if d then return d, "declared" end
    local lang, confidence = D.guess(text)
    if lang ~= "text" and confidence then return lang, "detected" end
    return "text", "none"
end

return D
