# Changelog

All notable changes are documented here. Format: [Keep a Changelog](https://keepachangelog.com/),
versioning: [SemVer](https://semver.org/).

## [Unreleased]

## [0.3.1-rc.1] - 2026-12-06 (pre-release for the on-device update test)

### Changed
- No functional changes. Published only to exercise Software Update on a Kindle (v0.3.0 -> v0.3.1-rc.1).

### Validation
- The owner downloaded and installed it on a physical Kindle through Settings > Software Update, without USB, and
  reported that everything worked as before. This validates check, download, verification, install and restart.
  Restore previous version was not reported as tested. No device model, firmware or KOReader version was recorded.
  (The tag's own CHANGELOG predates this result and still says "not validated"; published releases are not edited.)

## [0.3.0] - 2026-12-06 (Personal Library + Native Updater)

### Added
- **Native updater** (PwnReader > Settings > Software Update): checks this project's GitHub Releases, shows
  installed/latest version, last check, status, download size and release notes; downloads the official ZIP,
  `.sha256` and `release-manifest.json`; verifies SHA-256 (checksum file, manifest and GitHub's recorded digest must
  agree); validates the package before extracting; backs up the installed version; installs only after confirmation;
  asks for a KOReader restart; **Restore previous version**. SemVer comparison, optional pre-releases, optional
  once-a-day startup check (off by default, never turns Wi-Fi on). No server of our own.
- Updater security: fixed repository and exact host allowlist, only the expected asset names/URLs, download and
  unpacked size limits, ZIP Slip / absolute path / symlink / duplicate / unexpected-file rejection, STORE-only
  reader, no code from a package is ever loaded or run, transactional swap with automatic restore.
  See `docs/OTA_UPDATES.md`.
- `release-manifest.json` published with each release (version, zip, sha256, size, data schema); CI validates that the
  ZIP, checksum and manifest agree. ZIPs are now stored uncompressed.
- **Personal Library**: Favorites (also for reports not downloaded), Reading History with open counts and
  "mark as read" dates, simple statistics, download count/size in the Downloaded Reports title. Stored in
  `personal.json` in the data directory.
- Versioned local data schema (`schema.json`) with backup-before-migration; a newer schema than the code
  understands is refused.
- CI workflow (syntax, luacheck, unit/integration/regression tests, tooling tests, structure and security checks,
  build) and a tag-triggered release workflow (annotated SemVer tag validation, quality gate, reproducible ZIP,
  SHA-256, CHANGELOG-derived notes, GitHub Release; pre-releases supported). Actions pinned by SHA, least privilege.
- `scripts/build-release.sh`, `scripts/bump-version.sh`, `scripts/release_tools.py`; `docs/RELEASING.md`.

### Changed
- Plugin version has a single source (`config.lua`); `_meta.lua` carries a checked copy; user agent is derived.
- Settings submenu added (Software Update, check on startup, include pre-releases, keep previous backup).
- Rate-limit messages name the service that limited the request.

### Security
- Updater treats a package as untrusted data. A checksum published next to the ZIP proves integrity, **not** who
  published it; signed releases are a future step.

### Validation
- Installed, tested and approved on a physical Kindle by the project owner (manual install; no device model, firmware
  or KOReader version was recorded). The OTA update path itself is validated separately with a pre-release.

### Not included in 0.3.0
- Storage quotas, KOReader annotation integration and detailed reading statistics from the original Personal
  Library plan are not implemented yet (see `docs/ROADMAP.md`).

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
