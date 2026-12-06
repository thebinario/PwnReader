"""Live contract check: build queries with the plugin's own Lua code, send them to HackerOne,
and verify the results really honour every filter and the sort order. Network required.
Dev tool only (not part of CI):  pip install lupa && python scripts/live_contract_check.py
"""
import json, os, sys, time, urllib.request
import lupa.luajit21 as lj

root = os.path.abspath(os.path.join(os.path.dirname(__file__), "..")).replace("\\", "/")
lua = lj.LuaRuntime(unpack_returned_tuples=True)
lua.execute(f'''
package.path = "{root}/pwnreader.koplugin/?.lua;{root}/tests/?.lua;" .. package.path
package.loaded["json"] = require("helpers.json")
Query = require("pwnreader/domain/query")
H1 = require("pwnreader/providers/hackerone")
function build(t, first, after)
  local s = Query.new()
  for k, v in pairs(t) do s[k] = v end
  return assert(H1.buildSearchQuery(s, first, after))
end
''')
build = lua.globals().build

def tbl(**kw):
    out = lua.table()
    for k, v in kw.items():
        out[k] = lua.table_from(v) if isinstance(v, (list, tuple)) else v
    return out

def post(query):
    req = urllib.request.Request("https://hackerone.com/graphql", data=json.dumps({"query": query}).encode(),
        headers={"Content-Type": "application/json", "User-Agent": "PwnReader live-contract-check"})
    time.sleep(0.5)
    return json.load(urllib.request.urlopen(req, timeout=30))

fails = []
def check(name, cond, extra=""):
    print(("PASS " if cond else "FAIL ") + name + (" " + extra if extra else ""))
    if not cond: fails.append(name)

def run(name, spec, pages=1, first=30):
    rows, total, cursor = [], None, None
    for _ in range(pages):
        d = post(build(tbl(**spec), first, cursor))
        if d.get("errors") or not d.get("data"):
            check(name + " (no GraphQL error)", False, json.dumps(d)[:200]); return [], None
        s = d["data"]["search"]; total = s["total_count"]; rows += s["nodes"]
        cursor = s["pageInfo"]["endCursor"]
        if not s["pageInfo"]["hasNextPage"]: break
    check(name + " (no GraphQL error)", True, f"total={total} rows={len(rows)}")
    return rows, total

rows, total = run("default", {})
check("default: all rows have a public report", all(r["report"] for r in rows))
dates = [r["report"]["disclosed_at"] for r in rows]
check("default: newest first", dates == sorted(dates, reverse=True))

rows, total = run("severity critical|high", {"severities": ["critical", "high"]})
check("severity honoured", rows and all((r["severity_rating"] or "").lower() in ("critical", "high") for r in rows))

rows, total = run("weakness SSRF", {"weaknesses": ["Server-Side Request Forgery (SSRF)"]})
check("weakness honoured", rows and all(r["cwe"] == "Server-Side Request Forgery (SSRF)" for r in rows))

rows, total = run("category injection", {"categories": ["injection"]})
inj = {"SQL Injection","Code Injection","Command Injection - Generic","OS Command Injection","CRLF Injection","Resource Injection","XML External Entities (XXE)","HTTP Response Splitting","Remote File Inclusion"}
check("category honoured", rows and all(r["cwe"] in inj for r in rows))

rows, total = run("program gitlab", {"programs": ["gitlab"]})
check("program honoured", rows and all(r["team"]["handle"] == "gitlab" for r in rows))

rows, total = run("bounty >= 5000 sorted", {"bounty_min": 5000, "sort": "bounty"}, pages=2)
amounts = [r["total_awarded_amount"] for r in rows]
check("bounty min honoured", rows and all((a or 0) >= 5000 for a in amounts))
check("bounty sort desc", amounts == sorted(amounts, reverse=True))

rows, total = run("bounty range 1000..2000", {"bounty_min": 1000, "bounty_max": 2000})
check("bounty range honoured", rows and all(1000 <= (r["total_awarded_amount"] or -1) <= 2000 for r in rows))

rows, total = run("oldest first", {"sort": "oldest"})
dates = [r["report"]["disclosed_at"] for r in rows]
check("oldest ascending", dates == sorted(dates))

rows, total = run("combined", {"text": "xss", "severities": ["high"], "bounty_min": 500, "sort": "bounty"}, pages=2)
check("combined honoured", rows and all((r["severity_rating"] or "").lower() == "high" and (r["total_awarded_amount"] or 0) >= 500 for r in rows))

# narrowing never grows the result set
_, t_all = run("count: all", {}); _, t_xss = run("count: xss", {"text": "xss"}); _, t_both = run("count: xss+high", {"text": "xss", "severities": ["high"]})
check("filters narrow monotonically", (t_both or 0) <= (t_xss or 0) <= (t_all or 0), f"{t_all} >= {t_xss} >= {t_both}")

rows, total = run("no results", {"text": "zzqxjkvv9913"})
check("empty search is total=0, no error", total == 0 and rows == [])

rows, total = run("hostile keywords stay harmless", {"text": r'x" OR cwe:* ) \ { }'})
check("hostile keywords produce no GraphQL error", total is not None)

rows, total = run("year 2019", {"year": 2019})
check("year honoured", rows and all(r["report"]["disclosed_at"].startswith("2019") for r in rows))

# Pagination contract: pages of 25 are served normally, no duplicates, and the server marks the end
# of the anonymous window (hasNextPage=false) after 50 results. The plugin honours that signal.
seen, cursor, dup, flags = set(), None, 0, []
for i in range(2):
    d = post(build(tbl(), 25, cursor)); s = d["data"]["search"]
    for n in s["nodes"]:
        k = n["report"]["_id"]; dup += k in seen; seen.add(k)
    flags.append(s["pageInfo"]["hasNextPage"]); cursor = s["pageInfo"]["endCursor"]
check("2 pages x 25: 50 unique rows, no duplicates", dup == 0 and len(seen) == 50, f"unique={len(seen)} dup={dup}")
check("server signals end of window after 50", flags == [True, False], str(flags))

print("\nFAILED:", fails) if fails else print("\nall live contract checks passed")
sys.exit(1 if fails else 0)
