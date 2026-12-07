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

### v0.3.0 (2026-12-06; Windows via lupa, plus GitHub Actions on Ubuntu for CI)
Automated: updater (SemVer ordering incl. 0.9.0 < 0.10.0 and prerelease rules; SHA-256 NIST vectors and padding
boundaries; hardened ZIP reader incl. ZIP Slip, absolute/backslash/hidden names, symlink mode, duplicates, compressed or
encrypted entries, size lies, CRC errors, limits; GitHub provider incl. missing assets, look-alike names/URLs, drafts,
pre-releases, 403/429/network/invalid JSON; download verification incl. wrong checksum/manifest/digest, truncated
download, hostile packages, version/schema mismatch, low disk space; install/rollback incl. swap failure at each step,
no mixing of old/new files, interrupted-install recovery, confirmation after restart; **personal data byte-identical
after install and rollback between two versions**; UI flow with stubbed widgets). Personal Library (favorites,
history, finished dates, bounds, corrupt files) and data-schema migration. Tooling tests: manifest, STORE zips,
release-trio validation. Mutation checks: removing the SHA-256 comparison, the name check, the asset-URL checks, the
STORE-only check, the unexpected-file check, the CRC check, the rename restore, the downgrade guard or the pre-install
backup each makes the suite fail (11/11).
Not executed: anything inside real KOReader (no emulator here), a real install on a Kindle, a real GitHub download of a
published ZIP by the plugin (the pipeline publishes the files; the on-device client was tested against fakes).

## NOT verified (requires a Kindle)
Everything touching real KOReader: plugin loading, menu placement, widgets, `ssl.https`/CA bundle discovery,
`cert:extensions()/subject()` API used for the hostname check, Wi-Fi handling, opening EPUB in the reader.

## Manual Kindle checklist: v0.3.0 (Personal Library + Native Updater; earlier lists must still pass)
1. Install `PwnReader-v0.3.0.zip` manually. PwnReader > Settings shows Software Update and three toggles (defaults:
   startup check off, pre-releases off, keep backup on).
2. Favorites: open a report > Favorite; it appears in Favorites (also after restarting KOReader and with Wi-Fi off);
   remove it by long-press.
3. History: open a downloaded report; it appears in Reading History with a count; "Mark as read" shows `read`; downloaded
   reports list shows count and size in its title.
4. Existing downloads from v0.2.0 are still listed after installing 0.3.0 (same data directory).
5. Software Update > Check for updates with Wi-Fi off: Wi-Fi prompt/offline error is readable, nothing crashes.
6. With Wi-Fi on and no newer release: status "Up to date".
## OTA test result (2026-12-06)
Owner: update v0.3.0 -> v0.3.1-rc.1 downloaded and installed on the Kindle without USB, everything worked as before.
Not reported: step e (Restore previous version), device model/firmware/KOReader version.
## OTA test procedure (needs the owner to authorise a pre-release, e.g. `v0.3.1-rc.1`; never published automatically)
a. Install 0.3.0 manually; favorite a report, download one, mark one as read (personal data to preserve).
b. Owner publishes `v0.3.1-rc.1` (annotated tag; CI builds the release). Enable *Include pre-releases*.
c. Check for updates > shows v0.3.1-rc.1, size and notes. Download update > "verified (SHA-256)". Install update > confirm.
d. Restart KOReader. Software Update shows installed v0.3.1-rc.1; favorites, history, read mark, downloads unchanged.
e. Restore previous version > confirm > restart: v0.3.0 again, data unchanged. Record device model, firmware, KOReader version.
f. Optional negative checks: Wi-Fi off during download (readable error, plugin intact); airplane mode mid-install is not required.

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

## Back to report list (Kindle)
1. Open a report from Discover with Open; read a little; close the report with KOReader's own controls: the PwnReader list returns on the same page.
2. While reading: top menu > Tools > More tools > PwnReader > Back to report list closes the report and shows the list.
3. Settings > Taps and gestures > (gesture) > Reader: "PwnReader: back to report list" is available; assign it and test it.
4. The entry is greyed out when no PwnReader report is open.

## Smart Code Reader checklist (Kindle, branch `feature/smart-code-reader`; not yet run on a device)
See the numbered list at the end of [SMART_CODE_READER.md](SMART_CODE_READER.md). Automated: `tests/unit/smart_code_spec.lua`,
`tests/integration/code_reader_spec.lua`. Emulator (done, KOReader 2026.07.1 Linux, 600x800, WSL2): real reports with
JavaScript, HTTP, Python, Bash and JSON blocks, EPUB rendering, export, offline sidecar, old-download recovery;
screenshots in `docs/screenshots/smart-code-reader/`. Reproduce with `scripts/setup-dev.sh`, `scripts/run-emulator.sh`.

## v0.3.1-rc.2 interface checklist (Kindle)
Install by OTA from rc.1: PwnReader > Open PwnReader > Updates > enable **Include pre-releases** (Settings or Updates) >
Check for updates > Download > Install > restart. Then, in PwnReader > **Open PwnReader**:
1. Discover loads real reports; 5 rows per page; swipe left/right and the pager work; "Load more" happens at the last loaded page.
2. Chips Unread/Reading/Read filter the loaded list and show "local filter"; All restores it.
3. Filters (title row) opens the filter editor; applying reloads the list. Tap a row: details; Open reads the report.
4. After reading a report, Library shows counts, "Continue reading" with progress, and the three shortcuts work.
5. Updates: Check for updates works; Release notes; Restore previous version (still unreported); the two toggles.
6. Settings: density (7 rows compact), show date/progress, auto-mark-read (finish a report -> it appears as Read),
   offline storage opens the Offline Library, providers, startup check, About.
7. Bottom navigation switches tabs; "Close" exits; Back key (if the device has one) exits; the old menu entries still work.
8. E-Ink: no ghosting problems on tab switch; text legible; touch targets comfortable. Note device model/firmware/KOReader version.
Automated coverage: `tests/unit/layout_spec.lua` (mockup fidelity), `tests/integration/shell_spec.lua`,
`tests/unit/preferences_spec.lua`; `scripts/render_preview.py` makes SVGs of the layout (not device screenshots).
Not covered by any test: real drawing in KOReader (fonts, glyph coverage of "✓", refresh behaviour).
