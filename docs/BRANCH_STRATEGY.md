# Branch strategy and delivery state

`main` always equals the last approved state (today: v0.3.1, tag `v0.3.1`, approved on a physical Kindle). Feature work
lives in branches that are pushed for review and **never merged or tagged without the owner's approval**. Releases are
tags only (`docs/RELEASING.md`); pre-releases need explicit authorisation as well.

Legend: **implemented** = code exists; **auto-tested** = automated suite green; **CI** = GitHub Actions on the branch;
**Kindle** = approved by the owner on a physical device.

| Branch | Base | Content | Implemented | Auto-tested | CI | Kindle | PR |
|---|---|---|---|---|---|---|---|
| `main` | - | v0.1.0 .. v0.3.1 (explorer, library, native updater, new interface) | yes | yes | green | approved | - |
| `feature/smart-code-reader` | `main` | Smart Code Reader (`docs/SMART_CODE_READER.md`) | yes | yes (278 Lua, 39 tooling) + emulator run | see PR | pending | draft #1 |
| `feature/multi-provider` | `main` | v0.4.0 groundwork: RSS/Atom parser, HTML->Markdown, GHSA + feed providers, source service, report-id scheme. **Not wired into the UI (no Settings entry, no source filter in Discover).** | partial | yes for what exists (269 Lua: parsers, providers, source service) | green | pending | draft #2 |

## Planned, not started (no empty branches are created)
`feature/study-mode` (v0.5.0) -> `feature/reading-analytics` (v0.6.0) -> `feature/advanced-library` (v0.7.0) ->
`feature/localization` (v0.8.0) -> `feature/performance-hardening` (v0.9.0) -> `release/v1.0.0`.
Each depends on the previous being integrated; they are stacked only when code actually depends on it.

## Dependencies and integration
- `feature/smart-code-reader` and `feature/multi-provider` both start at `main` and touch different files, except
  `ui/report_details.lua`/`app.lua`/`report_service.lua`, where small, mergeable edits are expected; whichever lands
  second resolves them.
- Multi-provider widens `Storage.validReportId`; the Smart Code Reader sidecar names are built from that function, so
  they stay safe automatically.

## Source validation notes (multi-provider, checked 2026-12-06 with real requests)
GitHub Security Advisories (REST, no auth, 60 req/h), Google Project Zero (Atom, large feed) and PortSwigger Research
(RSS, excerpts only) are usable. **Bugcrowd has no public API or disclosure feed we can use without bypassing access
controls, so it is not implemented.**

## Pull requests
Draft PRs only, no automatic merges. Check `gh pr list` for the current state; this table is updated when they are opened.
