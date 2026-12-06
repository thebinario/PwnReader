# Testing

## Layers
| Layer | Location | Runs where |
|---|---|---|
| Unit | `tests/unit` | any LuaJIT, no KOReader needed |
| Integration (fake transport, real fixtures, real filesystem) | `tests/integration` | any LuaJIT |
| UI smoke (stubbed KOReader widgets) | `tests/integration/ui_smoke_spec.lua` | any LuaJIT |
| Manual, physical Kindle | checklist below | device |

Run: `luajit tests/run.lua [filter]` or, without a LuaJIT binary, `pip install lupa && python scripts/run_tests_lupa.py`.

Mocks and fixtures exist **only** under `tests/`. Fixtures in `tests/fixtures/` come from real public
HackerOne responses captured 2026-12-06 (report bodies truncated, signed attachment URLs replaced).

## Executed so far (2026-12-06, Windows, LuaJIT 2.1 via lupa)
**134 tests passed, 0 failed** (unit, integration, UI-with-stubs, regression of all v0.1.0 tests, adapted where the
query builder changed). Mutation checks: removing the host allowlist, the URL-scheme filter, the keyword
quote-stripping or the weakness whitelist each makes the suite fail.

**Live contract check** (`python scripts/live_contract_check.py`, real HackerOne, same query strings the plugin
builds): severity, weakness, category, program, reward range, year, combined filters, both sort orders, empty
search, hostile keywords and pagination all behaved as asserted (27 checks, all passed). This is a desktop,
not the Kindle.

Also verified outside the suite (v0.1.0): a generated EPUB passes Python `zipfile`/XML checks and converts in Calibre.

**Emulator:** the KOReader desktop emulator is not available in this environment (no Linux build; WSL here is
broken). Therefore no UI run inside real KOReader has been done for v0.2.0.
Not executed here: the Linux-only `os.execute("test -d")` path of `tests/helpers/env.lua`, and `luacheck` (CI).

## NOT verified (requires a Kindle)
Everything touching real KOReader: plugin loading, menu placement, widgets, `ssl.https`/CA bundle discovery,
`cert:extensions()/subject()` API used for the hostname check, Wi-Fi handling, opening EPUB in the reader.

## Manual Kindle checklist (v0.2.0 additions come first; the v0.1.0 list below must still pass)
Record: Kindle model, firmware, jailbreak, KOReader version, PwnReader version.
A. Explorer
1. [ ] Menu shows Latest Reports, Search Reports, Vulnerability Types, Top Bounties, Reports by Program, Downloaded Reports, About.
2. [ ] Latest Reports: header row reads "Filters: all disclosed reports | Newest first | N results"; ✓ and bounty marks still appear.
3. [ ] Search "ssrf": results appear; header shows the keywords and an exact count; typing quotes/brackets/emoji does not break anything.
4. [ ] Search a nonsense word: "0 results" and the "No reports match" row; no crash, no Load more.
5. [ ] Tap the header row -> Filters editor. Set Severity (multi), Category, Weakness, Reward, Year, Sort; each row shows the new value; "Apply and search" reloads.
6. [ ] Reports by Program: "gitlab" works; "nope-zz" says no public program; an invalid handle (spaces, quotes) is refused.
7. [ ] Top Bounties: first rows have the largest bounties, descending.
8. [ ] "Load more…" works once (25 -> 50); then the explanatory row about HackerOne's 50-result limit appears. Narrowing with Year shows other results.
9. [ ] Count label: unfiltered "10,000+ results (HackerOne search limit)", never "10,000 results".
10. [ ] Wi-Fi off: each action asks to connect; failing network shows a readable message and leaves the previous list on screen.
11. [ ] E-ink: page turns in the list and pickers are smooth; no ghosting or flashing worse than v0.1.0.
12. [ ] Download/Open/Remove still work from search results (regression).
B. v0.1.0 regression: items below.

## Manual Kindle checklist (v0.1.0)
Record: Kindle model, firmware, jailbreak, KOReader version, PwnReader version.
1. [ ] Plugin appears under Tools → More tools → PwnReader; no errors in `crash.log`.
2. [ ] Latest Reports with Wi-Fi off: Wi-Fi prompt appears; after connecting the list loads.
3. [ ] List shows severity, title, program, bounty; "Load more…" appends 25 rows; position is sensible.
4. [ ] Tap a report: details open within ~10 s; preview readable; buttons work.
5. [ ] Download: success, ✓ appears in list; file exists under `<datadir>/pwnreader/<id>.epub`.
6. [ ] Open: EPUB renders (headings, code blocks, lists, tables), highlight works, progress is saved.
7. [ ] Airplane mode: Downloaded Reports lists and opens the report.
8. [ ] Remove download from details and via long-press in the library.
9. [ ] TLS: with no CA bundle reachable, the error mentions the CA bundle (and nothing is fetched).
10. [ ] Repeated rapid requests: no crash on HTTP 429 (message shown).
11. [ ] Memory/battery: load 100+ rows, download 5 reports, note behaviour and battery drop.
12. [ ] Large report (50 KB+ body) downloads and opens without freezing.
