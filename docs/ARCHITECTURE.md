# Architecture

## Layout
```
pwnreader.koplugin/
  _meta.lua  main.lua                 KOReader entry points (menu registration)
  pwnreader/
    config.lua                        constants (version, hosts, limits)
    app.lua                           composition root (device only)
    core/    errors json http transport storage zip
    domain/  report query taxonomy     normalized model, validated search spec, weakness taxonomy
    providers/ provider hackerone
    services/  report_service library_service
    exporters/ markdown html epub
    ui/      common picker filters results report_details library
tests/{unit,integration,fixtures,helpers}
```
Deviation from the initial sketch: everything except `main.lua`/`_meta.lua` is under a `pwnreader/` namespace,
because KOReader adds every plugin directory to the shared `package.path` and generic names such as
`core/http` or `config` would collide with other plugins. `search_service`, `download_service`, the
`categories/favorites/search/settings` screens and `vulnerability.lua` are not created yet, to avoid dead abstractions.

## Layers and dependency rule
`ui` -> `services` -> `providers` -> `core/http` -> (injected) `transport`. `domain` and `exporters` are pure.
Only `core/transport`, `app` and `ui/*` import KOReader modules. This is what makes the rest testable off-device.

## Data flow
1. **List**: `ReportService:latest(cursor)` -> `HackerOne:getLatestReports` -> POST `hackerone.com/graphql`
   (inline `search(index: CompleteHacktivityReportIndex ...)`, sorted by `disclosed_at DESC`, cursor pagination).
   Rows without a `report` (undisclosed) are dropped; duplicates removed.
2. **Details**: GET `hackerone.com/reports/<id>.json` -> `Report.fromReportJson` (Markdown body in
   `vulnerability_information`, only if `visibility == "full"`).
3. **Download**: Markdown -> sanitized XHTML -> EPUB (own ZIP writer) -> atomic write `<datadir>/pwnreader/<id>.epub`
   -> `index.json` updated atomically.
4. **Read**: `ReaderUI:showReader(path)` (or `switchDocument` inside a reader).

## Report Explorer (v0.2.0)
`ui/results` (list) -> `ui/filters` (editor) -> `ReportService:search(spec, cursor)` -> `HackerOne:searchReports`
-> `domain/query.toLucene(spec)` -> one GraphQL request. No filtering or sorting happens on the device.
`domain/query` is the only place that turns user input into query text: keywords are split into words and each
word is sent as a quoted phrase with quotes/backslashes removed, severities/weaknesses/categories are whitelisted,
program handles match `[a-z0-9._-]`, numbers are bounded integers. A fuzz test asserts the output grammar.

## Native updater and Personal Library (v0.3.0)
```
ui/update ─> app.updater() ─> services/update_service  ─> providers/github ─> core/http (exact hosts) ─> transport
                          └─> services/installer_service ─> services/backup_service ─> core/fs
core/semver, core/sha256, core/archive (STORE-only ZIP reader), core/fs (device lfs + tree helpers) are pure.
services/update_state: settings + install state JSON in the data dir (via fs, so tests use an in-memory fs).
services/personal_service: favorites + history (personal.json). services/migration_service: schema.json.
```
- Code folder is replaced by two same-directory renames (`.new`, `.old`); data, staging and backups live in the data dir.
- `release-manifest.json` is the contract between `scripts/release_tools.py` and `update_service` (see OTA_UPDATES.md).
- The device-only pieces are `core/fs.device()`, `app.updater()`/`startup()`, `ui/update`, `ui/personal`, `main.lua`;
  everything else is exercised off-device with an in-memory filesystem and a fake GitHub.

## Decisions
| Decision | Reason |
|---|---|
| Public GraphQL search + `/reports/<id>.json`, no auth | Only anonymous route found that yields full report Markdown; verified live 2026-12-06. Official Hacker API needs a token and is scoped to the user's own data (not re-verified in depth). |
| Own TLS verification in `transport.lua` | KOReader only enabled LuaSec verification by default on 2026-10-23 (koreader-base `a85fba9e97`); earlier builds use `verify="none"`. We fail closed if no CA bundle. |
| Own ZIP (STORE) writer | `ffi/zipwriter` (<= v2024.11) was replaced by `ffi/archiver` (>= v2025.08); a private writer is version-independent and testable. Text only, so no compression is acceptable. |
| Markdown subset converter that escapes all raw HTML | Reports are untrusted; escaping is simpler to prove safe than filtering. |
| Images become links in v0.1.0 | Needs per-image size limits and an e-ink budget; deferred. |
| Blocking requests with timeouts and a "Loading" message | Same model as QuickRSS; keeps code small. Not cancellable (known limitation). |
| Index stored as JSON with atomic writes; paths derived from numeric id | Corruption keeps a `.corrupt` copy; forged index entries cannot cause path traversal. |
| Filters via Lucene `query_string`, evaluated by HackerOne | Exact counts, correct ordering, no partial local filtering; verified live (docs/REFERENCES.md). |
| `disclosed:true` scope instead of `substate: resolved` | Covers every public disclosure; v0.1.0 hid informative/duplicate/N-A ones. Changes what "Latest Reports" lists. |
| Honour `hasNextPage` (50-result public window) and say so | Following cursors the server marks as final would exploit a quirk of an undocumented API; instead the UI states the limit and offers narrowing filters (incl. year). |
| Static, verified taxonomy | HackerOne has no endpoint to list weaknesses; names were verified live, unknown names are rejected (also an injection barrier). May go stale: an unknown name just yields an empty result. |
| UI modules required lazily from `main.lua` | Keeps KOReader start-up cost and failure surface at v0.1.0 level. |
| Statuses read/favorite are not part of v0.1.0 | Belong to the personal-library milestone; not shown in UI until real. |

## Security controls (implemented)
https only; host allowlist incl. redirects; no userinfo/odd ports in URLs; response size caps (2 MB list,
8 MB report); timeouts; bounded retries with exponential backoff; 429/503 `Retry-After` capped at 30 s;
numeric report-id validation; strict GraphQL cursor charset (no query injection); JSON validated before use,
unknown severities dropped, control characters stripped; HTML escaped, only http(s) hrefs; atomic writes;
path traversal checks; signed attachment URLs never stored.

## Performance and memory (v0.2.0 review)
At most 50 report rows (about 300 bytes each) are held per results screen; each screen costs 1-2 requests
of at most 2 MB, with timeouts and size limits; filter pickers are static in-memory lists (66 + 11 + 5 rows).
The list is rebuilt with `switchItemTable` only when data or selection changes (no polling, no animation).
Not measured on a device (see docs/TESTING.md).

## Known risks
- Undocumented HackerOne endpoints can change or add bot protection (a challenge page is reported as
  `invalid_response`, never crashes).
- Hostname check uses LuaSec `cert:extensions()/subject()`; it fails closed if absent but is untested on device.

## Interface: Minimalist Security Library (v0.3.1-rc.2)
Smart Code Reader (v0.3.2 branch): `domain/{code_blocks,language_detector,code_format}.lua` (pure) ->
`services/code_block_service.lua` (originals sidecar, view text, export) -> `ui/code_viewer.lua` (native TextViewer),
reached from `ui/report_details.lua`; `exporters/markdown.lua` adds labels when `smart_code` is on. See `docs/SMART_CODE_READER.md`.

`ui/shell.lua` (controller) -> `ui/screens/{discover,mylibrary,updates,settings}.lua` (pure builders) -> `ui/layout.lua`
(primitives in 600 x 800 design space) -> `ui/canvas.lua` (one native KOReader `InputContainer` that paints the display
list with `Blitbuffer` and `TextWidget`, scales by the real screen size, maps taps to zones, handles swipes and the Back key).
- Screens use REAL data only: HackerOne search (existing service), `personal_service` (history/favorites), the library
  index, `update_state`, KOReader's own `percent_finished` (read via `DocSettings`, best effort).
- Preferences: `services/preferences_service.lua` -> `preferences.json` in the data directory.
- Status chips filter only the loaded reports and say "local filter"; counts and server filters are unchanged.
- Reused unchanged: filter editor, report details, offline/favorites/history lists, release notes viewer, updater services.
- A book opening closes the shell (`Common.before_book` hook) so no widget stays under the reader.
- KOReader APIs confirmed in source: `Blitbuffer.gray`, `bb:paintRect/paintBorder/paintRoundedRect`, `TextWidget`
  (`getBaseline`, `max_width`), `Font:getFace`, `Screen:scaleBySize`, `InputContainer` gestures, `UIManager:setDirty`,
  the `EndOfBook` event, `Device:hasKeys`, `powerd:getCapacity`.
- Deviations from the mockups (documented): a "Close" control in the header, "Filters" on the Discover title row,
  a result count and "local filter" note beside the pager, unread marker drawn as a circle instead of the "●" glyph,
  pager/chevron spacing uses ASCII spaces, Updates adds the two updater toggles, row values shown before the chevrons,
  no letter-spacing on the tagline (TextWidget has none).
