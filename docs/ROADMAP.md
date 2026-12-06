# Roadmap

Status legend: done / partial / todo. Only what is marked **done** exists in code.

## v0.1.0 Core MVP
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

## v0.2.0 Report Explorer
Search, filters (severity, CWE/weakness, program), sort by bounty/date. The Hacktivity search index
supports `query_string` and `sort`, which h1grep already exploits; server-side vs client-side filtering
must be decided with real page-size/latency measurements on the device.

## v0.3.0 Personal Library
Favorites, reading history, storage quota, KOReader annotation integration, statistics.

## v0.4.0 Multi-provider
Provider interface already exists (`providers/provider.lua`). Candidates: GitHub Security Advisories,
Project Zero, PortSwigger Research, RSS feeds, Bugcrowd (access terms must be checked first).

## v0.5.0 Study Mode
Collections, notes, review marks, flashcards, exports.

## v1.0.0 Public release
Stable UI, i18n (pt_BR), memory/battery tuning, physical-device test matrix, GitHub Releases, update check.
