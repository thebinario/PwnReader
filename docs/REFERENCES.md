# References

Analysed 2026-12-06. Clones live outside this repo. No third-party source file has been copied into PwnReader;
where a pattern was adapted, it is noted.

| Project | URL | License | Commit analysed |
|---|---|---|---|
| QuickRSS | https://github.com/qewer33/quickrss.koplugin | MIT | `dcfcb25d48941262bc96b04881cae7b4a7326ebe` |
| KOReader (frontend, plugins) | https://github.com/koreader/koreader | AGPL-3.0 | `6974dcafcc8f5352c89dceeda03dd0ec35d9ea3c` |
| koreader-base (LuaSec patches) | https://github.com/koreader/koreader-base | AGPL-3.0 | `a5adbb4e0e4283ade296e1655871531e13f8b9c2` |
| h1grep | https://github.com/sonnycroco/h1grep | Apache-2.0 | `a9f900373f87f53a9174d3142aaa407d8de1a435` |
| hackerone-reports | https://github.com/reddelexc/hackerone-reports | none declared | `1e1dcf5db2274f7a419b59af6f74bdd3c9b2a193` |
| HackerOne-Disclosed-Reports | https://github.com/ajaysenr/HackerOne-Disclosed-Reports | none declared | `761d5b1d2724acce6c35ff59936d4ea436f815c2` |
| awesome-koreader | https://github.com/jannick-holm/awesome-koreader | other | `f9bac1ab91cf998f543eebe5dc0806b2a6b56d02` |
| appstore.koplugin | https://github.com/omer-faruq/appstore.koplugin | GPL-3.0 | `2a9577b414fc9da63606784c71a7f9b6098df73d` |
| assistant.koplugin | https://github.com/omer-faruq/assistant.koplugin | GPL-3.0 | `6cdc5c817670b1e92696e5373081a828bbc72e53` |
| kogrim.koplugin | https://github.com/sam-don/kogrim.koplugin | none declared | `5c5ca6dd34ce0544af1aaa769b59d0c2df6363f3` |
| pluginmanager.koplugin | https://github.com/t2ym5u/pluginmanager.koplugin | GPL-3.0 | `7e228629e113f8bfcc624d440563a50e4f237a34` |
| LuaSec (as built by KOReader) | https://github.com/lunarmodules/luasec | MIT | `bf4770833c0f1b3a45f116f2f29168d67d0ce7a0` (v1.3.2-15) |

## QuickRSS (main architecture reference)
- Files: `quickrss.koplugin/main.lua`, `modules/data/parser.lua` (`_fetchRaw`, `NetworkMgr` gating),
  `modules/data/images.lua` (redirects, retries), `modules/data/cache.lua`/`config.lua` (`DataStorage`, `LuaSettings`).
- Learned: `WidgetContainer:extend{}` + `self.ui.menu:registerToMainMenu(self)` + `addToMainMenu`;
  `ssl.https` + `socketutil:set_timeout`; `NetworkMgr:isConnected()` / `runWhenOnline`; data under
  `DataStorage:getDataDir()/<plugin>`; blocking fetch model; install path on Kindle noted as
  `/mnt/us/extensions/koreader/plugins/` in its README (differs from the task text, so INSTALLATION.md says to confirm).
- Limitations observed: calls `https.request` without setting `verify`, so on KOReader builds before 2026-10-23
  it is unverified TLS. PwnReader does not copy this. Its custom DNS module was not adopted (not needed so far).

## KOReader
APIs verified present in source: `Menu:new/switchItemTable/onMenuSelect/onMenuHold`, `TextViewer` (`buttons_table`),
`ButtonDialog`, `ConfirmBox`, `InfoMessage`, `UIManager:show/close/forceRePaint/nextTick`,
`NetworkMgr:isConnected/runWhenOnline`, `ReaderUI:showReader/switchDocument`, `DataStorage:getDataDir`,
`socketutil:set_timeout/reset_timeout`, `json` (`pcall(JSON.decode, ...)`, null is a function),
`more_tools` menu hint (present in `filemanager_menu_order.lua`).
Notes: `Menu:onMenuSelect` calls `close_callback` after every choice, so PwnReader leaves it unset.
v0.2.0 additionally uses `InputDialog` (`getInputText`, `onShowKeyboard`, `input_type`, `description`),
`Menu` items with `select_enabled = false`, `mandatory` and `bold`, `Menu:switchItemTable(nil, items, n)`.
TLS: koreader-base commit `a85fba9e97` (2026-10-23) "luasec: improve default security" added default verification,
hostname checking and a certifi CA bundle at `data/ca-bundle.crt`. Latest tagged release seen: v2026.07.1
(2026-08-01), so stable releases may still lack it.

## NewsDownloader (EPUB generation)
- File: `plugins/newsdownloader.koplugin/epubdownloadbackend.lua`. EPUB layout (mimetype stored first,
  `META-INF/container.xml`, `OEBPS/content.opf`, `toc.ncx`, XHTML, CSS) was followed.
- Writer API changed: `ffi/zipwriter` (v2024.04, v2024.11) -> `ffi/archiver` (v2025.08+). PwnReader therefore ships
  its own minimal ZIP writer. Image download uses `httpasync`; adopting it for images is planned.

## h1grep (HackerOne integration)
- File: `h1grep.py`. Adapted: endpoint `https://hackerone.com/graphql`, `search(index: CompleteHacktivityReportIndex)`,
  `HacktivityDocument` fields, inline query (variables + filters crash the server), mandatory stable sort
  (`disclosed_at DESC`) because cursors are offsets, de-duplication of repeated rows, "undisclosed rows have no
  `report`", schema-drift detection, sanitising control characters. Re-implemented in Lua; no code copied.
  Apache-2.0 attribution is kept here. Not yet used: program/severity/CWE/bounty filters (v0.2.0).
- Limitations: undocumented API; `total_count` capped at 10000; program filtering requires
  `query_string` on `team_handle` (structured `team_id` filter was removed upstream).
- **Re-consulted for v0.2.0.** h1grep applies keyword/severity/CWE filters *client-side* after downloading pages.
  PwnReader instead found, by probing, that the search index evaluates them server-side through Lucene
  `query_string` (`severity_rating:(a OR b)`, `cwe:"..."`, `team_handle:"..."`, `total_awarded_amount:[a TO b]`,
  `disclosed_at:[..]`), which gives exact counts and avoids partial local results. Structured `terms`/`range`
  filters do NOT accept those fields (`TermsFilterInput`/`RangeInput` reject them), so `query_string` is the way.
  `disclosed:true` replaces `substate: resolved` (resolved-only hid e.g. 56 of 370 SSRF disclosures).
- Verified 2026-12-06 with `scripts/live_contract_check.py`: filters honoured, sort monotonic, no duplicate
  rows, empty search -> `total_count: 0`.
- **Paging window:** anonymous search serves 50 results per query (page 2 of 25 ends with `hasNextPage: false`;
  later offsets only return 10-row pages and are not followed). Reproduced with slow cadence, so not throttling.
- Live check 2026-12-06: anonymous POST returned HTTP 200 with data; per-report
  `GET /reports/<id>.json` returned full Markdown (`visibility: "full"`) with no auth and no rate-limit headers
  observed over ~10 requests (limits unknown; backoff implemented regardless).

## hackerone-reports / HackerOne-Disclosed-Reports
- hackerone-reports: Python scripts + `data.csv` (columns `program,title,link,upvotes,bounty,vuln_type`).
  Its `vuln_type` values (15,316 rows) were used as *candidate names* for `domain/taxonomy.lua`; each name was
  then verified against HackerOne's live index (66 kept). No file or data was copied; no license is declared. The
  11 category groups are PwnReader's own.
- HackerOne-Disclosed-Reports: the analysed checkout contains no files (single "Auto Update" commit, empty tree),
  so it cannot serve as an alternate source today. No license declared.

## Official HackerOne docs
`api.hackerone.com/hacker-resources/` was not re-read this session; the official Hacker API is
token-authenticated, so it cannot meet the "no accounts, on-device only" constraint. Revisit for an optional
authenticated mode.

## awesome-koreader
Used for discovery only (e.g. `appstore.koplugin`, `koreader/contrib`). Nothing integrated.

## Smart Code Reader references (analysed 2026-12-06)
- **KOReader `frontend/ui/widget/textviewer.lua`** (local clone `pwnreader-refs/koreader`): `text_type = "code"` selects the
  monospace face (`smallinfont`) and `buttons_table`, `title`, `text`, `width/height` are public fields; font size and
  search live in the viewer's own menu. Used by `ui/code_viewer.lua`. KOReader is AGPL-3.0; nothing was copied, only the API is used.
- **KOReader `frontend/ui/data/css_tweaks.lua`**: confirms `white-space` is a property the reader engine handles
  (`normal` is set by its tweaks); `pre-wrap` support is relied on from the approved v0.1.0 EPUBs. crengine's source is
  not in the local clones, so the new `border-left`/`font-weight` rules are unverified.
- **Highlight.js, Prism, Pygments**: used only as background for the "declared language first, then score patterns,
  say plain text when unsure" strategy. Their sources were **not cloned or read in this session** and no code or
  patterns were copied; the Lua heuristics are original and intentionally small.
- **QuickRSS / NewsDownloader**: no code-block handling to reuse (checked the EPUB path already in PwnReader).

## Native updater references (v0.3.0, analysed 2026-12-06)
GPL-3.0 and unlicensed projects were **studied only**; no code was copied (PwnReader is MIT).
- **assistant.koplugin** `core/updater.lua`: downloads a ZIP into a temp dir, extracts with `ffi/archiver`
  (`Archiver.Reader`), renames the live plugin to a backup path, renames the extracted folder into place, cleans with
  `FFIUtil.purgeDir`, then asks for a restart; update-check interval persisted in settings (48 h there; PwnReader: 24 h).
  Influence: stage outside the live folder, backup-then-rename, restart prompt. Differences: it fetches a branch
  archive from codeload with no integrity check; PwnReader uses release assets + SHA-256 + a manifest and its own STORE-only reader.
- **kogrim.koplugin** `lib/kogrim_update.lua`: normalises a repository into the `/releases/latest` API URL
  (GitHub and Gitea style) and prompts to restart after install. Influence: use `/releases/latest`; PwnReader fixes the
  repository in code instead of accepting user-supplied URLs.
- **appstore.koplugin** (`appstore_net_github.lua`, `appstore_install_helpers.lua`, `appstore_updates.lua`): GitHub API
  access, install into the plugins directory, handling of the `.koplugin` suffix. Influence: confirms that dropping
  folders into `plugins/` plus a restart is the install model.
- **pluginmanager.koplugin** `pathguard.lua`: a path guard whose header documents a real bug (substring `find` let
  `plugins-backup` pass as inside `plugins`) and rejects names with separators, `..`, leading dots or NUL; backups kept
  outside the plugins directory. Influence: `Archive.safeName`, strict prefix/segment checks, backups in the data dir.
- **KOReader `frontend/ui/otamanager.lua`**: `NetworkMgr` gating (`isConnected`, rerun when connected), `ConfirmBox`
  before installing, `InfoMessage` for progress/errors, `Trapper:wrap` for long work. Influence: confirmation + error UI.
  `UIManager:restartKOReader()` (quit code 85) and `Device:canRestart()` verified in source.
- **KOReader `frontend/pluginloader.lua`**: only directories whose name ends in `.koplugin` are loaded, and the plugin
  folder is available as `plugin.path` (used for `self.path`). This is why `pwnreader.koplugin.new/.old` are inert.
- **GitHub REST docs** (releases, assets, `digest` field): used for `releases/latest`, `releases?per_page`, asset
  `browser_download_url`/`size`/`state`/`digest`. Limits: 60 unauthenticated requests/hour/IP; 403/429 handled.
- Not verified in source: `lfs.symlinkattributes` in KOReader's lfs (guarded at runtime).
