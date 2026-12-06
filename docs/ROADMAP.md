# Roadmap

Status legend: done / partial / todo. Only what is marked **done** exists in code.

## v0.1.0 Core MVP: APPROVED
Installed, tested and approved by the project owner on a physical Kindle (details of the device were not recorded).

| Item | Status |
|---|---|
| Repo structure, docs, references | done |
| Plugin recognised by KOReader, menu entry | done (device check pending) |
| HTTPS client, real HackerOne integration | done (device check pending) |
| Listing, pagination, details | done |
| Download as EPUB, offline reading | done (device check pending) |
| ZIP package | done (`scripts/package.py`) |
| Image download into EPUB | todo (moved to v0.1.x; needs size/budget limits) |
| Public comments | blocked: not exposed by the anonymous `.json` endpoint |

## v0.2.0 Report Explorer: implemented, awaiting Kindle approval
Do not start v0.3.0 before the owner approves v0.2.0 on the physical device.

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

## v0.3.0 Personal Library
Favorites, reading history, storage quota, KOReader annotation integration, statistics.

## v0.4.0 Multi-provider
Provider interface already exists (`providers/provider.lua`). Candidates: GitHub Security Advisories,
Project Zero, PortSwigger Research, RSS feeds, Bugcrowd (access terms must be checked first).

## v0.5.0 Study Mode
Collections, notes, review marks, flashcards, exports.

## v0.6.0 Native Updater
In-KOReader update from GitHub Releases (version compare, notes, SHA-256, backup, confirmation, rollback). See `docs/RELEASING.md`. Not started.

## v1.0.0 Public release
Stable UI, i18n (pt_BR), memory/battery tuning, physical-device test matrix, GitHub Releases, update check.
