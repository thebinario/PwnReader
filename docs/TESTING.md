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
95 tests passed, 0 failed. Mutation checks confirmed the suite fails when the host allowlist or the URL scheme
filter is removed. Not executed in this environment: the CI path using `os.execute("test -d")` in
`tests/helpers/env.lua` (Linux only), and `luacheck`.

Also verified outside the test-suite: a generated EPUB passes Python `zipfile` and XML well-formedness checks and
converts with Calibre's `ebook-convert`; live requests to the HackerOne GraphQL search and `/reports/<id>.json`
endpoints were made from a desktop with curl using the same request shapes the plugin uses.

## NOT verified (requires a Kindle)
Everything touching real KOReader: plugin loading, menu placement, widgets, `ssl.https`/CA bundle discovery,
`cert:extensions()/subject()` API used for the hostname check, Wi-Fi handling, opening EPUB in the reader.

## Manual Kindle checklist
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
