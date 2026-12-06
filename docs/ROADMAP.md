# Roadmap

Status legend: done / partial / todo. Only what is marked **done** exists in code.

## v0.1.0 Core MVP: APPROVED
Installed, tested and approved by the project owner on a physical Kindle (details of the device were not recorded).

| Item | Status |
|---|---|
| Repo structure, docs, references | done |
| Plugin recognised by KOReader, menu entry | done (approved on Kindle) |
| HTTPS client, real HackerOne integration | done (approved on Kindle) |
| Listing, pagination, details | done |
| Download as EPUB, offline reading | done (approved on Kindle) |
| ZIP package | done (`scripts/package.py`) |
| Image download into EPUB | todo (moved to v0.1.x; needs size/budget limits) |
| Public comments | blocked: not exposed by the anonymous `.json` endpoint |

## v0.2.0 Report Explorer: approved on a physical Kindle

| Item | Source support (verified live 2026-12-06) | Status |
|---|---|---|
| Keyword search | server-side (`query_string` full text) | done |
| Severity filter | server-side (`severity_rating`) | done |
| CWE / weakness filter | server-side (`cwe`, by name; no numeric ids exposed) | done |
| Category filter | PwnReader taxonomy -> server-side `cwe` set | done |
| Program filter | server-side (`team_handle`), handle verified via `team(handle:)` | done |
| Reward filter | server-side range (`total_awarded_amount`) | done |
| Year filter (extra) | server-side range (`disclosed_at`) | done |
| Sort by reward / date | server-side `sort` | done |
| Combined filters | AND between filters, OR within | done |
| Pagination for e-ink | 25 per request; served window is 50 results per query | done, see limits |
| Errors / empty results | explicit messages, never a fake "complete" list | done |

Nothing is filtered locally, so no partial local result can masquerade as the whole base.
Limits: public search serves the first 50 results per query; `total_count` saturates at 10,000.

## v0.3.0 Personal Library + Native Updater: approved on a physical Kindle (manual install); OTA update v0.3.0 -> v0.3.1-rc.1 approved on the Kindle; UI rollback still to be reported
Status vocabulary: *implemented* / *tested (automated; no KOReader emulator available)* / *approved on a physical Kindle*.
| Item | Implemented | Automated tests | Kindle |
|---|---|---|---|
| Native updater (check, download, SHA-256, validate, backup, install, rollback) | yes | yes | not yet |
| `release-manifest.json` in the pipeline | yes | yes (tooling) | n/a |
| Favorites | yes | yes | not yet |
| Reading history, read dates, simple stats | yes | yes | not yet |
| Downloaded count/size shown | yes | yes | not yet |
| Data schema versioning + migration scaffold | yes | yes | n/a |
| Storage quotas, KOReader annotation integration, detailed statistics | **no** | - | - |

First OTA test (after approving a manual install of 0.3.0): see `docs/TESTING.md` ("OTA test procedure"); it needs an
owner-authorised pre-release such as `v0.3.1-rc.1`.

## v0.3.1 Minimalist Security Library interface
- `v0.3.1-rc.1`: OTA proof of concept (documentation-only change), approved on the Kindle.
- `v0.3.1-rc.2`: Discover / Library / Updates / Settings screens with fixed bottom navigation, new report list,
  preferences. Implemented and tested automatically (layout checked against the approved mockups); **awaiting the
  owner's test on the Kindle** (installed through the native updater from rc.1).
- `v0.3.1-rc.3`: colour fix + direct Search; approved on the Kindle by the owner.
- `v0.3.1`: official release (same code as rc.3); tag only with the owner's explicit go-ahead.

## v0.3.2 Smart Code Reader (branch `feature/smart-code-reader`, not released)
| Item | Status |
|---|---|
| Fenced code block extraction, original text preserved | done (automated tests) |
| Local language detection (declared language first, conservative heuristics) | done (automated tests) |
| EPUB: language label + `pre.code` class | done; rendered and fixed in the KOReader emulator; **not verified on a Kindle** |
| Code Viewer on native `TextViewer` (numbers, marked wrapping, JSON/HTTP formatting, Original/Formatted, Prev/Next, export) | done; run in the emulator on real reports |
| Settings: Code & Technical Content | done |
| Offline originals (`<id>.code.json`) | done; older downloads are recovered from their EPUB (emulator-verified) |
| Indented Markdown code blocks, XML/HTML re-indent, opt-in monochrome emphasis | done (automated tests); emphasis checked in the emulator (thin font, so off by default) |
| Landscape, horizontal scroll, code font family | not implemented: needs a custom widget; see `docs/SMART_CODE_READER.md` |
| Real screenshots, emulator run, Kindle approval | **pending** (no emulator available) |

## v0.4.0 Multi-provider
Provider interface already exists (`providers/provider.lua`). Candidates: GitHub Security Advisories,
Project Zero, PortSwigger Research, RSS feeds, Bugcrowd (access terms must be checked first).

## v0.5.0 Study Mode
Collections, notes, review marks, flashcards, exports.

## v0.6.0 Release signing
The updater itself moved into v0.3.0. This version adds signature verification for releases (a checksum only proves integrity), minimum-KOReader checks and resumable downloads.

## v1.0.0 Public release
Stable UI, i18n (pt_BR), memory/battery tuning, physical-device test matrix, GitHub Releases, update check.
