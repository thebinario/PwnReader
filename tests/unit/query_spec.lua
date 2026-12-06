local Query = require("pwnreader/domain/query")
local Taxonomy = require("pwnreader/domain/taxonomy")

local function spec(t) local s = Query.new(); for k, v in pairs(t) do s[k] = v end; return s end

describe("Query.toLucene", function()
    it("defaults to all disclosed reports, newest first", function()
        eq(Query.toLucene(Query.new()), "disclosed:true")
        eq(Query.sortOf(Query.new()).field, "disclosed_at"); eq(Query.sortOf(Query.new()).direction, "DESC")
    end)
    it("turns each keyword into an AND-ed quoted term", function()
        eq(Query.toLucene(spec{ text = "ssrf  metadata" }), 'disclosed:true AND "ssrf" AND "metadata"')
    end)
    it("combines every filter type with AND and OR inside a filter", function()
        local q = assert(Query.toLucene(spec{
            text = "oauth", severities = { "critical", "high" },
            weaknesses = { "Server-Side Request Forgery (SSRF)" }, programs = { "gitlab", "shopify" },
            bounty_min = 500, bounty_max = 5000 }))
        eq(q, 'disclosed:true AND "oauth" AND severity_rating:(critical OR high)'
            .. ' AND cwe:("Server-Side Request Forgery (SSRF)") AND team_handle:("gitlab" OR "shopify")'
            .. ' AND total_awarded_amount:[500 TO 5000]')
    end)
    it("expands categories into their weaknesses and unions them with explicit ones", function()
        local q = assert(Query.toLucene(spec{ categories = { "forgery" }, weaknesses = { "SQL Injection", "Open Redirect" } }))
        contains(q, '"Cross-Site Request Forgery (CSRF)"'); contains(q, '"SQL Injection"')
        local _, n = q:gsub('"Open Redirect"', "")
        eq(n, 1, "duplicates removed")
    end)
    it("supports open-ended and one-sided bounty ranges", function()
        contains(Query.toLucene(spec{ bounty_min = 1 }), "total_awarded_amount:[1 TO *]")
        contains(Query.toLucene(spec{ bounty_max = 100 }), "total_awarded_amount:[0 TO 100]")
    end)
    it("filters by disclosure year", function()
        contains(Query.toLucene(spec{ year = 2024 }), "disclosed_at:[2024-01-01 TO 2024-12-31]")
        eq(Query.describe(spec{ year = 2019 }), "2019")
        truthy(Query.hasFilters(spec{ year = 2019 }))
    end)
    it("maps sorts", function()
        eq(Query.sortOf(spec{ sort = "bounty" }).field, "total_awarded_amount")
        eq(Query.sortOf(spec{ sort = "oldest" }).direction, "ASC")
    end)
end)

describe("Query validation and injection safety", function()
    it("rejects unknown vocab, handles and numbers", function()
        local bad = {
            { sort = "random" }, { severities = { "urgent" } }, { categories = { "nope" } },
            { weaknesses = { 'x" OR cwe:*' } }, { programs = { 'a" OR team_handle:"b' } },
            { programs = { "UPPER" } }, { programs = { "a b" } }, { bounty_min = -1 }, { bounty_min = 1.5 },
            { bounty_max = "9" }, { year = 1999 }, { year = 2200 }, { year = 2024.5 }, { year = "2024" }, { bounty_min = 10, bounty_max = 5 }, { bounty_min = 1e12 },
        }
        for i, t in ipairs(bad) do
            local ok = Query.validate(spec(t))
            falsy(ok, "case " .. i)
            eq(Query.toLucene(spec(t)), nil)
        end
    end)
    it("strips quotes, backslashes and control characters from keywords", function()
        local q = Query.toLucene(spec{ text = 'foo" OR cwe:* \\ \n bar\0' })
        eq(q, 'disclosed:true AND "foo" AND "OR" AND "cwe:*" AND "bar"')
        lacks(q, '\\'); lacks(q, "\n")
    end)
    it("keeps operators harmless because every term is quoted", function()
        local q = Query.toLucene(spec{ text = "a OR b NOT -c (d) *" })
        eq(q, 'disclosed:true AND "a" AND "OR" AND "b" AND "NOT" AND "-c" AND "(d)"')
    end)
    it("bounds words, word length and total text", function()
        local words = {}
        for i = 1, 30 do words[i] = "w" .. i end
        eq(#Query.textWords(table.concat(words, " ")), 8)
        eq(#Query.textWords(string.rep("a", 500))[1], 64)
        eq(#Query.textWords("   \"\" \\ "), 0)
    end)
    it("accepts non-ASCII keywords", function()
        eq(#Query.textWords("segurança é bom"), 3)
    end)
    it("never throws on garbage", function()
        for _, v in ipairs({ 1, "x", true }) do falsy(Query.validate(v)) end
        eq(#Query.textWords(nil), 0)
    end)
end)

describe("Query helpers", function()
    it("copies deeply", function()
        local a = spec{ severities = { "high" }, text = "x" }
        local b = Query.copy(a)
        b.severities[1] = "low"; b.text = "y"
        eq(a.severities[1], "high"); eq(a.text, "x")
    end)
    it("detects active filters (sort alone is not a filter)", function()
        falsy(Query.hasFilters(spec{ sort = "bounty" }))
        truthy(Query.hasFilters(spec{ text = "x" })); truthy(Query.hasFilters(spec{ bounty_min = 0 }))
        falsy(Query.hasFilters(spec{ text = '""' }))
    end)
    it("describes specs for headers", function()
        local s, sort = Query.describe(Query.new())
        eq(s, "all disclosed reports"); eq(sort, "Newest first")
        local d = Query.describe(spec{ text = "xss", severities = { "high" }, programs = { "gitlab" }, bounty_min = 1000 })
        eq(d, '"xss" · HIGH · program: gitlab · $1,000+')
    end)
end)

describe("Taxonomy", function()
    it("has unique, non-empty names and categories", function()
        truthy(#Taxonomy.categories >= 10); truthy(#Taxonomy.weaknesses >= 60)
        local seen = {}
        for _, n in ipairs(Taxonomy.weaknesses) do
            falsy(seen[n], n); seen[n] = true
            falsy(n:find('["\\]'), "names must be safe inside a quoted phrase: " .. n)
        end
        for _, c in ipairs(Taxonomy.categories) do truthy(#c.weaknesses > 0, c.id) end
    end)
    it("is sorted for display", function()
        for i = 2, #Taxonomy.weaknesses do truthy(Taxonomy.weaknesses[i - 1] <= Taxonomy.weaknesses[i]) end
    end)
end)

describe("Query fuzzing (security property)", function()
    it("keeps every user-controlled byte inside quoted terms for random input", function()
        math.randomseed(20261206)
        local alphabet = { '"', "\\", "'", "(", ")", "[", "]", "{", "}", ":", "*", "?", "~", "^", "-", "+", "!", "&", "|",
            "/", " ", "\t", "\n", "\r", "\0", "\127", "a", "Z", "9", "\195\169", "OR", "AND", "NOT", "TO", "cwe:", "#", "$" }
        for _ = 1, 3000 do
            local parts = {}
            for i = 1, math.random(1, 40) do parts[i] = alphabet[math.random(#alphabet)] end
            local q = Query.toLucene(spec{ text = table.concat(parts) })
            truthy(q, "valid text must always produce a query")
            lacks(q, "\\"); lacks(q, "\n"); lacks(q, "\0")
            local _, quotes = q:gsub('"', "")
            eq(quotes % 2, 0, "unbalanced quotes in: " .. q)
            -- Remove all quoted terms: only the fixed grammar may remain.
            local skeleton = q:gsub('"[^"]*"', "T")
            eq((skeleton:gsub(" AND T", "")), "disclosed:true", "unexpected structure: " .. skeleton)
        end
    end)

    it("produces GraphQL-safe strings end to end", function()
        local HackerOne = require("pwnreader/providers/hackerone")
        math.randomseed(7)
        for _ = 1, 500 do
            local chars = {}
            for i = 1, 30 do chars[i] = string.char(math.random(0, 255)) end
            local s = spec{ text = table.concat(chars) }
            local gql = HackerOne.buildSearchQuery(s, 25, nil)
            if gql then
                local inner = gql:match('query_string: "(.-)", first:')
                -- inside the GraphQL string literal, every quote must be escaped
                truthy(inner and not inner:gsub('\\"', ""):find('"', 1, true), "unescaped quote in GraphQL string")
                lacks(gql, "\n")
            end
        end
    end)
end)
