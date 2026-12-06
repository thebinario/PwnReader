# Changelog

All notable changes are documented here. Format: [Keep a Changelog](https://keepachangelog.com/),
versioning: [SemVer](https://semver.org/).

## [Unreleased]

### Added
- CI workflow (syntax, luacheck, unit/integration/regression tests, tooling tests, structure and security checks,
  build) and a tag-triggered release workflow (annotated SemVer tag validation, quality gate, reproducible ZIP,
  SHA-256, CHANGELOG-derived notes, GitHub Release; pre-releases supported). Actions pinned by SHA, least privilege.
- `scripts/build-release.sh`, `scripts/bump-version.sh`, `scripts/release_tools.py` and tests for them.
- `docs/RELEASING.md` (process, rollback, recovery, future native updater plan).

### Changed
- Plugin version has a single source (`config.lua`); `_meta.lua` carries a checked copy; user agent is derived.
- `scripts/package.py` now delegates to the release tooling and also writes the `.sha256`.

## [0.2.0] - 2026-12-06 (Report Explorer)

### Added
- **Search Reports**: keyword search over all publicly disclosed HackerOne reports (all words must match).
- **Filter editor** (tap the first row of any results list): keywords, severity, vulnerability category,
  weakness (CWE) selection, program, reward range, disclosure year and sort order. Different filters are
  AND-ed, several choices inside one filter are OR-ed.
- **Vulnerability Types**, **Top Bounties** and **Reports by Program** menu entries (program handles are
  verified against HackerOne before use).
- Sorting by newest, oldest or highest bounty.
- Honest result accounting: exact result counts, "10,000+" when HackerOne's count saturates, and an explicit
  note when HackerOne's public search stops paging after 50 results.
- `domain/query.lua` (validated search spec -> Lucene query), `domain/taxonomy.lua` (66 weakness names verified
  against the live index, grouped in 11 categories), `ui/results.lua`, `ui/filters.lua`, `ui/picker.lua`.
- `scripts/live_contract_check.py`: sends plugin-built queries to HackerOne and verifies each filter and the sort.
- 39 new automated tests (134 total), including a keyword/GraphQL injection fuzz test.

### Changed
- All filters and sorting are evaluated by HackerOne's search index (server-side), so counts describe the whole
  public base, not just downloaded rows.
- **Scope:** Latest Reports and every search now cover *all publicly disclosed* reports (`disclosed:true`).
  v0.1.0 used `substate: resolved`, which hid informative/duplicate/not-applicable disclosures.
- Page size 25. Release asset is now named `PwnReader-v<version>.zip`.
- `ui/reports.lua` was generalised and renamed `ui/results.lua`.

### Validation
- Installed, tested and approved on a physical Kindle by the project owner. No device model, firmware or
  KOReader version was recorded.

### Notes
- HackerOne's anonymous search serves at most the first 50 results of a query and signals the end with
  `hasNextPage: false`. PwnReader honours that signal and tells the user; use filters (e.g. year, program,
  severity) to reach other results.
- HackerOne exposes weakness *names* (CWE classes), not numeric CWE ids, so the CWE filter matches by name.

## [0.1.0] - 2026-12-06 (MVP; installed, tested and approved on a physical Kindle by the project owner)

### Added
- KOReader plugin skeleton and **PwnReader** menu entry (Latest Reports, Downloaded Reports, About).
- HTTPS client with host allowlist, redirect validation, retry with exponential backoff, HTTP 429
  `Retry-After` handling and response size limits.
- Device transport that enforces TLS peer verification and hostname checking itself, failing closed when no
  CA bundle is found.
- HackerOne provider: Hacktivity listing via public GraphQL search with cursor pagination; full report
  Markdown via `/reports/<id>.json`.
- Normalized report model (absent fields stay absent).
- Markdown to sanitized XHTML converter (raw HTML escaped, only http/https links, images become links).
- EPUB export with an internal ZIP writer; atomic file writes; offline library index with corruption recovery.
- Report list (paginated), details dialog, download/open/remove, offline library UI.
- Test suite (95 tests) with fixtures derived from real HackerOne responses; packaging script; CI workflow.
