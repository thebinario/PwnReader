# Changelog

All notable changes are documented here. Format: [Keep a Changelog](https://keepachangelog.com/),
versioning: [SemVer](https://semver.org/).

## [Unreleased]

## [0.1.0] - 2026-12-06 (MVP, pending physical-device validation)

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
