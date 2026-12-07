# Changelog

All notable changes are documented here. Format: [Keep a Changelog](https://keepachangelog.com/),
versioning: [SemVer](https://semver.org/).

## [Unreleased]

## [0.3.2-rc.2] - 2026-12-06 (Smart Code Reader fixes, pre-release)

Second pre-release of the Smart Code Reader, with the fixes found while testing 0.3.2-rc.1 on the Kindle.
Installable from 0.3.2-rc.1 through the native updater (Include pre-releases). Unit-tested and, where noted, verified in
the emulator; NOT yet tested on a physical Kindle.

### Fixed
- Code with location references: `file:line:column` (compiler/ripgrep style), the `file:line:` separator of `grep -n`
  and references that are only `file:line` (no code after them) are tidied into a `LINE[:COL]` column under a file
  header. Host:port text and `file:41code` are not taken for references. Unit-tested only.
- A bare sequence of removed (`-`) and added (`+`) lines is recognised as a commit's change (Diff) even without git
  headers; both signs are required, so dash lists, shell xtrace and option lists are unaffected. Unit-tested only.
- Git diffs: `diff`/`patch` blocks (declared, or detected from git/hunk/file headers) get their own language ("Diff"),
  keep the `+`/`-` signs and show them on wrapped continuation rows too; optional bold/italic emphasis for added/removed
  lines. Offline copies saved by an older version are classified again when opened (a declared `diff` used to end up as
  "TypeScript"); their text is untouched. Verified in the emulator on report 4084889.
- Blocks that start with notes or comments before the payload ("Response:", "# output", "Note: ...") are now recognised:
  the payload (JSON/HTTP/XML) decides the language and is formatted, the notes are kept as they are. Unit-tested only.

## [0.3.2-rc.1] - 2026-12-06 (Smart Code Reader, pre-release)

Pre-release for testing the Smart Code Reader through the native updater (Include pre-releases). It contains only the
Smart Code Reader work on top of 0.3.1; the multi-provider work is a separate branch and is not part of it.

### Added
- Smart Code Reader (branch `feature/smart-code-reader`): fenced code blocks are detected with a local language
  detector, labelled in new EPUBs (`PYTHON · 4 lines`), and can be opened one by one in a Code Viewer
  (report details -> Code blocks) with numbered lines, marked visual wrapping, JSON/HTTP-body re-indenting,
  Original/Formatted switch, block navigation and export of the original. Originals are kept offline in
  `<id>.code.json`. Settings: PwnReader > Settings > Code & Technical Content. See `docs/SMART_CODE_READER.md`.
- Indented (4-space/tab) Markdown code blocks, detected conservatively (never inside paragraphs or lists).
- Display-only XML/HTML re-indent (only whitespace between tags changes; gives up on odd input).
- Optional monochrome emphasis (bold keywords, grey italic comments) through TextViewer's HTML mode; off by default.
- Reports downloaded before this feature: their code blocks are recovered from the saved EPUB the first time they are
  opened (marked "recovered"); nothing is removed or re-downloaded.
- Developer tooling: `scripts/setup-dev.sh`, `install-local.sh`, `run-emulator.sh`, `test.sh` (KOReader emulator
  at 600x800 on Linux/WSL2), plus screenshots in `docs/screenshots/smart-code-reader/`.
- `docs/DESIGN_SYSTEM.md`.

### Added (reader)
- "Back to report list" while reading a PwnReader report: reader menu (Tools > More tools > PwnReader > Back to report
  list) and a gesture/shortcut action "PwnReader: back to report list" (Settings > Taps and gestures > Reader, KOReader
  `Dispatcher`). It closes the report and brings the PwnReader screen back (the same one the report was opened from, or
  a fresh Discover). Disabled outside PwnReader reports. Verified in the emulator.

### Fixed
- Coming back from a report: closing a report opened from the PwnReader screen returns to the same tab, filters, loaded
  rows and page (no new request). Before, the screen stayed closed and the user had to reopen PwnReader. Verified in the emulator.
- `file:line` code listings (grep -n style, e.g. report 4084889) looked unindented because the location prefix shifted
  every line by a different amount. The Code Viewer now shows the source line numbers in a column, the file name as a
  header and the real relative indentation (display only; Original shows the text as saved; switch in Settings).
- Code in new EPUBs was hyphenated by the reader engine and the language label could be orphaned at a page end
  (found by running the real engine).
- The Code Viewer's wrapping width is measured from the real monospace face with a safety margin, so TextViewer never
  re-wraps a line without a marker.

### Validation
- Implemented; 278 automated Lua tests pass. Run in the KOReader 2026.07.1 emulator (Linux, 600x800) on real
  HackerOne reports (Code Viewer, EPUB rendering, export, offline originals, old-download recovery).
  NOT tested on a physical Kindle. The native updater (unchanged) updated v0.3.1 -> this version in the automated
  end-to-end check (`scripts/e2e_update_check.py`), not yet on a device.

### Known limits
- No landscape mode, horizontal scrolling or code font choice (TextViewer does not offer them). Emphasis is off by default.
- Downloads made before this version are recovered from their EPUB on first use (marked "recovered").

## [0.3.1] - 2026-12-06 (Minimalist Security Library interface)

Official release of the interface introduced in the 0.3.1 pre-releases. Code identical to 0.3.1-rc.3 apart from the version.

### Added
- Minimalist Security Library interface: Discover, Library, Updates and Settings with fixed bottom navigation
  (PwnReader > Open PwnReader), layout verified against the approved mockups in `docs/design/`.
- Discover: real HackerOne feed with status chips (local filter on loaded reports), direct Search, Filters, paging by
  tap or swipe. Library: counts, report in progress with reading progress, shortcuts. Settings: list density, reading
  date/progress, automatic mark as read, storage, providers, startup check.
- Preferences stored in `preferences.json` in the data directory.

### Fixed
- Colours rendered inverted on the Kindle; the interface now uses KOReader's named grays.

### Validation
- Native updater path (v0.3.0 -> rc.1 -> rc.2 -> rc.3) used on a physical Kindle by the owner; the interface was
  approved on the Kindle by the owner. "Restore previous version" has not been reported as tested.
- No device model, firmware or KOReader version was recorded.

## [0.3.1-rc.3] - 2026-12-06 (pre-release: fixes the inverted colours of rc.2)

### Added
- Discover has a direct **Search** button next to Filters: one prompt, then the server-side search runs (other filters
  are kept; an empty query clears it) and the active query is shown in the title. Before, searching meant
  Filters > Keywords > OK > "Apply and search".

### Fixed
- The new interface appeared in "dark mode" (inverted) on the Kindle although KOReader's night mode was off. Cause:
  colours were drawn with `Blitbuffer.gray(luminance)`, whose scale is inverted (0 = white). They now use KOReader's
  named gray constants (white page, black ink), so KOReader's own night mode also works as expected.
- Shorthand design colours such as `#ccc`, `#aaa` and `#222` were mapped to black; they are now expanded correctly.

### Validation
- Automated: 237 Lua tests, including a regression test that fails if `Blitbuffer.gray` is used again.
- Installed through the native updater (from rc.2) and approved on a physical Kindle by the owner: "ficou muito bom".
  No device model, firmware or KOReader version was recorded.

## [0.3.1-rc.2] - 2026-12-06 (pre-release: Minimalist Security Library interface)

### Added
- **Minimalist Security Library interface**, a full-screen native KOReader widget with fixed bottom navigation
  (Discover, Library, Updates, Settings), opened from the PwnReader menu ("Open PwnReader"). Layout follows the
  approved 600 x 800 mockups (kept in `docs/design/`); a test compares every text, rule, box and bar of the four
  screens against those mockups.
- **Discover:** the real HackerOne feed/search as a paged list (5 rows per page, 7 in compact density) with severity,
  bounty, program, and read status (unread / reading / read + date); status chips (All, Unread, Reading, Read) filter
  the reports already loaded (marked "local filter"); swipe left/right or tap the pager; "Filters" opens the existing
  server-side filter editor (keywords, severity, CWE/category, program, bounty, sort, year).
- **Library:** read / favorites / offline counts, the report in progress with its reading progress (from KOReader's own
  saved position), and shortcuts to Favorites, Offline Library and Reading History.
- **Updates:** the native updater in the new look (check, download, install, release notes, restore previous version,
  include pre-releases, keep previous version backup). The updater logic is unchanged.
- **Settings:** list density (comfortable / compact), show reading date, show reading progress, automatically mark as
  read (at the end of a downloaded report), offline storage, report providers, check updates on startup. Preferences
  live in `preferences.json` in the data directory (not in the plugin folder).
- Dev tools: `scripts/render_preview.py` (SVG of the plugin's own layout, not a device screenshot).

### Changed
- The PwnReader menu keeps every previous entry; "Open PwnReader" is added at the top.
- The updater UI actions are shared between the old dialog and the new Updates tab (no behaviour change).

### Fixed
- Test JSON helper no longer turns `false` into `null` (test-only).

### Validation
- Owner installed it on a Kindle through the native updater and reported the interface rendered inverted ("dark mode")
  and looked bad; fixed in 0.3.1-rc.3. No other findings were reported.
- Automated: 236 Lua tests (layout fidelity against the mockups, shell navigation with stubbed widgets, preferences,
  and all earlier regression tests), tooling tests, and an end-to-end update from the real v0.3.1-rc.1 tree.
- Not validated inside KOReader or on a Kindle: no emulator was available; the drawing code (`ui/canvas.lua`) has only
  been exercised with stubbed widgets. Awaiting the owner's visual and functional test on the Kindle.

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
