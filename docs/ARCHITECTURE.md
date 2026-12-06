# Architecture

## Layout
```
pwnreader.koplugin/
  _meta.lua  main.lua                 KOReader entry points (menu registration)
  pwnreader/
    config.lua                        constants (version, hosts, limits)
    app.lua                           composition root (device only)
    core/    errors json http transport storage zip
    domain/  report                   normalized model
    providers/ provider hackerone
    services/  report_service library_service
    exporters/ markdown html epub
    ui/      common reports report_details library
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
| Statuses read/favorite are not part of v0.1.0 | Belong to the personal-library milestone; not shown in UI until real. |

## Security controls (implemented)
https only; host allowlist incl. redirects; no userinfo/odd ports in URLs; response size caps (2 MB list,
8 MB report); timeouts; bounded retries with exponential backoff; 429/503 `Retry-After` capped at 30 s;
numeric report-id validation; strict GraphQL cursor charset (no query injection); JSON validated before use,
unknown severities dropped, control characters stripped; HTML escaped, only http(s) hrefs; atomic writes;
path traversal checks; signed attachment URLs never stored.

## Known risks
- Undocumented HackerOne endpoints can change or add bot protection (a challenge page is reported as
  `invalid_response`, never crashes).
- Hostname check uses LuaSec `cert:extensions()/subject()`; it fails closed if absent but is untested on device.
